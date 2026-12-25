import Foundation
import LiteIslandCore

/// Installs the hooks as a plugin in a folder of its own, which Antigravity loads without any
/// change to the user's settings, not even to the shared `~/.gemini/config/hooks.json`:
///
///     ~/.gemini/config/plugins/liteisland/
///     ├── plugin.json
///     ├── hooks.json
///     └── liteisland-bridge
///
/// The plugin has its own copy of the bridge, so it keeps working wherever LiteIsland is moved.
public struct AntigravityInstaller: AgentInstaller {
    public let agent = AgentKind.antigravity
    public let path = "~/.gemini/config/plugins/liteisland"
    /// Antigravity notices the plugin with the next message, even in open conversations.
    public let notice: String? = nil

    private static let name = "liteisland"
    private static let bridgeName = "liteisland-bridge"
    /// Marks the folder as LiteIsland's, since anyone can name a plugin `liteisland`. Must never
    /// change, or existing installations can neither be updated nor removed. Antigravity ignores it.
    private static let ownerKey = "managedBy", owner = "com.rooobinye.liteisland"

    private let configuration: URL
    private let bridge: URL

    /// - Parameters:
    ///   - bridge: The `liteisland-bridge` to copy.
    ///   - home: Replaced in tests.
    public init(bridge: URL, home: URL = .homeDirectory) {
        self.bridge = bridge
        // Not just `.gemini`, which Gemini CLI has as well.
        configuration = home.appending(path: ".gemini/config", directoryHint: .isDirectory)
    }

    private var plugin: OwnedFolder {
        OwnedFolder(
            url: configuration.appending(path: "plugins/\(Self.name)", directoryHint: .isDirectory),
            files: ["plugin.json", Self.bridgeName, "hooks.json"]
        ) { data in
            let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            return manifest?[Self.ownerKey] as? String == Self.owner
        }
    }

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    public var isInstalled: Bool { plugin.isInstalled }

    public func install() throws {
        try plugin.install([
            (AtomicFile.json([
                "name": Self.name,
                Self.ownerKey: Self.owner,
                "description": "Shows Antigravity conversations in the notch with LiteIsland. Managed by the app.",
            ]), 0o644),
            (Data(contentsOf: bridge), 0o755),
            (AtomicFile.json([Self.name: hookDefinitions]), 0o644),
        ])
    }

    public func uninstall() throws { try plugin.uninstall() }

    /// Both hooks take a plain list of handlers. Antigravity silently ignores any other shape.
    private var hookDefinitions: [String: Any] {
        Dictionary(uniqueKeysWithValues: AntigravityHook.allCases.map { hook in
            (hook.rawValue, [["type": "command", "command": command(for: hook), "timeout": 5]])
        })
    }

    /// Antigravity runs the hooks of a plugin inside its folder.
    private func command(for hook: AntigravityHook) -> String {
        bridgeCommand("./\(Self.bridgeName)") + " --event \(hook.rawValue)"
    }
}
