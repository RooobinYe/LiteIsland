import Foundation

/// A folder that belongs to LiteIsland within the configuration of an agent.
///
/// Its first file marks it as LiteIsland's. Without that mark, nothing in it is ever written or removed.
struct OwnedFolder {
    let url: URL
    /// Paths within the folder, in the order they are written. The first one is the mark, so that an
    /// interrupted installation is recognized. Whatever needs the others to be there comes last.
    let files: [String]
    /// Whether the content of the first file is LiteIsland's, in this version or another.
    let isMark: (Data) -> Bool

    private var mark: URL { url.appending(path: files[0]) }

    /// Even if some of its files are missing or outdated.
    var isInstalled: Bool {
        FileManager.default.contents(atPath: mark.path(percentEncoded: false)).map(isMark) ?? false
    }

    /// Also brings an existing installation up to date.
    ///
    /// - Parameter contents: One for each of `files`.
    /// - Throws: Without touching anything if the folder holds files that are not LiteIsland's.
    func install(_ contents: [(data: Data, permissions: Int)]) throws {
        guard isInstalled || isVacant else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: url])
        }
        for (path, content) in zip(files, contents) {
            let file = url.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try AtomicFile.write(content.data, to: file, permissions: content.permissions)
            for leftover in leftovers(of: file) { try Self.remove(leftover) }
        }
    }

    func uninstall() throws {
        guard isInstalled else { return }
        // The mark goes last, so that an interrupted removal can be repeated.
        for path in files.reversed() {
            let file = url.appending(path: path)
            for file in leftovers(of: file) + [file] { try Self.remove(file) }
        }
        // Fails for a folder that is not empty, and thereby keeps whatever else the user put there.
        let folders = Set(files.map { url.appending(path: $0).deletingLastPathComponent().path(percentEncoded: false) })
        for folder in folders.sorted(by: >) { rmdir(folder) }
        rmdir(url.path(percentEncoded: false))
    }

    /// What an interrupted installation may leave behind, also one by an earlier version.
    private func leftovers(of file: URL) -> [URL] {
        [
            AtomicFile.temporary(for: file),
            file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).new"),
        ]
    }

    private static func remove(_ file: URL) throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {}
    }

    /// Whether there are no files in the folder yet, if it exists at all. An installation that was
    /// interrupted right at its start leaves only a temporary file.
    private var isVacant: Bool {
        let root = url.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: root) else { return true }
        guard let paths = try? FileManager.default.subpathsOfDirectory(atPath: root) else { return false }
        let ignored = [".DS_Store"] + leftovers(of: mark).map(\.lastPathComponent)
        return paths.allSatisfy { path in
            let item = url.appending(path: path)
            if ignored.contains(item.lastPathComponent) { return true }
            // Does not follow links.
            let type = try? FileManager.default.attributesOfItem(atPath: item.path(percentEncoded: false))[.type]
            return type as? FileAttributeType == .typeDirectory
        }
    }
}

enum AtomicFile {
    /// Replaces the file in one step, and only if it differs. The agent may be using the old one
    /// right now, so that one must not be written to.
    static func write(_ data: Data, to file: URL, permissions: Int = 0o644) throws {
        let path = file.path(percentEncoded: false)
        let current = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        if current == permissions, FileManager.default.contents(atPath: path) == data { return }
        let temporary = temporary(for: file), temporaryPath = temporary.path(percentEncoded: false)
        // Left over from an interrupted attempt.
        try? FileManager.default.removeItem(at: temporary)
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: permissions]
        guard FileManager.default.createFile(atPath: temporaryPath, contents: data, attributes: attributes),
              rename(temporaryPath, path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: file])
        }
    }

    static func temporary(for file: URL) -> URL {
        file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).liteisland")
    }

    static func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
