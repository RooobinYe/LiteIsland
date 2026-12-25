import Foundation

/// A reply reduced to the few blocks that fit on a card.
///
/// Links and images become plain text: a click anywhere on a card must jump to its session.
struct ReplyMarkdown: Equatable {
    enum Block: Equatable {
        case text(AttributedString, isHeading: Bool = false)
        /// - Parameter marker: "•" or "1."; nil for an item's further paragraphs.
        case listItem(AttributedString, marker: String?, depth: Int)
        case code(String)
        /// Rows of cells. The first row is the header.
        case table([[AttributedString]])
    }

    /// Height budget shared by all blocks, in approximate lines of text.
    private static let maximumLines = 8
    /// Line width in columns: one for a Latin letter, two for a Chinese character.
    private static let columnsPerLine = 85
    /// Far more than can be shown, but bounded, because a reply can be of any length.
    private static let maximumCharacters = 4_000

    private(set) var blocks: [Block] = []
    /// Whether blocks or lines were left out.
    private(set) var isTruncated = false

    init(_ markdown: String) {
        let source = String(markdown.prefix(Self.maximumCharacters))
        isTruncated = source.count < markdown.count

        var remaining = Self.maximumLines
        for block in Self.parse(source) {
            guard remaining > 0 else {
                isTruncated = true
                return
            }
            let (fitted, lines) = Self.fit(block, into: remaining)
            if fitted != block { isTruncated = true }
            blocks.append(fitted)
            remaining -= lines
        }
    }

    private static func fit(_ block: Block, into limit: Int) -> (Block, lines: Int) {
        switch block {
        case let .text(text, _), let .listItem(text, _, _):
            let (fitted, lines) = fit(text, into: limit)
            return (block.replacingText(with: fitted), lines)
        case let .code(code):
            let lines = code.split(separator: "\n", omittingEmptySubsequences: false)
            return (.code(lines.prefix(limit).joined(separator: "\n")), min(lines.count, limit))
        case let .table(rows):
            return (.table(Array(rows.prefix(limit))), min(rows.count, limit))
        }
    }

    /// Follows the text the way it wraps on the card, including hard line breaks.
    private static func fit(_ text: AttributedString, into limit: Int) -> (AttributedString, lines: Int) {
        var lines = 1
        var column = 0
        for index in text.characters.indices {
            let character = text.characters[index]
            let width = character.isNewline ? 0 : character.columns
            if character.isNewline || column + width > columnsPerLine {
                guard lines < limit else { return (AttributedString(text[..<index]), limit) }
                lines += 1
                column = 0
            }
            column += width
        }
        return (text, lines)
    }

    // MARK: - Parsing

    private static func parse(_ source: String) -> [Block] {
        guard var document = try? AttributedString(
            markdown: source,
            options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        ) else { return [.text(AttributedString(source))] }
        document.link = nil
        document.imageURL = nil

        var blocks: [Block] = []
        var currentTable: Int?
        var currentRow: Int?
        var currentItem: Int?

        for (intent, range) in document.runs[\.presentationIntent] {
            var text = AttributedString(document[range])
            text.presentationIntent = nil
            text.listItemDelimiter = nil
            // Innermost first, e.g. paragraph, list item, list.
            let components = intent?.components ?? []

            if let table = components.first(where: { $0.kind.isTable }) {
                let row = components.first { $0.kind.isTableRow }?.identity
                if table.identity != currentTable {
                    currentTable = table.identity
                    currentRow = nil
                    blocks.append(.table([]))
                }
                guard case var .table(rows) = blocks.removeLast() else { continue }
                if row != currentRow || rows.isEmpty {
                    currentRow = row
                    rows.append([])
                }
                // Empty cells have no text and therefore no run; without them columns would shift.
                let column = components.lazy.compactMap(\.kind.tableColumn).first ?? 0
                while rows[rows.count - 1].count < column { rows[rows.count - 1].append("") }
                rows[rows.count - 1].append(text)
                blocks.append(.table(rows))
                continue
            }

            let itemIndex = components.firstIndex { $0.kind.listItemOrdinal != nil }
            if components.contains(where: { $0.kind.isCodeBlock }) {
                blocks.append(.code(String(text.characters).trimmingCharacters(in: .newlines)))
            } else if components.contains(where: { $0.kind == .thematicBreak }) {
                continue
            } else if let itemIndex, let ordinal = components[itemIndex].kind.listItemOrdinal {
                let item = components[itemIndex]
                let isOrdered = components.dropFirst(itemIndex + 1).first?.kind == .orderedList
                let marker = isOrdered ? "\(ordinal)." : "•"
                blocks.append(.listItem(
                    text,
                    marker: item.identity == currentItem ? nil : marker,
                    depth: components.count { $0.kind.listItemOrdinal != nil } - 1
                ))
                currentItem = item.identity
            } else {
                blocks.append(.text(text, isHeading: components.contains { $0.kind.isHeading }))
            }
        }
        return blocks
    }
}

private extension ReplyMarkdown.Block {
    func replacingText(with text: AttributedString) -> Self {
        switch self {
        case let .text(_, isHeading): .text(text, isHeading: isHeading)
        case let .listItem(_, marker, depth): .listItem(text, marker: marker, depth: depth)
        case .code, .table: self
        }
    }
}

private extension Character {
    /// Two for East Asian wide characters and emoji, otherwise one.
    var columns: Int {
        switch unicodeScalars.first?.value ?? 0 {
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F,
             0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD: 2
        default: 1
        }
    }
}

private extension PresentationIntent.Kind {
    var isTable: Bool { if case .table = self { true } else { false } }
    var isCodeBlock: Bool { if case .codeBlock = self { true } else { false } }
    var isHeading: Bool { if case .header = self { true } else { false } }
    var listItemOrdinal: Int? { if case let .listItem(ordinal) = self { ordinal } else { nil } }

    var tableColumn: Int? { if case let .tableCell(column) = self { column } else { nil } }

    var isTableRow: Bool {
        switch self {
        case .tableHeaderRow, .tableRow: true
        default: false
        }
    }
}
