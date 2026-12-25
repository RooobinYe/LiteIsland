import SwiftUI

/// Colors the few lines of code that fit on a card.
///
/// Recognizes what most languages have in common, rather than parsing any of them: comments,
/// strings, numbers, keywords, and type names. Code without a known language stays plain, because it
/// may just as well be a program's output.
struct CodeHighlighter {
    enum Token: Equatable {
        case plain, comment, string, number, keyword, type
        /// The program that a shell command starts.
        case command
        case option
        case added, removed

        var color: Color? {
            switch self {
            case .plain: nil
            case .comment: .white.opacity(0.45)
            case .string, .added: Color(red: 0.62, green: 0.82, blue: 0.55)
            case .number, .option: Color(red: 0.53, green: 0.75, blue: 0.96)
            case .keyword, .removed: Color(red: 0.88, green: 0.58, blue: 0.83)
            case .type: Color(red: 0.49, green: 0.82, blue: 0.80)
            case .command: .highlight
            }
        }
    }

    struct Line {
        var tokens: [(text: String, token: Token)] = []

        var text: AttributedString {
            tokens.reduce(into: AttributedString()) { result, part in
                var text = AttributedString(part.text)
                text.foregroundColor = part.token.color
                result += text
            }
        }
    }

    private enum Family { case plain, shell, diff, code(comment: String) }

    static func lines(of code: String, language: String?) -> [Line] {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        switch family(of: language) {
        case .plain:
            return lines.map { Line(tokens: [($0, .plain)]) }
        case .diff:
            return lines.map { Line(tokens: [($0, $0.hasPrefix("+") ? .added : $0.hasPrefix("-") ? .removed : .plain)]) }
        case .shell:
            return shellLines(lines)
        case let .code(comment):
            var isInBlockComment = false
            return lines.map { Line(tokens: tokens(in: $0, comment: comment, isInBlockComment: &isInBlockComment)) }
        }
    }

    private static func family(of language: String?) -> Family {
        switch language?.lowercased() {
        case "bash", "sh", "zsh", "shell", "fish", "console", "shell-session", "shellsession", "terminal": .shell
        case "diff", "patch": .diff
        case "python", "py", "ruby", "rb", "yaml", "yml", "toml", "r", "perl", "elixir", "ini", "dockerfile", "makefile":
            .code(comment: "#")
        case "sql", "lua", "haskell", "hs": .code(comment: "--")
        case "swift", "javascript", "js", "jsx", "typescript", "ts", "tsx", "json", "jsonc", "json5", "c", "h", "cpp", "c++",
             "objc", "objective-c", "csharp", "cs", "java", "kotlin", "kt", "go", "rust", "rs", "php", "dart", "scala",
             "zig", "css", "scss":
            .code(comment: "//")
        default: .plain
        }
    }

    // MARK: - Shell

    private static func shellLines(_ lines: [String]) -> [Line] {
        // A transcript of a terminal marks its commands; everything else is output.
        let isTranscript = lines.contains { $0.hasPrefix("$ ") }
        var continues = false
        return lines.map { line in
            let isMarked = line.hasPrefix("$ ")
            if isTranscript, !isMarked, !continues { return Line(tokens: [(line, .plain)]) }
            defer { continues = line.hasSuffix("\\") }
            let command = shellTokens(in: isMarked ? String(line.dropFirst(2)) : line, startsCommand: !continues)
            return Line(tokens: isMarked ? [("$ ", .plain)] + command : command)
        }
    }

    private static let shellKeywords: Set<String> = [
        "if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "until", "case", "esac", "function",
    ]

    private static func shellTokens(in line: String, startsCommand: Bool) -> [(text: String, token: Token)] {
        var scanner = Scanner(line)
        var expectsCommand = startsCommand
        while let next = scanner.peek {
            if next.isWhitespace {
                scanner.take(.plain) { $0.isWhitespace }
            } else if next == "#", scanner.isAtWordStart {
                scanner.takeRest(.comment)
            } else if next == "\"" || next == "'", scanner.takeString(next) {
                expectsCommand = false
            } else if "|&;(".contains(next) {
                scanner.takeOne(.plain)
                expectsCommand = true
            } else {
                let isWordStart = scanner.isAtWordStart
                let word = scanner.word { !$0.isWhitespace && !"|&;()\"'".contains($0) }
                if word.isEmpty {
                    scanner.takeOne(.plain)
                } else if shellKeywords.contains(word), expectsCommand || word == "in" {
                    scanner.take(word, .keyword)
                    expectsCommand = !["for", "in", "case", "function"].contains(word)
                } else if expectsCommand, word.contains("="), !word.hasPrefix("=") {
                    // A variable for the command that follows.
                    scanner.take(word, .plain)
                } else if expectsCommand {
                    scanner.take(word, .command)
                    expectsCommand = false
                } else {
                    scanner.take(word, word.hasPrefix("-") && isWordStart ? .option : word.hasPrefix("$") ? .type : .plain)
                }
            }
        }
        return scanner.tokens
    }

    // MARK: - Other languages

    /// Words that are reserved in at least one common language and rarely a name in another.
    private static let keywords: Set<String> = [
        "abstract", "actor", "and", "as", "async", "await", "break", "case", "catch", "class", "const", "continue",
        "def", "default", "defer", "del", "do", "elif", "else", "enum", "except", "export", "extends", "extension",
        "false", "False", "final", "finally", "fn", "for", "from", "func", "function", "go", "guard", "if", "impl",
        "implements", "import", "in", "init", "interface", "is", "lambda", "let", "match", "mod", "mut", "mutating",
        "namespace", "new", "nil", "None", "nonisolated", "not", "null", "or", "override", "package", "pass", "private",
        "protected", "protocol", "pub", "public", "raise", "return", "self", "Self", "some", "static", "struct", "super",
        "switch", "this", "throw", "throws", "trait", "true", "True", "try", "type", "typealias", "typeof", "undefined",
        "use", "using", "var", "void", "where", "while", "with", "yield",
    ]
    private static let sqlKeywords: Set<String> = [
        "add", "all", "alter", "and", "as", "asc", "by", "create", "delete", "desc", "distinct", "drop", "exists", "from",
        "group", "having", "in", "index", "inner", "insert", "into", "is", "join", "key", "left", "like", "limit", "not",
        "null", "on", "or", "order", "outer", "primary", "references", "right", "select", "set", "table", "union",
        "unique", "update", "values", "view", "where", "with",
    ]

    private static func tokens(
        in line: String, comment: String, isInBlockComment: inout Bool
    ) -> [(text: String, token: Token)] {
        var scanner = Scanner(line)
        while let next = scanner.peek {
            if isInBlockComment {
                isInBlockComment = !scanner.take(through: "*/", .comment)
            } else if comment == "//", scanner.starts(with: "/*") {
                isInBlockComment = true
            } else if scanner.starts(with: comment), comment != "#" || scanner.isAtWordStart {
                scanner.takeRest(.comment)
            } else if "\"'`".contains(next), scanner.takeString(next) {
                continue
            } else if next.isLetter || next == "_" {
                let word = scanner.word { $0.isLetter || $0.isNumber || $0 == "_" }
                let isKeyword = comment == "--" ? sqlKeywords.contains(word.lowercased()) : keywords.contains(word)
                // A property such as `.default` or `config.type` is a name.
                if isKeyword, scanner.previous != "." {
                    scanner.take(word, .keyword)
                } else {
                    scanner.take(word, next.isUppercase ? .type : .plain)
                }
            } else if next.isNumber {
                scanner.take(.number) { $0.isHexDigit || "._xob".contains($0) }
            } else {
                scanner.takeOne(.plain)
            }
        }
        return scanner.tokens
    }
}

/// Splits one line into tokens, from left to right.
private struct Scanner {
    private var rest: Substring
    private(set) var previous: Character?
    private(set) var tokens: [(text: String, token: CodeHighlighter.Token)] = []

    init(_ line: String) { rest = line[...] }

    var peek: Character? { rest.first }
    var isAtWordStart: Bool { previous?.isWhitespace ?? true }

    func starts(with text: String) -> Bool { rest.hasPrefix(text) }
    func word(while condition: (Character) -> Bool) -> String { String(rest.prefix(while: condition)) }

    /// - Parameter text: What `rest` starts with.
    mutating func take(_ text: String, _ token: CodeHighlighter.Token) {
        guard let last = text.last else { return }
        rest = rest.dropFirst(text.count)
        previous = last
        if tokens.last?.token == token {
            tokens[tokens.count - 1].text += text
        } else {
            tokens.append((text, token))
        }
    }

    mutating func take(_ token: CodeHighlighter.Token, while condition: (Character) -> Bool) {
        take(word(while: condition), token)
    }

    mutating func takeOne(_ token: CodeHighlighter.Token) { take(String(rest.prefix(1)), token) }
    mutating func takeRest(_ token: CodeHighlighter.Token) { take(String(rest), token) }

    /// - Returns: Whether the end was found. Takes everything otherwise.
    mutating func take(through end: String, _ token: CodeHighlighter.Token) -> Bool {
        guard let range = rest.range(of: end) else {
            takeRest(token)
            return false
        }
        take(String(rest[..<range.upperBound]), token)
        return true
    }

    /// - Returns: False if the quote is never closed, as for an apostrophe. Takes nothing then.
    mutating func takeString(_ quote: Character) -> Bool {
        var isEscaped = false
        for index in rest.indices.dropFirst() {
            if isEscaped {
                isEscaped = false
            } else if rest[index] == "\\" {
                isEscaped = true
            } else if rest[index] == quote {
                take(String(rest[...index]), .string)
                return true
            }
        }
        return false
    }
}
