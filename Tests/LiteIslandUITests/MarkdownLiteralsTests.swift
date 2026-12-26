import Foundation
import Testing
@testable import LiteIslandUI

@Suite("Markdown literals")
struct MarkdownLiteralsTests {
    /// The text of a prompt and of a reply, which are parsed with different options.
    private func rendered(_ markdown: String) -> [AttributedString] {
        [AttributedString(prompt: markdown), ReplyMarkdown.summary(of: markdown)]
    }

    @Test("keeps marks that are not markup", arguments: [
        // Ranges, estimates, and the home folder
        "大概需要 5~10 分钟，改 3~4 个文件", "周一~周五，上午~下午", "~5 min instead of ~10 min~", "~/code 和 ~/work",
        "好的~ 没问题~", "3~~5 天，7~~8 天", "a~~~b~~~c",
        // Arithmetic and code
        "2*3*4 = 24", "2**10 and 3**2", "(a+b)*c*(d+e)", "x*(y+z)*w", "f(*args, **kwargs) and g(*a)",
        "f(**kw) and 2*", "int *a, *b", "char*, int*", "/*comment*/", "count(*) and count(*)", "SELECT *, COUNT(*)",
        // Glob patterns
        "src/*.swift, test/*.ts", "*.swift in src/*", "src/**/*.swift, test/**/*.ts", "**/*.ts, **/*.js",
        "exclude **/node_modules/** and **/build/**, not src/**", "**/src/**/tests/*.swift", "**/*.ts and src/**",
        "[\"**/a/**\",\"**/b/**\"]", "排除**/dist/**目录和 **/build/** 目录",
        "com.apple.*, com.google.*", "[\"*.ts\", \"*.js\"]", "用“*”匹配，“*”代表任意字符",
        // Names
        "fix __init__.py and __main__.py", "if __name__ == \"__main__\":", "override __init_subclass__ too",
        "foo_bar_baz",
        // Unfinished, or across paragraphs
        "**bold", "2 * 3 * 4", "*args here, **kwargs there",
    ])
    func literal(text: String) {
        for result in rendered(text) {
            #expect(String(result.characters) == text)
            #expect(result.runs.allSatisfy { $0.inlinePresentationIntent == nil })
        }
    }

    @Test("still renders markup", arguments: [
        ("这是**重点**内容", "这是重点内容", ["重点"]),
        ("支持JSON**格式**的输出", "支持JSON格式的输出", ["格式"]),
        ("~~struck~~ text", "struck text", ["struck"]),
        ("**Note**: an *important* step.", "Note: an important step.", ["Note", "important"]),
        ("**A**/**B**/**C**", "A/B/C", ["A", "B", "C"]),
        ("this—**bold**—that, call(**now**) and (**`code`**)", "this—bold—that, call(now) and (code)", ["bold", "now", "code"]),
        ("**Name**(optional), **命令**`ls`，`x`**必须**改", "Name(optional), 命令ls，x必须改", ["Name", "命令", "ls", "x", "必须"]),
        ("**S**cope and **T**ime", "Scope and Time", ["S", "T"]),
        ("**.env** and **src/**", ".env and src/", [".env", "src/"]),
        ("run **/compact** or **/clear**", "run /compact or /clear", ["/compact", "/clear"]),
        ("**skip **/build/** here**", "skip **/build/** here", ["skip **/build/** here"]),
        ("**bold *both***, ***both* bold**", "bold both, both bold", ["bold ", "both", "both", " bold"]),
        ("__bold words__ and _emphasis_", "bold words and emphasis", ["bold words", "emphasis"]),
        // Next to literal marks
        ("**约 5~10 分钟**，或 2*3*4 **分钟**", "约 5~10 分钟，或 2*3*4 分钟", ["约 5~10 分钟", "分钟"]),
        ("*see f(**kw) now*", "see f(**kw) now", ["see f(**kw) now"]),
        ("a \\*b\\* \\~c", "a *b* ~c", []),
        ("`2*3*4 ~a~ __b__ \\*` *x*", "2*3*4 ~a~ __b__ \\* x", ["2*3*4 ~a~ __b__ \\*", "x"]),
        ("`**` opens **bold**", "** opens bold", ["**", "bold"]),
        ("a ` b 2*3*4 **c**", "a ` b 2*3*4 c", ["c"]),
    ] as [(String, String, [String])])
    func markup(markdown: String, text: String, styled: [String]) {
        for result in rendered(markdown) {
            #expect(String(result.characters) == text)
            #expect(result.runs.filter { $0.inlinePresentationIntent != nil }.map { String(result[$0.range].characters) } == styled)
        }
    }

    @Test("leaves the text of links alone", arguments: [
        "https://a.dev/~user/2*3*4", "<https://a.dev/~user/*x>", "[2*3*4 ~a~](https://a.dev/~u/*x)",
    ])
    func links(markdown: String) {
        for result in rendered("see \(markdown) now") {
            let expected = markdown.hasPrefix("[") ? "2*3*4 ~a~" : markdown.trimmingCharacters(in: ["<", ">"])
            #expect(String(result.characters) == "see \(expected) now")
            #expect(result.runs.allSatisfy { $0.link == nil })
        }
    }

    private static let code = "a = 2*3*4 **b\n\n~x~ `y` __init__.py\n/* *.c */ \\*"

    @Test("never changes code blocks, nor the text around them", arguments: [
        ("```py\n\(code)\n```", "py"), ("~~~py\n\(code)\n~~~", "py"), ("````\n\(code)\n````", nil),
        ("    " + code.replacingOccurrences(of: "\n", with: "\n    "), nil),
    ])
    func codeBlocks(block: String, language: String?) {
        let reply = ReplyMarkdown("5~10 **bold**:\n\n\(block)\n\n5~10 **bold** 3~4")
        #expect(reply.blocks.count == 3)
        #expect(reply.blocks[1] == .code(Self.code, language: language))
        for case let .text(text, _) in [reply.blocks[0], reply.blocks[2]] {
            #expect(String(text.characters).hasPrefix("5~10 bold"))
            #expect(text.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
            #expect(text.runs.allSatisfy { $0.inlinePresentationIntent?.contains(.strikethrough) != true })
        }
    }

    @Test("leaves the structure of a reply alone")
    func blocks() {
        let reply = ReplyMarkdown("""
        * 2*3*4
        * x: *.c
          * y

        * * *

        ***

        |a|2*3*4|
        |-|-|
        |~5|7~8|
        """)
        #expect(reply.blocks == [
            .listItem("2*3*4", marker: "•", depth: 0),
            .listItem("x: *.c", marker: "•", depth: 0),
            .listItem("y", marker: "•", depth: 1),
            .table([["a", "2*3*4"], ["~5", "7~8"]]),
        ])
        guard case let .table(rows) = ReplyMarkdown("|a|**b**|\n|-|-|\n|*c*|~~d~~|").blocks.first else {
            Issue.record("Expected a table")
            return
        }
        #expect(rows.map { $0.map { String($0.characters) } } == [["a", "b"], ["c", "d"]])
    }

    @Test("stays fast on nothing but marks", .timeLimit(.minutes(1)), arguments: ["a*", "*.", "`a``b", " **a", "***a *b", "__a", "a_", "\\", "~"])
    func pathological(pattern: String) {
        let text = String(repeating: pattern, count: 4_000 / pattern.count)
        // The fastest of several attempts, because a busy machine may interrupt any single one.
        let durations = (1...5).map { _ in ContinuousClock().measure { _ = MarkdownLiterals.hide(in: text) } }
        #expect(durations.min()! < .milliseconds(100))
    }
}
