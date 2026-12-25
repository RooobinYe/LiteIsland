import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Pi installer")
final class PiInstallerTests {
    private let home = URL.temporaryDirectory.appending(path: "Lite Island's \"\(UUID())\"", directoryHint: .isDirectory)
    private var folder: URL { home.appending(path: ".pi/agent/extensions/pi-liteisland") }
    private var file: URL { folder.appending(path: "index.ts") }
    private var installer: PiInstaller { PiInstaller(home: home) }

    init() throws {
        try add("Theirs", to: home.appending(path: ".pi/agent/extensions/pi-codeisland/index.ts"))
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func add(_ content: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: file)
    }

    /// Every file and folder, with the content of files and the target of links.
    private func contents() throws -> [String: String] {
        let root = home.path(percentEncoded: false)
        return try Dictionary(uniqueKeysWithValues: FileManager.default.subpathsOfDirectory(atPath: root).map { path in
            let link = try? FileManager.default.destinationOfSymbolicLink(atPath: root + path)
            return (path, link ?? (try? String(contentsOfFile: root + path, encoding: .utf8)) ?? "folder")
        })
    }

    private func inode() throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.systemFileNumber] as? Int
    }

    @Test("connecting twice changes nothing further, and disconnecting leaves everything else alone")
    func roundTrip() throws {
        let before = try contents()
        #expect(installer.isAgentPresent)
        #expect(!installer.isInstalled)

        try installer.install()
        #expect(installer.isInstalled)
        let installed = try contents(), inode = try inode()
        #expect(installed.count == before.count + 2)
        try installer.install()
        #expect(try contents() == installed)
        #expect(try self.inode() == inode)

        try installer.uninstall()
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try contents() == before)
    }

    @Test("without Pi there is nothing to connect to")
    func absent() {
        #expect(!PiInstaller(home: home.appending(path: "elsewhere")).isAgentPresent)
    }

    @Test("an update replaces an older version in one step")
    func update() throws {
        try add(PiExtension.header + ", older version", to: file)
        #expect(installer.isInstalled)
        let old = try inode()
        try installer.install()
        #expect(try String(contentsOf: file, encoding: .utf8) == PiExtension.source)
        #expect(try inode() != old)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["index.ts"])
    }

    @Test("a folder with someone else's files is neither taken over nor removed", arguments: [
        "index.ts", "index.js", "package.json", "lib/helper.ts",
    ])
    func foreignFolder(path: String) throws {
        try add("Mine", to: folder.appending(path: path))
        let before = try contents()
        #expect(throws: (any Error).self) { try installer.install() }
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try contents() == before)
    }

    @Test("a link is not followed to someone else's file", arguments: ["index.ts", ".index.ts.new"])
    func foreignLink(name: String) throws {
        let target = home.appending(path: "notes.txt")
        try add("Mine", to: target)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: name), withDestinationURL: target)
        try? installer.install()
        try installer.uninstall()
        #expect(try String(contentsOf: target, encoding: .utf8) == "Mine")
    }

    @Test("disconnecting keeps files that were added later")
    func addedFiles() throws {
        try installer.install()
        try add("Mine", to: folder.appending(path: "notes.md"))
        try installer.install()
        try installer.uninstall()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["notes.md"])
        #expect(!installer.isInstalled)
    }

    @Test("an empty folder and an interrupted installation can be completed", arguments: [nil, ".index.ts.new", ".DS_Store"])
    func incomplete(leftover: String?) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let leftover { try add("// Lite", to: folder.appending(path: leftover)) }
        #expect(!installer.isInstalled)
        try installer.install()
        #expect(try String(contentsOf: file, encoding: .utf8) == PiExtension.source)
        try installer.uninstall()
        #expect(!installer.isInstalled)
    }
}
