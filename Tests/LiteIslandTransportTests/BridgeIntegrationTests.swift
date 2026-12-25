import Foundation
import LiteIslandCore
import Testing
@testable import LiteIslandTransport

/// Runs the built `liteisland-bridge` binary against a real socket server.
@Suite("Bridge integration")
struct BridgeIntegrationTests {
    private final class BundleToken {}

    /// Executables are built next to the test bundle.
    private static let bridge = Bundle(for: BundleToken.self).bundleURL
        .deletingLastPathComponent().appending(path: "liteisland-bridge")

    private func run(
        _ arguments: [String],
        executable: URL = bridge,
        stdin: String,
        environment: [String: String] = [:]
    ) throws -> (status: Int32, output: Data) {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        let printed = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return (process.terminationStatus, printed)
    }

    @Test("delivers the exact envelope with its context")
    func exactDelivery() async throws {
        let directory = TemporaryDirectory()
        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()

        let payload = #"{"session_id":"s1","prompt":"quotes \" slash \\ 中文 🏝️"}"# + "\n"
        let before = Date()
        let result = try run(
            [
                "--agent", "codex", "--event", "Stop", "--socket", directory.socketPath,
                "--capture-env", "FIRST_ID", "--capture-env", "SECOND_ID",
            ],
            stdin: payload,
            environment: [
                "TERM_PROGRAM": "ghostty", "GHOSTTY_SURFACE_ID": "surface-1",
                "TMUX": "/tmp/tmux-501/work,123,0", "TMUX_PANE": "%7",
                "FIRST_ID": "one", "SECOND_ID": "two", "UNREQUESTED": "private",
            ]
        )
        #expect(result.status == 0)
        #expect(result.output.isEmpty)

        let envelope = try #require(await server.nextEvents(1).first)
        #expect(envelope.capturedAt >= before.addingTimeInterval(-0.001) && envelope.capturedAt <= Date())
        #expect(envelope == RawHookEnvelope(
            agent: .codex,
            eventName: "Stop",
            capturedAt: envelope.capturedAt,
            payloadJSON: payload,
            context: HookContext(
                hostPID: getpid(),
                cwd: FileManager.default.currentDirectoryPath,
                // These two depend on where the tests run; see ContextCaptureTests.
                bundleIdentifier: envelope.context?.bundleIdentifier,
                tty: envelope.context?.tty,
                terminalProgram: "ghostty",
                tmuxPane: "%7",
                tmuxSocket: "/tmp/tmux-501/work",
                ghosttySurfaceID: "surface-1",
                environment: ["FIRST_ID": "one", "SECOND_ID": "two"]
            )
        ))
        await server.stop()
    }

    @Test("reports the agent's PID rather than the shell wrapping the hook")
    func skipsShells() async throws {
        let directory = TemporaryDirectory()
        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()

        // The trailing commands keep both shells alive instead of exec'ing the bridge.
        let hook = "\"$0\" --agent claude --event Stop --socket \"$1\"; true"
        let status = try run(
            ["-c", "/bin/bash -c '\(hook)' \"$0\" \"$1\"; true", Self.bridge.path, directory.socketPath],
            executable: URL(filePath: "/bin/sh"),
            stdin: "{}",
            environment: ["TERM_PROGRAM": "ghostty"]
        ).status
        #expect(status == 0)

        #expect(await server.nextEvents(1).first?.context?.hostPID == getpid())
        await server.stop()
    }

    @Test("still delivers events with empty or malformed payloads", arguments: ["", "{not-json"])
    func unparseablePayload(payload: String) async throws {
        let directory = TemporaryDirectory()
        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()
        let arguments = ["--agent", "pi", "--event", "turn_end", "--socket", directory.socketPath]
        #expect(try run(arguments, stdin: payload).status == 0)
        #expect(await server.nextEvents(1).map(\.payloadJSON) == [payload])
        await server.stop()
    }

    @Test("dispatches from the bridge through the transport to the matching provider")
    func endToEnd() async throws {
        let directory = TemporaryDirectory()
        let claude = RecordingProvider(agent: .claude)
        let codex = RecordingProvider(agent: .codex)
        let transport = HookTransport(
            router: EventRouter(providers: [claude, codex]), socketPath: directory.socketPath
        )
        try await transport.start()
        for event in ["SessionStart", "UserPromptSubmit", "Stop"] {
            let arguments = ["--agent", "claude", "--event", event, "--socket", directory.socketPath]
            #expect(try run(arguments, stdin: "{}").status == 0)
        }
        for _ in 0..<500 where await claude.received.count < 3 {
            try await Task.sleep(for: .milliseconds(10))
        }
        await transport.stop()
        #expect(await claude.received.map(\.eventName) == ["SessionStart", "UserPromptSubmit", "Stop"])
        #expect(await codex.received.isEmpty)
    }
}
