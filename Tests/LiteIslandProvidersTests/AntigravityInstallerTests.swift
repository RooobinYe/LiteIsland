import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Antigravity installer")
final class AntigravityInstallerTests {
    /// The space and the quote must not matter to the hook commands.
    private let home = URL.temporaryDirectory.appending(path: "Lite Island's \(UUID())", directoryHint: .isDirectory)
    private var configuration: URL { home.appending(path: ".gemini/config") }
    private var plugin: URL { configuration.appending(path: "plugins/liteisland") }
    private var bridge: URL { home.appending(path: "bridge") }
    private var installer: AntigravityInstaller { AntigravityInstaller(bridge: bridge, home: home) }

    init() throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho \"$@\"\n".utf8).write(to: bridge)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    /// Every file below the home folder with its content, and every folder with nil.
    private func contents() throws -> [String: Data?] {
        let root = home.path(percentEncoded: false)
        return Dictionary(uniqueKeysWithValues: try FileManager.default.subpathsOfDirectory(atPath: root).map {
            ($0, FileManager.default.contents(atPath: "\(root)/\($0)"))
        })
    }

    /// The command of every hook. Fails for any shape but the one that Antigravity accepts.
    private func hooks() throws -> [String: String] {
        struct Handler: Decodable { var type: String, command: String }
        let data = try Data(contentsOf: plugin.appending(path: "hooks.json"))
        let file = try JSONDecoder().decode([String: [String: [Handler]]].self, from: data)
        return try #require(file["liteisland"]).compactMapValues { $0.first?.command }
    }

    /// Runs a hook as Antigravity does, inside the plugin's folder.
    private func run(_ command: String) throws -> (status: Int32, output: String) { try shell(command, in: plugin) }

    @Test("disconnecting leaves everything else alone")
    func roundTrip() throws {
        #expect(!installer.isAgentPresent)
        // Hooks of another app, in a format of its own.
        try add(#"{ "codeisland" : {"PreToolUse": [], "Stop":[{"command":"other"}]}}"#, to: configuration.appending(path: "hooks.json"))
        try add("not JSON", to: configuration.appending(path: "config.json"))
        try add(#"{"name":"other"}"#, to: configuration.appending(path: "plugins/other/plugin.json"))
        let before = try contents()
        #expect(installer.isAgentPresent && !installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)
        #expect(try contents().filter { before.keys.contains($0.key) } == before)
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try contents() == before)
    }

    @Test("every hook reaches the bridge, and stays silent once it is gone")
    func commands() throws {
        try installer.install()
        let hooks = try hooks()
        // Above all no `PreToolUse`, which would decide whether a tool may run.
        #expect(Set(hooks.keys) == ["PreInvocation", "Stop"])
        for (event, command) in hooks {
            #expect(try run(command) == (0, "--agent antigravity --event \(event)\n"))
        }
        try FileManager.default.removeItem(at: plugin.appending(path: "liteisland-bridge"))
        #expect(try run(try #require(hooks["Stop"])) == (0, ""))
    }

    @Test("someone else's plugin of the same name is left alone", arguments: [
        #"{"name":"someone-else"}"#, "not JSON", #"{"name":"liteisland","description":"Mine"}"#, "[]",
    ])
    func foreignPlugin(manifest: String) throws {
        try add(manifest, to: plugin.appending(path: "plugin.json"))
        let before = try contents()
        // LiteIsland updates whatever counts as installed when it starts.
        #expect(!installer.isInstalled)
        #expect(throws: (any Error).self) { try installer.install() }
        try installer.uninstall()
        #expect(try contents() == before)
    }

    @Test("without a bridge, connecting fails and does not look connected")
    func missingBridge() throws {
        try FileManager.default.removeItem(at: bridge)
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(!installer.isInstalled)
    }
}
