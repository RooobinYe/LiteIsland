import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import LiteIslandTransport
import Testing

private enum Node {
    static var isAvailable: Bool {
        guard let result = try? run(["-p", "process.versions.node"]) else { return false }
        return result.status == 0 && result.output.compare("22.19", options: .numeric) != .orderedAscending
    }

    static func run(
        _ arguments: [String], environment: [String: String] = [:]
    ) throws -> (status: Int32, output: String, pid: Int32) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["node"] + arguments
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "") + ":/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment.merging(["PATH": path, "NODE_NO_WARNINGS": "1"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self), process.processIdentifier)
    }
}

/// Runs the real extension in Node, which Pi itself depends on.
@Suite("Pi extension", .timeLimit(.minutes(1)), .enabled(if: Node.isAvailable, "Needs Node 22.19 or later"))
final class PiExtensionTests {
    /// Short, because socket paths are limited to 103 bytes.
    private let folder = URL(filePath: NSTemporaryDirectory() + "li-pi-" + UUID().uuidString.prefix(8))
    private var socket: String { folder.appending(path: "run/ipc.sock").path(percentEncoded: false) }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PiExtension.source.write(to: folder.appending(path: "index.ts"), atomically: true, encoding: .utf8)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// - Returns: The PID of Pi's stand-in, after checking that it noticed nothing of the extension.
    @discardableResult
    private func run(_ scenario: String, environment: [String: String] = [:]) throws -> Int32 {
        let script = try #require(Bundle.module.url(forResource: "run-extension", withExtension: "mjs", subdirectory: "Fixtures/Pi"))
        let result = try Node.run(
            [script.path(percentEncoded: false), folder.appending(path: "index.ts").path(percentEncoded: false), scenario],
            environment: environment.merging(["LITEISLAND_SOCKET": socket]) { $1 }
        )
        #expect(result.output == "")
        #expect(result.status == 0)
        return result.pid
    }

    /// Everything that arrives at LiteIsland's own server during a scenario.
    private func received(
        _ scenario: String, environment: [String: String] = [:]
    ) async throws -> (envelopes: [RawHookEnvelope], pid: Int32) {
        let server = SocketServer(socketPath: socket)
        try await server.start()
        let pid = try run(scenario, environment: environment)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await server.rejectedLineCount == 0)
        await server.stop()
        var envelopes: [RawHookEnvelope] = []
        for await envelope in server.events { envelopes.append(envelope) }
        return (envelopes, pid)
    }

    private func events(_ envelopes: [RawHookEnvelope]) -> [PiEvent] {
        envelopes.compactMap { PiEvent($0) { Issue.record("Drift: \($0)") } }
    }

    @Test("events arrive complete, in order, and with their context")
    func delivery() async throws {
        let (envelopes, pid) = try await received("turns", environment: [
            "__CFBundleIdentifier": "com.mitchellh.ghostty", "TERM_PROGRAM": "tmux", "TMUX_PANE": "%1",
            "TMUX": "/private/tmp/tmux-501/default,123,0", "GHOSTTY_SURFACE_ID": "",
        ])
        let events = events(envelopes)
        #expect(events.last?.hook == .shutdown)
        #expect(events.dropLast().map(\.hook) == Array(repeating: [.start, .message, .message, .settled], count: 26).flatMap(\.self))
        let replies = events.filter { $0.hook == .settled }.map(\.reply)
        #expect(replies == (0..<25).map { "Reply \($0)" } + ["Fine"])
        // Pi has replaced the command by the skill's text.
        #expect(events.last?.prompt == "/skill:review this file")
        #expect(events.dropLast().last?.outcome == .completed)
        #expect(events.last?.model == "mock-one")

        var context = try #require(envelopes.first?.context)
        #expect(envelopes.allSatisfy { $0.context == context })
        // The tests may run with or without a terminal.
        #expect(context.tty.map { $0.hasPrefix("/dev/tty") } != false)
        context.tty = nil
        #expect(context.cwd != nil)
        context.cwd = nil
        #expect(context == HookContext(
            hostPID: pid, bundleIdentifier: "com.mitchellh.ghostty", terminalProgram: "tmux",
            tmuxPane: "%1", tmuxSocket: "/private/tmp/tmux-501/default"
        ))
    }

    @Test("a text of any length and content fits into a line, and is not overtaken")
    func longestText() async throws {
        let events = events(try await received("longest").envelopes)
        #expect(events.map(\.hook) == [.start, .start, .message, .message, .settled])
        #expect(events.last?.reply?.unicodeScalars.count == 10_000)
    }

    @Test("the name of the session goes along with every event")
    func name() async throws {
        let events = events(try await received("named").envelopes)
        #expect(events.map(\.hook) == [.start, .rename, .settled])
        #expect(events.map(\.sessionTitle) == [nil, "Tidy up", String(repeating: "x", count: 500)])
    }

    @Test("subagents stay out, but not a Pi that the user opened in a terminal of its own")
    func nested() async throws {
        let nested = events(try await received("nested", environment: ["LITEISLAND_PI_SESSION": "1"]).envelopes)
        #expect(nested.map(\.hook) == [.start, .message, .message, .settled])
        #expect(nested.last?.prompt == "Own terminal")
    }

    @Test("Pi notices nothing of events that have changed, nor of a missing, stale, or hung LiteIsland", arguments: [
        ("malformed", nil), ("turns", nil), ("turns", false), ("turns", true), ("longest", true),
    ] as [(String, Bool?)])
    func harmless(scenario: String, isListening: Bool?) throws {
        var descriptor: Int32 = -1
        defer { if descriptor >= 0 { close(descriptor) } }
        if let isListening {
            try FileManager.default.createDirectory(at: folder.appending(path: "run"), withIntermediateDirectories: true)
            descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: socket.utf8) }
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            #expect(bound == 0)
            // Accepts nothing, so that whoever writes a lot would wait forever.
            if isListening { #expect(listen(descriptor, 1) == 0) }
        }
        try run(scenario)
    }
}
