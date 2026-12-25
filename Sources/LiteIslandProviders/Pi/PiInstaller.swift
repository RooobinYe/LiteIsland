import Foundation
import LiteIslandCore

/// Installs the extension in a folder of its own, where Pi finds it without any change to the user's
/// settings: `~/.pi/agent/extensions/pi-liteisland/index.ts`
public struct PiInstaller: AgentInstaller {
    public let agent = AgentKind.pi
    public let path = "~/.pi/agent/extensions/pi-liteisland"
    public let notice: String? = "Run /reload in open sessions"

    private let configuration: URL

    /// - Parameter home: Replaced in tests.
    public init(home: URL = .homeDirectory) {
        configuration = home.appending(path: ".pi/agent", directoryHint: .isDirectory)
    }

    private var folder: OwnedFolder {
        OwnedFolder(
            url: configuration.appending(path: "extensions/pi-liteisland", directoryHint: .isDirectory),
            files: ["index.ts"]
        ) { $0.starts(with: Data(PiExtension.header.utf8)) }
    }

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    public var isInstalled: Bool { folder.isInstalled }

    public func install() throws { try folder.install([(Data(PiExtension.source.utf8), 0o644)]) }

    public func uninstall() throws { try folder.uninstall() }
}
