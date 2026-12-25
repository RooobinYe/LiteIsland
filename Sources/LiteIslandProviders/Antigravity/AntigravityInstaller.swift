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

    private var plugin: URL {
        configuration.appending(path: "plugins/\(Self.name)", directoryHint: .isDirectory)
    }

    private var manifest: URL { plugin.appending(path: "plugin.json") }
    private var hooks: URL { plugin.appending(path: "hooks.json") }
    private var installedBridge: URL { plugin.appending(path: Self.bridgeName) }

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    /// Whether the folder is LiteIsland's, even if some of its files are missing or outdated.
    public var isInstalled: Bool {
        guard let data = try? Data(contentsOf: manifest),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return manifest[Self.ownerKey] as? String == Self.owner
    }

    /// Also brings an existing installation up to date.
    ///
    /// - Throws: Without touching anything if the folder holds files that are not LiteIsland's.
    public func install() throws {
        let bridge = try Data(contentsOf: bridge)
        guard isInstalled || isVacant else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: plugin])
        }
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        // The manifest comes first, because it tells whose folder this is, even if the rest fails.
        // The hooks come last, so that they never point to a bridge that is not there yet.
        try Self.write(Self.json([
            "name": Self.name,
            Self.ownerKey: Self.owner,
            "description": "Shows Antigravity conversations in the notch with LiteIsland. Managed by the app.",
        ]), to: manifest)
        try Self.write(bridge, to: installedBridge, permissions: 0o755)
        try Self.write(Self.json([Self.name: Self.hookDefinitions]), to: hooks)
    }

    public func uninstall() throws {
        guard isInstalled else { return }
        // In reverse, so that an interrupted removal can be repeated.
        for file in [hooks, installedBridge].flatMap({ [$0, Self.temporary(for: $0)] })
            + [Self.temporary(for: manifest), manifest] {
            do {
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileNoSuchFile {}
        }
        // Fails for a folder that is not empty, and thereby keeps whatever else the user put there.
        rmdir(plugin.path(percentEncoded: false))
    }

    /// Whether there is nothing in the folder yet, if it exists at all. An installation that was
    /// interrupted right at its start leaves only a temporary file.
    private var isVacant: Bool {
        let path = plugin.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return true }
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return contents.allSatisfy { [".DS_Store", Self.temporary(for: manifest).lastPathComponent].contains($0) }
    }

    /// Both hooks take a plain list of handlers. Antigravity silently ignores any other shape.
    private static var hookDefinitions: [String: Any] {
        Dictionary(uniqueKeysWithValues: AntigravityHook.allCases.map { hook in
            (hook.rawValue, [["type": "command", "command": command(for: hook), "timeout": 5]])
        })
    }

    /// Antigravity runs the hooks of a plugin inside its folder. A bridge that is gone must not
    /// show up as an error there.
    private static func command(for hook: AntigravityHook) -> String {
        "[ ! -x ./\(bridgeName) ] || ./\(bridgeName) --agent antigravity --event \(hook.rawValue)"
    }

    private static func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private static func temporary(for file: URL) -> URL {
        file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).new")
    }

    /// Replaces the file in one step, and only if it differs.
    private static func write(_ data: Data, to file: URL, permissions: Int = 0o644) throws {
        let path = file.path(percentEncoded: false)
        let current = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        if current == permissions, FileManager.default.contents(atPath: path) == data { return }
        // Antigravity may be running the old bridge right now, so its file must not be written to.
        let temporary = temporary(for: file)
        try data.write(to: temporary)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: temporary.path(percentEncoded: false))
        guard rename(temporary.path(percentEncoded: false), path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: file])
        }
    }
}
