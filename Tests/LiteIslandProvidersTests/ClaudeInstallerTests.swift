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

    @Test("connecting twice changes nothing further, and disconnecting leaves everything else alone")
    func roundTrip() throws {
        let other = home.appending(path: ".claude/skills/other/SKILL.md")
        try add("Mine", to: other)
        let before = try files(in: home)
        #expect(installer.isAgentPresent)
        #expect(!installer.isInstalled)

        try installer.install()
        #expect(installer.isInstalled)
        let modified = try FileManager.default.attributesOfItem(
            atPath: plugin.appending(path: "hooks/liteisland-bridge").path(percentEncoded: false)
        )[.systemFileNumber] as? Int
        let installed = try files(in: home)
        try installer.install()
        #expect(try files(in: home) == installed)
        #expect(try FileManager.default.attributesOfItem(
            atPath: plugin.appending(path: "hooks/liteisland-bridge").path(percentEncoded: false)
        )[.systemFileNumber] as? Int == modified)

        try installer.uninstall()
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

    @Test("an update replaces the bridge")
    func update() throws {
        try installer.install()
        try Data("#!/bin/sh\necho new\n".utf8).write(to: bridge)
        try installer.install()
        #expect(try run(try #require(hooks()["Stop"])).output == "new\n")
    }

    @Test("a folder with someone else's files is neither taken over nor removed", arguments: [
        ("SKILL.md", "Mine"), (".claude-plugin/plugin.json", #"{"name":"someone-else"}"#), ("hooks/hooks.json", "{}"),
        (".claude-plugin/plugin.json", #"{"name":"liteisland","description":"Mine"}"#), (".claude-plugin/plugin.json", "[]"),
    ])
    func foreignFolder(path: String, content: String) throws {
        try add(content, to: plugin.appending(path: path))
        let before = try files(in: home)
        // LiteIsland updates whatever counts as installed when it starts.
        #expect(!installer.isInstalled)
        #expect(throws: (any Error).self) { try installer.install() }
        try installer.uninstall()
        #expect(try files(in: home) == before)
        #expect(try String(contentsOf: plugin.appending(path: path), encoding: .utf8) == content)
    }

    @Test("disconnecting keeps files that were added later")
    func addedFiles() throws {
        try installer.install()
        try add("Mine", to: plugin.appending(path: "SKILL.md"))
        try installer.install()
        try installer.uninstall()
        #expect(try files(in: plugin) == ["SKILL.md"])
        #expect(!installer.isInstalled)
    }

    @Test("an empty folder and an interrupted installation can be completed")
    func incomplete() throws {
        try FileManager.default.createDirectory(at: plugin.appending(path: "hooks"), withIntermediateDirectories: true)
        try installer.install()
        try FileManager.default.removeItem(at: plugin.appending(path: "hooks"))
        try installer.install()
        #expect(try hooks()["Stop"] != nil)
        try installer.uninstall()
        #expect(!FileManager.default.fileExists(atPath: plugin.path(percentEncoded: false)))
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

    /// Earlier versions wrote to `.new` files.
    @Test("an installation that was interrupted while writing can be completed", arguments: [
        ".claude-plugin/.plugin.json.liteisland", "hooks/.liteisland-bridge.liteisland", "hooks/.hooks.json.liteisland",
        ".claude-plugin/.plugin.json.new", "hooks/.liteisland-bridge.new", "hooks/.hooks.json.new",
    ])
    func interrupted(leftover: String) throws {
        if !leftover.contains("plugin.json") { try installer.install() }
        try add("half", to: plugin.appending(path: leftover))
        try installer.install()
        #expect(try hooks()["Stop"] != nil)
        try add("half", to: plugin.appending(path: leftover))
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
