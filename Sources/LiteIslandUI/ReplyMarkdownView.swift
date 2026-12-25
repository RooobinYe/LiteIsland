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
            if reply.isTruncated {
                Text("…")
                    .foregroundStyle(Color.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func view(for block: ReplyMarkdown.Block) -> some View {
        switch block {
        case let .text(text, isHeading):
            Text(text)
                .fontWeight(isHeading ? .semibold : nil)
        case let .listItem(text, marker, depth):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(marker ?? "")
                    .monospacedDigit()
                    .frame(minWidth: 12, alignment: .trailing)
                Text(text)
            }
            .padding(.leading, CGFloat(depth) * 14)
        case let .code(code):
            Text(code)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(code.count { $0 == "\n" } + 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.quinary, in: .rect(cornerRadius: 6, style: .continuous))
        case let .table(rows):
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 3) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                    GridRow {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                            Text(cell)
                                .fontWeight(index == 0 ? .semibold : nil)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}
