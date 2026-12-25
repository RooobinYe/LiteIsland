import SwiftUI

/// Renders a reply compactly in the surrounding foreground style.
struct ReplyMarkdownView: View {
    let markdown: String

    var body: some View {
        let reply = ReplyMarkdown(markdown)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(reply.blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
    }

    @ViewBuilder
    private func view(for block: ReplyMarkdown.Block) -> some View {
        switch block {
        case let .text(text, isHeading):
            Text(text.styled(isProminent: true))
                .fontWeight(isHeading ? .semibold : nil)
        case let .listItem(text, marker, depth):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(marker ?? "")
                    .monospacedDigit()
                    .frame(minWidth: 12, alignment: .trailing)
                Text(text.styled(isProminent: true))
            }
            .padding(.leading, CGFloat(depth) * 14)
        case let .code(code, language):
            CodeView(lines: CodeHighlighter.lines(of: code, language: language))
        case let .table(rows):
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 3) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                    GridRow {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                            Text(cell.styled(isProminent: true))
                                .fontWeight(index == 0 ? .semibold : nil)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}

/// Code without a box around it: the font and the colors set it apart.
private struct CodeView: View {
    let lines: [CodeHighlighter.Line]

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                // An empty text would have no height.
                Text(line.text.characters.isEmpty ? " " : line.text)
                    .lineLimit(1)
            }
        }
        .fontDesign(.monospaced)
        .padding(.vertical, 1)
    }
}
