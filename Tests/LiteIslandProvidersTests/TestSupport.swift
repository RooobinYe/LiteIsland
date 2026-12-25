import Foundation
import LiteIslandCore
import LiteIslandTransport
@testable import LiteIslandProviders
import Testing

/// A process that does nothing, to be killed.
func sleeper() throws -> Process {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/sleep")
    process.arguments = ["60"]
    try process.run()
    return process
}

/// Runs a hook's command like the agents do.
func shell(
    _ command: String, in folder: URL? = nil, environment: [String: String]? = nil
) throws -> (status: Int32, output: String) {
    let process = Process(), output = Pipe()
    process.executableURL = URL(filePath: "/bin/sh")
    process.arguments = ["-c", command]
    process.currentDirectoryURL = folder
    if let environment { process.environment = environment }
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = try output.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// Tells whether a file was replaced.
func inode(_ file: URL) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.systemFileNumber] as? Int
}

func add(_ content: String, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(content.utf8).write(to: file)
}

/// The recorded events of `Fixtures/<agent>/<name>.jsonl`.
func recording(_ name: String, of agent: AgentKind) throws -> [RawHookEnvelope] {
    let url = Bundle.module.url(
        forResource: name, withExtension: "jsonl", subdirectory: "Fixtures/\(agent.displayName)"
    )
    return try Data(contentsOf: try #require(url)).split(separator: UInt8(ascii: "\n")).map {
        try HookWire.decode(Data($0))
    }
}

func envelope(
    _ agent: AgentKind, _ name: String, _ payload: [String: Any], context: HookContext?, at seconds: TimeInterval
) -> RawHookEnvelope {
    let data = try? JSONSerialization.data(withJSONObject: payload)
    return RawHookEnvelope(
        agent: agent, eventName: name, capturedAt: Date(timeIntervalSince1970: seconds),
        payloadJSON: String(decoding: data ?? Data(), as: UTF8.self), context: context
    )
}

extension SessionProvider {
    func firstCards(where matches: @Sendable ([SessionCard]) -> Bool) async -> [SessionCard]? {
        await snapshots().first(where: matches)
    }
}
