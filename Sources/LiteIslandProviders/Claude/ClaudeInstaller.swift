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
    /// Marks the plugin as LiteIsland's. Must never change, or existing installations can neither be
    /// updated nor removed.
    private static let mark = "Shows Claude sessions in the notch with LiteIsland. Managed by the app."

    private let configuration: URL
    private let bridge: URL

    /// - Parameters:
    ///   - bridge: The `liteisland-bridge` to copy.
    ///   - home: Replaced in tests.
    public init(bridge: URL, home: URL = .homeDirectory) {
        self.bridge = bridge
        configuration = home.appending(path: ".claude", directoryHint: .isDirectory)
    }

    private var plugin: OwnedFolder {
        OwnedFolder(
            url: configuration.appending(path: "skills/\(Self.name)", directoryHint: .isDirectory),
            files: [".claude-plugin/plugin.json", "hooks/\(Self.bridgeName)", "hooks/hooks.json"]
        ) { data in
            // Anyone can name a plugin `liteisland`.
            let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return manifest?["name"] as? String == Self.name && manifest?["description"] as? String == Self.mark
        }
    }

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    public var isInstalled: Bool { plugin.isInstalled }

    public func install() throws {
        try plugin.install([
            (AtomicFile.json(["name": Self.name, "version": "1.0.0", "description": Self.mark]), 0o644),
            (Data(contentsOf: bridge), 0o755),
            (AtomicFile.json(["hooks": hookDefinitions]), 0o644),
        ])
    }

    public func uninstall() throws { try plugin.uninstall() }

    private var hookDefinitions: [String: Any] {
        Dictionary(uniqueKeysWithValues: ClaudeHook.installed.map { hook in
            (hook.rawValue, [["hooks": [["type": "command", "command": command(for: hook), "timeout": 5]]]])
        })
    }

    private func command(for hook: ClaudeHook) -> String {
        let variables = [ClaudeEvent.hostSessionVariable, ClaudeEvent.projectVariable]
            .map { " --capture-env \($0)" }.joined()
        return bridgeCommand("\"${CLAUDE_PLUGIN_ROOT}/hooks/\(Self.bridgeName)\"") + " --event \(hook.rawValue)\(variables)"
    }
}
