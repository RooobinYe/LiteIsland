import Foundation

extension AttributedString {
    /// Parses Markdown without losing the `*`, `~`, and `__` that are meant literally.
    ///
    /// Apple's parser takes them for markup wherever CommonMark allows it, so `2*3*4`, `5~10`,
    /// `src/*.swift`, and `__init__.py` lose characters. Escaping them with backslashes would show
    /// up in code, which only a parser can tell apart reliably. Stand-ins that mean nothing in
    /// Markdown come out the same everywhere.
    init(preservingLiteralsIn source: String, options: MarkdownParsingOptions) throws {
        let hidden = MarkdownLiterals.hide(in: source)
        self = try AttributedString(markdown: hidden, options: options)
        if hidden != source { self = MarkdownLiterals.restore(in: self) }
    }
}

/// Finds the marks that cannot be meant as markup, by rules that are stricter than CommonMark's:
///
/// - `*`, `**`, and `~~` only count in pairs around whole words, or around Chinese, which has no
///   spaces between them. Arithmetic does not form such a pair, nor do most glob patterns.
/// - `**/build/**` would be such a pair, but is a glob pattern. `**/compact**` is a bold command.
/// - A single `~` never strikes text through. It is a range, an estimate, or the home folder.
/// - `__name__` is a Python name.
enum MarkdownLiterals {
    /// Private-use characters that no font or app is known to use.
    private static let standIns: [Character: Character] = [
        "*": "\u{10FF00}", "_": "\u{10FF01}", "~": "\u{10FF02}",
    ]
    private static let originals = Dictionary(uniqueKeysWithValues: standIns.map { ($1, $0) })

    /// Marks that may still turn out to open a pair.
    private struct Opener {
        let mark: Character
        let range: Range<Int>
        /// How many of the marks still have no counterpart, as in `***both* bold**`.
        var remaining: Int
        var isMarkup: Bool
    }

    static func restore(in parsed: AttributedString) -> AttributedString {
        parsed.runs.reduce(into: AttributedString()) { result, run in
            let text = String(parsed[run.range].characters.map { originals[$0] ?? $0 })
            result += AttributedString(text, attributes: run.attributes)
        }
    }

    static func hide(in source: String) -> String {
        guard source.utf8.contains(where: { "*_~".utf8.contains($0) }) else { return source }
        var text = Array(source)
        var literals: [Range<Int>] = []
        var openers: [Opener] = []

        func dropOpeners(from start: Int = 0) {
            literals += openers[start...].filter { !$0.isMarkup }.map(\.range)
            openers.removeSubrange(start...)
        }

        var index = 0
        while index < text.count {
            let mark = text[index]
            var end = index + 1
            switch mark {
            case "\\":
                end += 1
            case "`":
                end = endOfRun(in: text, at: index)
                // The content of a code block does not matter, but must not pair up with text.
                if end - index >= 3 { dropOpeners() } else { end = endOfCode(in: text, from: end, ticks: end - index) ?? end }
            case "_":
                end = endOfRun(in: text, at: index)
                guard end - index == 2 else { break }
                let name = text[end...].prefix { $0 == "_" || $0.isWordCharacter }
                if name.count > 2, name.suffix(2) == ["_", "_"] {
                    literals += [index..<end, name.endIndex - 2..<name.endIndex]
                }
                end = name.endIndex
            case "~" where endOfRun(in: text, at: index) == end:
                literals.append(index..<end)
            case "*", "~":
                end = endOfRun(in: text, at: index)
                if mark == "~", end - index >= 3 {
                    dropOpeners()
                    break
                }
                let before = index > 0 ? text[index - 1] : " "
                let after = end < text.count ? text[end] : " "
                // A bullet, a divider, or a lone operator.
                if before.isWhitespace, after.isWhitespace { break }
                if mark == "*", end - index == 2, before == "/",
                   let match = openers.lastIndex(where: { $0.mark == mark && $0.range.count == 2 }),
                   text[openers[match].range.upperBound] == "/" {
                    dropOpeners(from: match)
                    literals.append(index..<end)
                    break
                }

                var remaining = end - index
                // `**S**cope` stresses the start of a word, unlike the marks in `2**10`.
                let isWordStart = remaining == 2 && openers.last.map {
                    $0.mark == mark && $0.remaining == 2 && text[$0.range.upperBound..<index].allSatisfy(\.isWordCharacter)
                } == true
                if isWordStart || canClose(before: before, after: after) {
                    // Only three or more marks can belong to several pairs.
                    while remaining > 0, let match = openers.lastIndex(where: { $0.mark == mark && $0.remaining == remaining })
                        ?? openers.lastIndex(where: { $0.mark == mark && max($0.remaining, remaining) >= 3 }) {
                        dropOpeners(from: match + 1)
                        let paired = min(remaining, openers[match].remaining)
                        remaining -= paired
                        openers[match].remaining -= paired
                        openers[match].isMarkup = true
                        if openers[match].remaining == 0 { openers.removeLast() }
                    }
                }
                let isMarkup = remaining < end - index
                if remaining > 0, canOpen(before: before, after: after, isSingleStar: mark == "*" && end - index == 1) {
                    openers.append(Opener(mark: mark, range: index..<end, remaining: remaining, isMarkup: isMarkup))
                } else if !isMarkup {
                    literals.append(index..<end)
                }
            case _ where mark.isNewline && isBlankLine(in: text, at: end):
                dropOpeners()
            default:
                break
            }
            index = end
        }
        dropOpeners()

        for position in literals.joined() { text[position] = standIns[text[position]]! }
        return String(text)
    }

    // MARK: - Rules

    private static func canClose(before: Character, after: Character) -> Bool {
        // CommonMark's own rule: what comes before belongs to the text that ends here.
        guard !before.isWhitespace, !before.isMark || after.isWhitespace || after.isMark else { return false }
        return !(before.isWordCharacter && after.isWordCharacter)
    }

    private static func canOpen(before: Character, after: Character, isSingleStar: Bool) -> Bool {
        guard !after.isWhitespace, !after.isMark || before.isWhitespace || before.isMark else { return false }
        // Within an expression, such as `(a+b)*c`.
        if before.isWordCharacter || ")]}`".contains(before), after.columns == 1 { return false }
        // On its own, such as `"*"` or `count(*)`.
        if ")]},;:!?”’）】」』》，。；：！？、".contains(after) || before == after && before.isMark { return false }
        // `src/*`, `*.swift`, `com.example.*`
        return !isSingleStar || !("/.".contains(before) || "/.".contains(after))
    }

    // MARK: - Scanning

    private static func endOfRun(in text: [Character], at start: Int) -> Int {
        text[start...].firstIndex { $0 != text[start] } ?? text.count
    }

    /// The end of the code after the opening backticks. Nil if they are literal.
    private static func endOfCode(in text: [Character], from start: Int, ticks: Int) -> Int? {
        var index = start
        while index < text.count {
            guard text[index] == "`" else {
                index += 1
                if text[index - 1].isNewline, isBlankLine(in: text, at: index) { return nil }
                continue
            }
            let end = endOfRun(in: text, at: index)
            if end - index == ticks { return end }
            if end - index >= 3 { return nil }
            index = end
        }
        return nil
    }

    private static func isBlankLine(in text: [Character], at start: Int) -> Bool {
        text[start...].first { $0 != " " && $0 != "\t" }?.isNewline ?? true
    }
}

private extension Character {
    /// Of a script that puts spaces between words.
    var isWordCharacter: Bool { (isLetter || isNumber) && columns == 1 }
    /// What CommonMark calls punctuation.
    var isMark: Bool { isPunctuation || isASCII && isSymbol }
}
