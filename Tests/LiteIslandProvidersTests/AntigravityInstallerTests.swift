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

    private func add(_ content: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: file)
    }

    /// The command of every hook. Fails for any shape but the one that Antigravity accepts.
    private func hooks() throws -> [String: String] {
        struct Handler: Decodable { var type: String, command: String }
        let data = try Data(contentsOf: plugin.appending(path: "hooks.json"))
        let file = try JSONDecoder().decode([String: [String: [Handler]]].self, from: data)
        return try #require(file["liteisland"]).compactMapValues { $0.first?.command }
    }

    /// Runs a hook as Antigravity does, inside the plugin's folder.
    private func run(_ command: String) throws -> (status: Int32, output: String) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        process.currentDirectoryURL = plugin
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @Test("connecting twice changes nothing further, and disconnecting leaves everything else alone")
    func roundTrip() throws {
        #expect(!installer.isAgentPresent)
        // Hooks of another app, in a format of its own.
        try add(#"{ "codeisland" : {"PreToolUse": [], "Stop":[{"command":"other"}]}}"#, to: configuration.appending(path: "hooks.json"))
        try add("not JSON", to: configuration.appending(path: "config.json"))
        try add(#"{"name":"other"}"#, to: configuration.appending(path: "plugins/other/plugin.json"))
        let before = try contents()
        #expect(installer.isAgentPresent)
        #expect(!installer.isInstalled)

        try installer.install()
        #expect(installer.isInstalled)
        let installed = try contents()
        #expect(installed.filter { before.keys.contains($0.key) } == before)
        let fileNumber = { [plugin] in
            try FileManager.default.attributesOfItem(
                atPath: plugin.appending(path: "liteisland-bridge").path(percentEncoded: false)
            )[.systemFileNumber] as? Int
        }
        let bridgeNumber = try fileNumber()
        try installer.install()
        #expect(try contents() == installed)
        #expect(try fileNumber() == bridgeNumber)

        try installer.uninstall()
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

    @Test("an update replaces the bridge and the hooks of an older version")
    func update() throws {
        try installer.install()
        try Data("#!/bin/sh\necho new\n".utf8).write(to: bridge)
        try add(#"{"liteisland":{"PreToolUse":[]}}"#, to: plugin.appending(path: "hooks.json"))
        try installer.install()
        let hooks = try hooks()
        #expect(hooks["PreToolUse"] == nil)
        #expect(try run(try #require(hooks["Stop"])).output == "new\n")
    }

    @Test("a folder with someone else's files is neither taken over nor removed", arguments: [
        ("notes.md", "Mine"), ("plugin.json", #"{"name":"someone-else"}"#), ("plugin.json", "not JSON"),
        ("plugin.json", #"{"name":"liteisland","description":"Mine"}"#), ("plugin.json", "[]"),
        ("hooks.json", "{}"), ("skills/a/SKILL.md", "Mine"),
    ])
    func foreignFolder(path: String, content: String) throws {
        try add(content, to: plugin.appending(path: path))
        let before = try contents()
        // LiteIsland updates whatever counts as installed when it starts.
        #expect(!installer.isInstalled)
        #expect(throws: (any Error).self) { try installer.install() }
        try installer.uninstall()
        #expect(try contents() == before)
    }

    @Test("disconnecting keeps files that were added later")
    func addedFiles() throws {
        try installer.install()
        try add("Mine", to: plugin.appending(path: "skills/a/SKILL.md"))
        try installer.install()
        try installer.uninstall()
        #expect(try FileManager.default.contentsOfDirectory(atPath: plugin.path(percentEncoded: false)) == ["skills"])
        #expect(!installer.isInstalled)
    }

    @Test("an interrupted installation can be completed or removed", arguments: [
        [], [".plugin.json.new"], ["plugin.json", ".liteisland-bridge.new"], ["plugin.json", "liteisland-bridge", ".hooks.json.new"],
    ])
    func interrupted(files: [String]) throws {
        let manifest = #"{"name":"liteisland","managedBy":"com.rooobinye.liteisland"}"#
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        for file in files { try add(manifest, to: plugin.appending(path: file)) }
        try installer.uninstall()
        if files.contains("plugin.json") {
            #expect(!FileManager.default.fileExists(atPath: plugin.path(percentEncoded: false)))
        }
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        for file in files { try add(manifest, to: plugin.appending(path: file)) }
        try installer.install()
        #expect(try hooks()["Stop"] != nil)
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
