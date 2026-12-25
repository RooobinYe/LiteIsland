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

        ```
        a
        b
        ```
        """)
        #expect(reply.blocks == [
            .text("Title", isHeading: true),
            .listItem("one", marker: "1.", depth: 0),
            .listItem("nested", marker: "•", depth: 1),
            .listItem("two", marker: "2.", depth: 0),
            .code("a\nb"),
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
        Array(repeating: String(repeating: "字", count: 80), count: 8).joined(separator: "\n\n"),
    ]

    @Test("shortens long replies of any shape", arguments: longReplies)
    @MainActor func truncates(markdown: String) {
        let reply = ReplyMarkdown(markdown)
        #expect(reply.isTruncated)
        #expect((1...8).contains(reply.blocks.count))
        // The tallest reply that fits the budget: eight separate lines and the ellipsis.
        let tallest = Array(repeating: "Line", count: 9).joined(separator: "\n\n")
        #expect(height(of: markdown) <= height(of: tallest))
    }

    /// Height on a card in the expanded island.
    @MainActor private func height(of markdown: String) -> CGFloat {
        let view = ReplyMarkdownView(markdown: markdown).font(.system(size: 12)).frame(width: 544)
        return NSHostingView(rootView: view).fittingSize.height
    }

    @Test("counts hard line breaks and wide characters as they are displayed")
    func lineBudget() {
        #expect(!ReplyMarkdown(Array(repeating: "a", count: 8).joined(separator: "  \n")).isTruncated)
        #expect(ReplyMarkdown(Array(repeating: "a", count: 9).joined(separator: "  \n")).isTruncated)
        #expect(!ReplyMarkdown(String(repeating: "字", count: 42 * 8)).isTruncated)
        #expect(ReplyMarkdown(String(repeating: "字", count: 42 * 8 + 1)).isTruncated)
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
