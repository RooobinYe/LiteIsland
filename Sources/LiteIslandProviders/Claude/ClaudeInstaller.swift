import Foundation
import LiteIslandCore

/// Installs the hooks as a plugin in a folder of its own, which Claude Code loads without any
/// change to the user's settings:
///
///     ~/.claude/skills/liteisland/
///     ├── .claude-plugin/plugin.json
///     └── hooks/
///         ├── hooks.json
///         └── liteisland-bridge
///
/// The plugin has its own copy of the bridge, so it keeps working wherever LiteIsland is moved.
public struct ClaudeInstaller: AgentInstaller {
    public let agent = AgentKind.claude
    public let path = "~/.claude/skills/liteisland"
    public let notice: String? = "Run /reload-plugins in open sessions"

    private static let name = "liteisland"
    private static let bridgeName = "liteisland-bridge"

    private let configuration: URL
    private let bridge: URL

    /// - Parameters:
    ///   - bridge: The `liteisland-bridge` to copy.
    ///   - home: Replaced in tests.
    public init(bridge: URL, home: URL = .homeDirectory) {
        self.bridge = bridge
        configuration = home.appending(path: ".claude", directoryHint: .isDirectory)
    }

    private var plugin: URL {
        configuration.appending(path: "skills/\(Self.name)", directoryHint: .isDirectory)
    }

    private var manifest: URL { plugin.appending(path: ".claude-plugin/plugin.json") }
    private var hooks: URL { plugin.appending(path: "hooks/hooks.json") }
    private var installedBridge: URL { plugin.appending(path: "hooks/\(Self.bridgeName)") }

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    /// Whether the folder is LiteIsland's, even if some of its files are missing or outdated.
    public var isInstalled: Bool {
        guard let data = try? Data(contentsOf: manifest),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return manifest["name"] as? String == Self.name
    }

    /// Also brings an existing installation up to date.
    ///
    /// - Throws: Without touching anything if the folder holds files that are not LiteIsland's.
    public func install() throws {
        let bridge = try Data(contentsOf: bridge)
        guard isInstalled || isVacant else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: plugin])
        }
        for file in [manifest, hooks] {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        }
        // The manifest comes first, because it tells whose folder this is, even if the rest fails.
        // The hooks come last, so that they never point to a bridge that is not there yet.
        try Self.write(Self.json([
            "name": Self.name,
            "version": "1.0.0",
            "description": "Shows Claude sessions in the notch with LiteIsland. Managed by the app.",
        ]), to: manifest)
        try Self.write(bridge, to: installedBridge, permissions: 0o755)
        try Self.write(Self.json(["hooks": Self.hookDefinitions]), to: hooks)
    }

    public func uninstall() throws {
        guard isInstalled else { return }
        // In reverse, so that an interrupted removal can be repeated.
        for file in [hooks, installedBridge, manifest] {
            do {
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileNoSuchFile {}
        }
        // Fails for a folder that is not empty, and thereby keeps whatever else the user put there.
        for folder in [hooks.deletingLastPathComponent(), manifest.deletingLastPathComponent(), plugin] {
            rmdir(folder.path(percentEncoded: false))
        }
    }

    /// Whether there are no files in the folder yet, if it exists at all.
    private var isVacant: Bool {
        let path = plugin.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return true }
        guard let contents = try? FileManager.default.subpathsOfDirectory(atPath: path) else { return false }
        return contents.allSatisfy { item in
            var isFolder: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: "\(path)/\(item)", isDirectory: &isFolder)
            return exists && isFolder.boolValue || item.hasSuffix(".DS_Store")
        }
    }

    private static var hookDefinitions: [String: Any] {
        Dictionary(uniqueKeysWithValues: ClaudeHook.installed.map { hook in
            (hook.rawValue, [["hooks": [["type": "command", "command": command(for: hook), "timeout": 5]]]])
        })
    }

    /// Sessions that are still open after disconnecting keep calling a bridge that is gone, which
    /// must not show up as an error there.
    private static func command(for hook: ClaudeHook) -> String {
        let bridge = "\"${CLAUDE_PLUGIN_ROOT}/hooks/\(bridgeName)\""
        let variables = [ClaudeEvent.hostSessionVariable, ClaudeEvent.projectVariable]
            .map { " --capture-env \($0)" }.joined()
        return "[ ! -x \(bridge) ] || \(bridge) --agent claude --event \(hook.rawValue)\(variables)"
    }

    private static func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Replaces the file in one step, and only if it differs.
    private static func write(_ data: Data, to file: URL, permissions: Int = 0o644) throws {
        let path = file.path(percentEncoded: false)
        let current = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        if current == permissions, FileManager.default.contents(atPath: path) == data { return }
        // Claude Code may be running the old bridge right now, so its file must not be written to.
        let temporary = file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).new")
        try data.write(to: temporary)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: temporary.path(percentEncoded: false))
        guard rename(temporary.path(percentEncoded: false), path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: file])
        }
    }
}
