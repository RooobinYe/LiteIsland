import Foundation
import LiteIslandCore

/// Adds LiteIsland's hooks to `~/.codex/hooks.json`, which the user and other apps share.
///
/// Codex runs a hook only after the user has reviewed it. It remembers the review by the hook's
/// position in the file and by its exact definition, so both of them have to stay the same:
/// - LiteIsland's hooks go to the end of each list, and stay where they are from then on.
/// - They call a copy of the bridge at a fixed path, which an update can replace without a new review.
public struct CodexInstaller: AgentInstaller {
    public let agent = AgentKind.codex
    public let path = "~/.codex/hooks.json"
    public let notice: String? = "Review the hooks in Codex: /hooks or Settings"

    /// Marks the place of removed hooks if others follow, which would otherwise need a new review.
    private static let vacated = "liteisland-removed"

    private let configuration: URL
    private let bridge: URL
    private let installedBridge: URL

    /// - Parameters:
    ///   - bridge: The `liteisland-bridge` to copy.
    ///   - home: Replaced in tests.
    public init(bridge: URL, home: URL = .homeDirectory) {
        self.bridge = bridge
        configuration = home.appending(path: ".codex", directoryHint: .isDirectory)
        // LiteIsland's own folder, so there is nothing of others to run into.
        installedBridge = home.appending(path: "Library/Application Support/LiteIsland/codex/liteisland-bridge")
    }

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    public var isInstalled: Bool {
        guard let hooks = try? HooksFile(in: configuration).hooks else { return false }
        return hooks.values.joined().contains { handlers(in: $0).contains(where: isOwn) }
    }

    /// Also brings an existing installation up to date.
    ///
    /// - Throws: Without touching `hooks.json` if it is not what Codex expects.
    public func install() throws {
        var file = try HooksFile(in: configuration)
        // The hooks come last, so that they never point to a bridge that is not there yet.
        let bridge = try Data(contentsOf: bridge)
        try FileManager.default.createDirectory(
            at: installedBridge.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Self.write(bridge, to: installedBridge, permissions: 0o755)

        for event in Set(file.hooks.keys).subtracting(CodexHook.allCases.map(\.rawValue)) {
            removeOwn(from: &file.hooks[event, default: []])
        }
        for hook in CodexHook.allCases { add(hook, to: &file.hooks[hook.rawValue, default: []]) }
        try file.save(using: Self.write)
    }

    public func uninstall() throws {
        var file = try HooksFile(in: configuration)
        for event in file.hooks.keys { removeOwn(from: &file.hooks[event, default: []]) }
        try file.save(using: Self.write)
        do {
            try FileManager.default.removeItem(at: installedBridge)
        } catch CocoaError.fileNoSuchFile {}
        // Fails for a folder that is not empty.
        rmdir(installedBridge.deletingLastPathComponent().path(percentEncoded: false))
    }

    // MARK: - Hooks

    private func add(_ hook: CodexHook, to groups: inout [Any]) {
        // Codex allows no more than 3 seconds for some of them.
        let command: [String: Any] = ["type": "command", "command": command(for: hook), "timeout": 3]
        var group: [String: Any] = ["hooks": [command]]
        group["matcher"] = hook.matcher
        if let index = groups.firstIndex(where: { handlers(in: $0).contains(where: isOwn) }) {
            let handlers = handlers(in: groups[index])
            if !handlers.allSatisfy(isOwn), let shared = groups[index] as? [String: Any] {
                group = shared
                group["hooks"] = handlers.map { isOwn($0) ? command : $0 }
            }
            groups[index] = group
        } else if let index = groups.firstIndex(where: isVacated) {
            groups[index] = group
        } else {
            groups.append(group)
        }
    }

    private func removeOwn(from groups: inout [Any]) {
        for index in groups.indices {
            let handlers = handlers(in: groups[index]), others = handlers.filter { !isOwn($0) }
            guard others.count < handlers.count, var group = groups[index] as? [String: Any] else { continue }
            group["hooks"] = others
            if others.isEmpty { group["matcher"] = Self.vacated }
            groups[index] = group
        }
        while let last = groups.last, isVacated(last) { groups.removeLast() }
    }

    private func isVacated(_ group: Any) -> Bool {
        (group as? [String: Any])?["matcher"] as? String == Self.vacated && handlers(in: group).isEmpty
    }

    private func handlers(in group: Any) -> [Any] { (group as? [String: Any])?["hooks"] as? [Any] ?? [] }

    private func isOwn(_ handler: Any) -> Bool {
        ((handler as? [String: Any])?["command"] as? String)?.hasPrefix(commandPrefix) == true
    }

    /// Stays silent if the bridge is gone, as for sessions that are still open after disconnecting.
    private func command(for hook: CodexHook) -> String {
        "\(commandPrefix) --event \(hook.rawValue)"
    }

    private var commandPrefix: String {
        let path = installedBridge.path(percentEncoded: false).replacing("'", with: #"'\''"#)
        return "[ ! -x '\(path)' ] || '\(path)' --agent codex"
    }

    // MARK: - Files

    /// Replaces the file in one step, and only if it differs.
    private static func write(_ data: Data, to file: URL, permissions: Int) throws {
        let path = file.path(percentEncoded: false)
        let current = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        if current == permissions, FileManager.default.contents(atPath: path) == data { return }
        let temporary = file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).liteisland")
        let temporaryPath = temporary.path(percentEncoded: false)
        // Left over from an interrupted attempt.
        try? FileManager.default.removeItem(at: temporary)
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: permissions]
        guard FileManager.default.createFile(atPath: temporaryPath, contents: data, attributes: attributes),
              rename(temporaryPath, path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: file])
        }
    }
}

/// `hooks.json` with everything in it, whether LiteIsland knows it or not.
private struct HooksFile {
    /// Groups of hooks by event.
    var hooks: [String: [Any]]
    private let root: [String: Any]
    private let original: NSDictionary?
    /// Where the file really is, as some people only link to it.
    private let url: URL
    private let isLink: Bool
    private let permissions: Int

    /// - Throws: If the file exists but is not of the form that Codex reads.
    init(in configuration: URL) throws {
        let link = configuration.appending(path: "hooks.json").path(percentEncoded: false)
        isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) != nil
        url = URL(filePath: link).resolvingSymlinksInPath()
        // Does not follow a link, so one that leads nowhere fails below instead of being replaced.
        do {
            _ = try FileManager.default.attributesOfItem(atPath: link)
        } catch CocoaError.fileReadNoSuchFile {
            (hooks, root, original, permissions) = ([:], [:], nil, 0o600)
            return
        }
        let corrupt = CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw corrupt
        }
        if let value = root["hooks"] {
            guard let hooks = value as? [String: [Any]] else { throw corrupt }
            self.hooks = hooks
        } else {
            hooks = [:]
        }
        self.root = root
        original = root as NSDictionary
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        permissions = attributes[.posixPermissions] as? Int ?? 0o600
    }

    /// Leaves a file alone that says the same already, and removes one that has nothing left in it.
    func save(using write: (Data, URL, Int) throws -> Void) throws {
        var root = root
        let previous = root["hooks"] as? [String: [Any]] ?? [:]
        // An event that was listed without any hooks before stays that way.
        let hooks = hooks.filter { !$0.value.isEmpty || previous[$0.key]?.isEmpty == true }
        root["hooks"] = hooks.isEmpty && previous.isEmpty ? root["hooks"] : hooks
        guard original != root as NSDictionary else { return }
        if hooks.isEmpty, root.count == 1, !isLink { return try FileManager.default.removeItem(at: url) }
        if original == nil, root.isEmpty { return }
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try write(JSONSerialization.data(withJSONObject: root, options: options), url, permissions)
    }
}
