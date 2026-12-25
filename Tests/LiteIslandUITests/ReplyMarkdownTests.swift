import Foundation
import SwiftUI
import Testing
@testable import LiteIslandUI

@Suite("ReplyMarkdown")
struct ReplyMarkdownTests {
    private func plainText(_ block: ReplyMarkdown.Block?) -> String? {
        switch block {
        case let .text(text, _), let .listItem(text, _, _): String(text.characters)
        default: nil
        }
    }

    @Test("turns links and images into plain text")
    func removesLinks() throws {
        let reply = ReplyMarkdown("See [the docs](https://example.com), <https://a.dev> and ![logo](x.png).")
        guard case let .text(text, _) = try #require(reply.blocks.first) else {
            Issue.record("Expected a paragraph")
            return
        }
        #expect(String(text.characters) == "See the docs, https://a.dev and logo.")
        #expect(text.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
    }

    @Test("recognizes headings, lists, code, and tables")
    func blocks() {
        let reply = ReplyMarkdown("""
        # Title

        1. one
           - nested
        2. two

        ```sh
        a
        b
        ```
        """)
        #expect(reply.blocks == [
            .text("Title", isHeading: true),
            .listItem("one", marker: "1.", depth: 0),
            .listItem("nested", marker: "•", depth: 1),
            .listItem("two", marker: "2.", depth: 0),
            .code("a\nb", language: "sh"),
        ])
        #expect(!reply.isTruncated)

        let table = ReplyMarkdown("| A | B |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |")
        #expect(table.blocks == [.table([["A", "B"], ["1", "2"], ["3", "4"]])])
    }

    @Test("keeps empty table cells in their column")
    func emptyCells() {
        let table = ReplyMarkdown("| A | B |\n| - | - |\n|  | 2 |")
        #expect(table.blocks == [.table([["A", "B"], ["", "2"]])])
    }

    private static let longReplies: [String] = [
        String(repeating: "word ", count: 50_000),
        Array(repeating: "Paragraph", count: 100).joined(separator: "\n\n"),
        "```\n" + String(repeating: "line\n", count: 100) + "```",
        "| A |\n| - |\n" + String(repeating: "| x |\n", count: 100),
        // Hard line breaks in a paragraph and in a list item.
        String(repeating: "a  \n", count: 50),
        "- " + String(repeating: "a\\\n  ", count: 50),
        String(repeating: "中文回复没有空格，", count: 60),
        Array(repeating: String(repeating: "字", count: 75), count: 8).joined(separator: "\n\n"),
    ]

    @Test("shortens long replies of any shape", arguments: longReplies)
    @MainActor func truncates(markdown: String) {
        let reply = ReplyMarkdown(markdown)
        #expect(reply.isTruncated)
        #expect((1...10).contains(reply.blocks.count))
        // The tallest reply that fits the budget: ten separate lines.
        let tallest = Array(repeating: "Line", count: 10).joined(separator: "\n\n")
        #expect(height(of: markdown) <= height(of: tallest))
    }

    /// Height on a card in the expanded island.
    @MainActor private func height(of markdown: String) -> CGFloat {
        let view = ReplyMarkdownView(markdown: markdown).font(.system(size: IslandMetrics.textSize)).frame(width: 521)
        return NSHostingView(rootView: view).fittingSize.height
    }

    @Test("counts hard line breaks and wide characters as they are displayed")
    func lineBudget() {
        #expect(!ReplyMarkdown(Array(repeating: "a", count: 10).joined(separator: "  \n")).isTruncated)
        #expect(ReplyMarkdown(Array(repeating: "a", count: 11).joined(separator: "  \n")).isTruncated)
        #expect(!ReplyMarkdown(String(repeating: "字", count: 39 * 10)).isTruncated)
        #expect(ReplyMarkdown(String(repeating: "字", count: 39 * 10 + 1)).isTruncated)
    }

    @Test("ends a shortened reply with an ellipsis, never with a heading")
    func ellipsis() {
        let lines = Array(repeating: "Line", count: 9).joined(separator: "\n\n")
        for heading in ["## Next", "**Next**"] {
            let reply = ReplyMarkdown(lines + "\n\n\(heading)\n\nMore")
            #expect(reply.blocks.count == 9)
            #expect(plainText(reply.blocks.last) == "Line…")
        }
    }

    @Test("shortens a last line of a single character")
    func shortLastLine() {
        let reply = ReplyMarkdown(Array(repeating: "Line", count: 9).joined(separator: "\n\n") + "\n\na  \nb")
        #expect(plainText(reply.blocks.last) == "a…")
    }

    @Test("summarizes a reply as running text", arguments: [
        ("# Title\n\nIt **works** in\n`main`.\n\n- one\n- two\n\n```\ncode\n```", "It works in main. one · two"),
        ("已完成。\n\n**验证：** 通过", "已完成。验证： 通过"),
        ("**All good.**\n\n**Checks**\n\nPassed", "All good. Passed"),
        ("# Only a title", "Only a title"),
        ("```\nlet a = 1\n```", "let a = 1"),
        ("| A | B |\n| - | - |\n| 1 | 2 |", "A · B"),
        ("", ""),
    ])
    func summary(markdown: String, expected: String) {
        #expect(String(ReplyMarkdown.summary(of: markdown).characters) == expected)
    }

    @Test("a prompt renders inline Markdown only, and leaves lookalikes alone", arguments: [
        ("Fix `foo_bar` **now**", "Fix foo_bar now"),
        ("See [docs](https://a.b)", "See docs"),
        ("# not a title", "# not a title"),
        ("*.swift and *.md in snake_case_dir, 2 * 3 * 4", "*.swift and *.md in snake_case_dir, 2 * 3 * 4"),
        ("- a **b", "- a **b"),
        ("", ""),
    ])
    func prompt(markdown: String, expected: String) {
        let prompt = AttributedString(prompt: markdown)
        #expect(String(prompt.characters) == expected)
        #expect(prompt.runs.allSatisfy { $0.link == nil })
    }

    @Test("highlights code, and gives Chinese emphasis a weight in place of a slant")
    func inlineStyles() throws {
        let text = AttributedString(prompt: "a `b` *c* *重点*").styled(isProminent: true)
        func run(_ content: String) throws -> AttributedString.Runs.Run {
            try #require(text.runs.first { String(text[$0.range].characters) == content })
        }
        #expect(try run("b").foregroundColor == .highlight.opacity(1))
        #expect(try run("c").inlinePresentationIntent == .emphasized)
        #expect(try run("c").font == nil)
        #expect(try run("重点").font == .system(size: IslandMetrics.textSize, weight: .medium))
    }

    @Test("survives malformed input", arguments: ["", "   \n", "```unterminated\ncode", "**bold", "[a](", "| a |\n| -"])
    func malformed(markdown: String) {
        #expect(!ReplyMarkdown(markdown).isTruncated)
    }

    @Test("shows HTML as text")
    func html() {
        #expect(plainText(ReplyMarkdown("a <b>c</b>").blocks.first)?.contains("c") == true)
    }
}
