import Testing
@testable import LiteIslandUI

@Suite("CodeHighlighter")
struct CodeHighlighterTests {
    typealias Token = CodeHighlighter.Token

    /// The colored parts of the code.
    private func highlights(_ code: String, _ language: String?) -> [String] {
        CodeHighlighter.lines(of: code, language: language).flatMap(\.tokens)
            .filter { $0.token != .plain }.map { "\($0.token):\($0.text)" }
    }

    @Test("colors common languages", arguments: [
        ("let a = \"x\\\"y\" // z", "swift", ["keyword:let", "string:\"x\\\"y\"", "comment:// z"]),
        ("return Cache(size: 0xFF, 1.5)", "Swift", ["keyword:return", "type:Cache", "number:0xFF", "number:1.5"]),
        // Neither a keyword nor a comment.
        ("view.default # 1", "swift", ["number:1"]),
        ("x = None  # don't", "python", ["keyword:None", "comment:# don't"]),
        ("a /* b\nlet */ c", "js", ["comment:/* b", "comment:let */"]),
        ("{\"a\": true}", "json", ["string:\"a\"", "keyword:true"]),
        ("select A -- b", "sql", ["keyword:select", "type:A", "comment:-- b"]),
        ("-a\n+b\n c", "diff", ["removed:-a", "added:+b"]),
        ("let a = 1", nil, []),
        ("let a = 1", "brainfuck", []),
    ] as [(String, String?, [String])])
    func languages(code: String, language: String?, expected: [String]) {
        #expect(highlights(code, language) == expected)
    }

    @Test("colors shell commands", arguments: [
        ("swift run LiteIsland", ["command:swift"]),
        ("FOO=1 log show --last 10m | tail -8", ["command:log", "option:--last", "command:tail", "option:-8"]),
        ("# Build\nmake \\\n  all", ["comment:# Build", "command:make"]),
        // In a transcript only the marked lines are commands.
        ("$ git status\nOn branch main", ["command:git"]),
        ("cd \"$HOME/a b\" && ls", ["command:cd", "string:\"$HOME/a b\"", "command:ls"]),
        ("for f in *; do echo $f; done", ["keyword:for", "keyword:in", "keyword:do", "command:echo", "type:$f", "keyword:done"]),
    ])
    func shell(code: String, expected: [String]) {
        #expect(highlights(code, "bash") == expected)
    }

    @Test("never changes the code itself", arguments: ["swift", "python", "sql", "bash", "diff", nil])
    func lossless(language: String?) {
        let code = "\"open 'mixed\\\n\t/* ü 中文 👩‍💻 */ `a` $(b) 1_000.0e5 && || ;; #x -- //\n\n  }\\"
        let lines = CodeHighlighter.lines(of: code, language: language)
        #expect(lines.map { $0.tokens.map(\.text).joined() }.joined(separator: "\n") == code)
    }
}
