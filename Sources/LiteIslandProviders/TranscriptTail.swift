import Foundation

/// The end of a transcript with one JSON object per line. Only ever read, and only that much.
enum TranscriptTail {
    private static let windowSize: UInt64 = 256 * 1024

    @concurrent
    static func read(path: String) async -> Data? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return nil }
        let start = size > windowSize ? size - windowSize : 0
        guard (try? file.seek(toOffset: start)) != nil else { return nil }
        return try? file.readToEnd()
    }

    /// The entries from the last to the first. A line cut off by the window is not valid JSON and
    /// therefore skipped, like any other of an unknown form.
    ///
    /// - Parameter marker: Skips the lines without this text, which is much faster than decoding them.
    static func entries<Entry: Decodable>(
        _ type: Entry.Type, in window: Data, containing marker: String? = nil
    ) -> some Sequence<Entry> {
        let marker = marker.map { Data($0.utf8) }
        return window.split(separator: UInt8(ascii: "\n")).reversed().lazy
            .filter { line in marker.map { line.range(of: $0) != nil } ?? true }
            .compactMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
