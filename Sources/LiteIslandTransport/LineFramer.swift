import Foundation

/// Splits a byte stream into newline-delimited lines while holding at most `maxLineBytes`.
/// An oversized line is discarded up to its newline; the lines after it are unaffected.
struct LineFramer {
    private let maxLineBytes: Int
    private var partial = Data()
    private var isDiscarding = false
    private(set) var oversizedLineCount = 0

    init(maxLineBytes: Int = HookWire.maxLineBytes) {
        self.maxLineBytes = maxLineBytes
    }

    /// Returns the non-empty lines completed by `chunk`, without their newlines.
    mutating func append(_ chunk: Data) -> [Data] {
        var lines: [Data] = []
        var rest = chunk[...]
        while let end = rest.firstIndex(of: HookWire.newline) {
            accumulate(rest[..<end])
            if !isDiscarding, !partial.isEmpty {
                lines.append(partial)
            }
            partial = Data()
            isDiscarding = false
            rest = rest[(end + 1)...]
        }
        accumulate(rest)
        return lines
    }

    private mutating func accumulate(_ bytes: Data) {
        guard !isDiscarding else { return }
        if partial.count + bytes.count > maxLineBytes {
            partial = Data()
            isDiscarding = true
            oversizedLineCount += 1
        } else {
            partial.append(bytes)
        }
    }
}
