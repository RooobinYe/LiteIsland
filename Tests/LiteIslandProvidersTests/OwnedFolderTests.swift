import Foundation
@testable import LiteIslandProviders
import Testing

/// What the installers for Claude, Pi, and Antigravity share.
@Suite("Owned folder")
final class OwnedFolderTests {
    private let home = URL.temporaryDirectory.appending(path: "\(UUID())", directoryHint: .isDirectory)
    private var folder: OwnedFolder {
        OwnedFolder(url: home.appending(path: "liteisland", directoryHint: .isDirectory), files: ["mark", "sub/tool"]) {
            $0.starts(with: Data("Ours".utf8))
        }
    }

    init() throws { try add("Theirs", to: home.appending(path: "other/mark")) }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func install(_ version: String = "1") throws {
        try folder.install([(Data("Ours \(version)".utf8), 0o644), (Data("Tool \(version)".utf8), 0o755)])
    }

    /// Every file and folder, with the content of files and the target of links.
    private func contents() throws -> [String: String] {
        let root = home.path(percentEncoded: false)
        return try Dictionary(uniqueKeysWithValues: FileManager.default.subpathsOfDirectory(atPath: root).map { path in
            let link = try? FileManager.default.destinationOfSymbolicLink(atPath: root + path)
            return (path, link ?? (try? String(contentsOfFile: root + path, encoding: .utf8)) ?? "folder")
        })
    }

    @Test("installing twice writes nothing further, and uninstalling leaves nothing behind")
    func roundTrip() throws {
        let before = try contents(), tool = folder.url.appending(path: "sub/tool")
        try install()
        #expect(folder.isInstalled)
        #expect(FileManager.default.isExecutableFile(atPath: tool.path(percentEncoded: false)))
        let installed = try contents(), number = try inode(tool)
        try install()
        #expect(try contents() == installed)
        #expect(try inode(tool) == number)
        try folder.uninstall()
        try folder.uninstall()
        #expect(!folder.isInstalled)
        #expect(try contents() == before)
    }

    @Test("an update replaces files in one step, as the agent may be using them")
    func update() throws {
        try install()
        let tool = folder.url.appending(path: "sub/tool"), number = try inode(tool)
        try install("2")
        #expect(try String(contentsOf: tool, encoding: .utf8) == "Tool 2")
        #expect(try inode(tool) != number)
    }

    @Test("a folder with someone else's files is neither taken over nor removed", arguments: ["mark", "sub/tool", "notes/a.md"])
    func foreignFolder(path: String) throws {
        try add("Mine", to: folder.url.appending(path: path))
        let before = try contents()
        #expect(!folder.isInstalled)
        #expect(throws: (any Error).self) { try install() }
        try folder.uninstall()
        #expect(try contents() == before)
    }

    @Test("files that were added later survive")
    func addedFiles() throws {
        let before = try contents()
        try install()
        try add("Mine", to: folder.url.appending(path: "notes.md"))
        try install()
        try folder.uninstall()
        #expect(try contents() == before.merging(["liteisland": "folder", "liteisland/notes.md": "Mine"]) { $1 })
    }

    @Test("a link is not followed to someone else's file", arguments: ["mark", ".mark.liteisland", ".mark.new"])
    func foreignLink(name: String) throws {
        let target = home.appending(path: "notes.txt")
        try add("Mine", to: target)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.url.appending(path: name), withDestinationURL: target)
        try? install()
        try folder.uninstall()
        #expect(try String(contentsOf: target, encoding: .utf8) == "Mine")
    }

    /// Earlier versions wrote to `.new` files.
    @Test("an interrupted installation can be completed, and removed if it got as far as the mark", arguments: [
        [], [".mark.liteisland"], [".mark.new"], ["mark", "sub/.tool.liteisland"], ["mark", "sub/.tool.new"],
    ])
    func interrupted(files: [String]) throws {
        let before = try contents()
        func interrupt() throws {
            try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
            for file in files { try add("Ours, half", to: folder.url.appending(path: file)) }
        }
        try interrupt()
        try folder.uninstall()
        if files.contains("mark") { #expect(try contents() == before) }
        try interrupt()
        try install()
        #expect(folder.isInstalled)
        try folder.uninstall()
        #expect(try contents() == before)
    }

    @Test("Finder's own file neither prevents an installation nor gets removed")
    func finderFile() throws {
        let file = folder.url.appending(path: ".DS_Store")
        try add("Finder", to: file)
        try install()
        try folder.uninstall()
        #expect(try String(contentsOf: file, encoding: .utf8) == "Finder")
    }
}
