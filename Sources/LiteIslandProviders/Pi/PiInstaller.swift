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

    private var folder: URL { configuration.appending(path: "extensions/pi-liteisland", directoryHint: .isDirectory) }
    private var file: URL { folder.appending(path: "index.ts") }
    /// What an interrupted installation may leave behind.
    private var temporaryFile: URL { folder.appending(path: Self.temporaryName) }
    private static let temporaryName = ".index.ts.new"

    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: configuration.path(percentEncoded: false)) }

    /// Whether the extension there is LiteIsland's, in this version or another.
    public var isInstalled: Bool {
        FileManager.default.contents(atPath: file.path(percentEncoded: false))?
            .starts(with: Data(PiExtension.header.utf8)) == true
    }

    /// Also brings an existing installation up to date.
    ///
    /// - Throws: Without touching anything if the folder holds files that are not LiteIsland's.
    public func install() throws {
        guard isInstalled || isVacant else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: folder])
        }
        let source = Data(PiExtension.source.utf8)
        guard FileManager.default.contents(atPath: file.path(percentEncoded: false)) != source else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Pi may be loading the old version right now, so it is replaced in one step.
        unlink(temporaryFile.path(percentEncoded: false))
        try source.write(to: temporaryFile, options: .withoutOverwriting)
        guard rename(temporaryFile.path(percentEncoded: false), file.path(percentEncoded: false)) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: file])
        }
    }

    public func uninstall() throws {
        guard isInstalled else { return }
        try FileManager.default.removeItem(at: file)
        unlink(temporaryFile.path(percentEncoded: false))
        // Fails for a folder that is not empty, and thereby keeps whatever else the user put there.
        rmdir(folder.path(percentEncoded: false))
    }

    /// Whether there is nothing in the folder yet, if it exists at all.
    private var isVacant: Bool {
        let path = folder.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return true }
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return Set(contents).isSubset(of: [Self.temporaryName, ".DS_Store"])
    }
}
