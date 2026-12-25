import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Codex installer")
final class CodexInstallerTests {
    /// The space and the quote have to survive in the hook commands.
    private let home = URL.temporaryDirectory.appending(path: "Lite Island's \(UUID())", directoryHint: .isDirectory)
    private var file: URL { home.appending(path: ".codex/hooks.json") }
    private var installedBridge: URL { home.appending(path: "Library/Application Support/LiteIsland/codex/liteisland-bridge") }
    private var bridge: URL { home.appending(path: "bridge") }
    private var installer: CodexInstaller { CodexInstaller(bridge: bridge, home: home) }

    /// Like CodeIsland's, plus things that LiteIsland does not know.
    private let foreign = """
    {"description":"Mine","hooks":{
      "Stop":[{"hooks":[{"type":"command","command":"/a/bridge --source codex","timeout":5,"new":1.5}]}],
      "SessionStart":[{"matcher":"startup","hooks":[{"type":"command","command":"echo hi"}]}]
    }}
    """

    init() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho \"$@\"\n".utf8).write(to: bridge)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func write(_ text: String) throws { try Data(text.utf8).write(to: file) }
    private func root(_ text: String) throws -> NSDictionary { try #require(try parse(Data(text.utf8))) }
    private func root() throws -> NSDictionary { try #require(try parse(Data(contentsOf: file))) }
    private func parse(_ data: Data) throws -> NSDictionary? {
        try JSONSerialization.jsonObject(with: data) as? NSDictionary
    }

    private func groups(_ event: String) throws -> [[String: Any]] {
        try #require((try root()["hooks"] as? [String: Any])?[event] as? [[String: Any]])
    }

    private func command(_ group: [String: Any]) -> String? {
        (group["hooks"] as? [[String: Any]])?.first?["command"] as? String
    }

    /// Changes the lists of hooks as another app or the user would.
    private func edit(_ event: String, _ change: (inout [[String: Any]]) -> Void) throws {
        var root = try #require(try root() as? [String: Any])
        var hooks = try #require(root["hooks"] as? [String: Any])
        var groups = hooks[event] as? [[String: Any]] ?? []
        change(&groups)
        hooks[event] = groups
        root["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: root).write(to: file)
    }

    private let other: [String: Any] = ["hooks": [["type": "command", "command": "echo later"]]]

    @Test("without any hooks before, disconnecting leaves nothing behind")
    func fresh() throws {
        #expect(installer.isAgentPresent && !installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)
        try installer.uninstall()
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: installedBridge.deletingLastPathComponent().path(percentEncoded: false)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path(percentEncoded: false)).isEmpty)
    }

    @Test("the hooks of others stay in place, before and after")
    func foreignHooks() throws {
        try write(foreign)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path(percentEncoded: false))
        try installer.install()
        #expect(try command(groups("Stop")[0]) == "/a/bridge --source codex")
        #expect(try groups("Stop").count == 2)
        #expect(try groups("SessionStart").count == 1)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.posixPermissions] as? Int == 0o640)
        try installer.uninstall()
        #expect(try root() == root(foreign))
    }

    @Test("connecting again writes nothing, not even for a file that is formatted differently")
    func twice() throws {
        try write(foreign)
        try installer.install()
        try edit("Stop") { _ in }
        let before = try (inode(file), inode(installedBridge))
        try installer.install()
        #expect(try (inode(file), inode(installedBridge)) == before)
    }

    @Test("an update replaces the bridge, but not the hooks, which would need a new review")
    func update() throws {
        try installer.install()
        let before = try inode(file)
        try Data("#!/bin/sh\necho new\n".utf8).write(to: bridge)
        try installer.install()
        #expect(try inode(file) == before)
        #expect(try shell(#require(try command(groups("Stop")[0]))).output == "new\n")
    }

    @Test("an update removes a hook that is no longer needed, but nobody else's")
    func formerHook() throws {
        try installer.install()
        let before = try root()
        let own = try #require(try command(groups("Stop")[0])).replacing("--event Stop", with: "--event PermissionRequest")
        let former: [String: Any] = ["hooks": [["type": "command", "command": own, "timeout": 3]]]
        try edit("PermissionRequest") { $0 = [former] }
        try installer.install()
        #expect(try root() == before)
        try edit("PermissionRequest") { $0 = [former, self.other] }
        try installer.install()
        #expect(try groups("PermissionRequest").map(command) == [nil, "echo later"])
    }

    @Test("every hook reaches the bridge, and stays silent once it is gone")
    func commands() throws {
        try installer.install()
        let hooks = try #require(try root()["hooks"] as? [String: [[String: Any]]])
        #expect(Set(hooks.keys) == Set(CodexHook.allCases.map(\.rawValue)))
        #expect(hooks["PreToolUse"]?.first?["matcher"] as? String == "^request_user_input$")
        for (event, groups) in hooks {
            #expect(try shell(#require(command(groups[0]))) == (0, "--agent codex --event \(event)\n"))
        }
        try installer.uninstall()
        #expect(try shell(#require(command(hooks["Stop"]![0]))) == (0, ""))
    }

    @Test("hooks added later survive, and keep the position their review depends on")
    func laterAdditions() throws {
        try write(foreign)
        try installer.install()
        try edit("Stop") { $0.append(other) }
        try edit("Compact") { $0.append(other) }
        try installer.install()
        #expect(try groups("Stop").count == 3)
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try groups("Stop").map(command) == ["/a/bridge --source codex", nil, "echo later"])
        #expect(try groups("Compact").count == 1)
        // Connecting again takes the free place.
        try installer.install()
        #expect(try groups("Stop").count == 3)
        #expect(try command(groups("Stop")[1])?.contains("liteisland-bridge") == true)
        // Nothing marks the place once it is no longer needed.
        try edit("Stop") { $0.removeLast() }
        try installer.uninstall()
        #expect(try groups("Stop").count == 1)
    }

    @Test("a hook that was added to LiteIsland's own group survives as well")
    func sharedGroup() throws {
        try installer.install()
        try edit("Stop") { groups in
            groups[0]["hooks"] = (groups[0]["hooks"] as? [Any] ?? []) + (self.other["hooks"] as? [Any] ?? [])
        }
        try installer.install()
        #expect((try groups("Stop")[0]["hooks"] as? [Any])?.count == 2)
        try installer.uninstall()
        #expect(try groups("Stop").map(command) == ["echo later"])
        #expect(try root().allKeys.count == 1 && (root()["hooks"] as? [String: Any])?.count == 1)
    }

    @Test("a hook that only mentions LiteIsland is not its own")
    func similarHook() throws {
        let text = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"log; liteisland-bridge --agent codex"}]}]}}"#
        try write(text)
        #expect(!installer.isInstalled)
        try installer.install()
        try installer.uninstall()
        #expect(try root() == root(text))
    }

    @Test("a file that Codex would not accept either is left alone", arguments: [
        "", "not JSON", "[]", #"{"hooks":[]}"#, #"{"hooks":{"Stop":{}}}"#, #"{"hooks":{"Stop":[]} // Mine"#,
    ])
    func malformed(text: String) throws {
        try write(text)
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(throws: (any Error).self) { try installer.uninstall() }
        #expect(!installer.isInstalled)
        #expect(try String(contentsOf: file, encoding: .utf8) == text)
        #expect(!FileManager.default.fileExists(atPath: installedBridge.path(percentEncoded: false)))
    }

    @Test("a link stays a link, and one that leads nowhere is not replaced")
    func symbolicLink() throws {
        let target = home.appending(path: "dotfiles.json")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(!FileManager.default.fileExists(atPath: target.path(percentEncoded: false)))

        try Data("{}".utf8).write(to: target)
        try installer.install()
        #expect(installer.isInstalled)
        try installer.uninstall()
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path(percentEncoded: false))
            == target.path(percentEncoded: false))
        #expect(FileManager.default.fileExists(atPath: target.path(percentEncoded: false)))
    }

    @Test("an interrupted installation can be completed or undone")
    func interrupted() throws {
        try write(foreign)
        try installer.install()
        // Some hooks and the bridge are missing, and a temporary file was left behind.
        try edit("Stop") { $0.removeLast() }
        try FileManager.default.removeItem(at: installedBridge)
        try Data("half".utf8).write(to: home.appending(path: ".codex/.hooks.json.liteisland"))
        #expect(installer.isInstalled)
        try installer.install()
        #expect(try shell(#require(try command(groups("Stop")[1]))).output == "--agent codex --event Stop\n")
        try FileManager.default.removeItem(at: installedBridge)
        try installer.uninstall()
        #expect(try root() == root(foreign))
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path(percentEncoded: false)) == ["hooks.json"])
    }

    @Test("without a bridge, connecting fails and changes nothing")
    func missingBridge() throws {
        try write(foreign)
        try FileManager.default.removeItem(at: bridge)
        #expect(throws: (any Error).self) { try installer.install() }
        #expect(try String(contentsOf: file, encoding: .utf8) == foreign)
    }
}
