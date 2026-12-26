import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Claude installer")
final class ClaudeInstallerTests {
    /// The space and the quote have to survive in the hook commands.
    private let home = URL.temporaryDirectory.appending(path: "Lite Island's \(UUID())", directoryHint: .isDirectory)
    private var plugin: URL { home.appending(path: ".claude/skills/liteisland") }
    private var bridge: URL { home.appending(path: "bridge") }
    private var installer: ClaudeInstaller { ClaudeInstaller(bridge: bridge, home: home) }

    init() throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho \"$@\"\n".utf8).write(to: bridge)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func files(in folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
    }

    private func hooks() throws -> [String: String] {
        struct File: Decodable {
            struct Group: Decodable { var hooks: [Hook] }
            struct Hook: Decodable { var command: String }
            var hooks: [String: [Group]]
        }
        let data = try Data(contentsOf: plugin.appending(path: "hooks/hooks.json"))
        return try JSONDecoder().decode(File.self, from: data).hooks.compactMapValues { $0.first?.hooks.first?.command }
    }

    private func run(_ command: String) throws -> (status: Int32, output: String) {
        try shell(command, environment: ["CLAUDE_PLUGIN_ROOT": plugin.path(percentEncoded: false)])
    }

    @Test("disconnecting leaves everything else alone")
    func roundTrip() throws {
        try add("Mine", to: home.appending(path: ".claude/skills/other/SKILL.md"))
        let before = try files(in: home)
        #expect(installer.isAgentPresent && !installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try files(in: home) == before)
    }

    @Test("every hook reaches the bridge, and stays silent once it is gone")
    func commands() throws {
        try installer.install()
        let hooks = try hooks()
        #expect(Set(hooks.keys) == Set(ClaudeHook.installed.map(\.rawValue)))
        // Neither concerns the card, and compaction also happens while a session is idle.
        #expect(hooks["SessionStart"] == nil && hooks["PreCompact"] == nil)
        for (event, command) in hooks {
            let result = try run(command)
            #expect(result.status == 0)
            #expect(result.output == "--agent claude --event \(event)"
                + " --capture-env CLAUDE_CODE_HOST_SESSION_ID --capture-env CLAUDE_PROJECT_DIR\n")
        }
        try installer.uninstall()
        let orphaned = try run(try #require(hooks["Stop"]))
        #expect(orphaned == (0, ""))
    }

    @Test("someone else's plugin of the same name is left alone", arguments: [
        #"{"name":"someone-else"}"#, #"{"name":"liteisland","description":"Mine"}"#, "[]",
    ])
    func foreignPlugin(manifest: String) throws {
        let file = plugin.appending(path: ".claude-plugin/plugin.json")
        try add(manifest, to: file)
        // LiteIsland updates whatever counts as installed when it starts.
        #expect(!installer.isInstalled)
        #expect(throws: (any Error).self) { try installer.install() }
        try installer.uninstall()
        #expect(try String(contentsOf: file, encoding: .utf8) == manifest)
    }

    @Test("an installation of the first version is still recognized")
    func firstVersion() throws {
        try add(#"""
        {
          "description" : "Shows Claude sessions in the notch with LiteIsland. Managed by the app.",
          "name" : "liteisland",
          "version" : "1.0.0"
        }
        """#, to: plugin.appending(path: ".claude-plugin/plugin.json"))
        #expect(installer.isInstalled)
        try installer.install()
        try installer.uninstall()
        #expect(!FileManager.default.fileExists(atPath: plugin.path(percentEncoded: false)))
    }

    @Test("without a bridge, connecting fails and does not look connected")
    func missingBridge() throws {
        try FileManager.default.removeItem(at: bridge)
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(!installer.isInstalled)
    }
}
