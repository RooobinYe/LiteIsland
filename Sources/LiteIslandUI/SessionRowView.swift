import LiteIslandCore
import SwiftUI

/// A clickable session row that brightens while the pointer is over it.
struct SessionRowView: View {
    let card: SessionCard
    var showsFullReply = false
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            SessionRowContent(card: card, showsFullReply: showsFullReply, isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}

/// The row's appearance for a given hover state.
struct SessionRowContent: View {
    let card: SessionCard
    var showsFullReply = false
    let isHovered: Bool

    /// Whether the phase itself matters right now.
    private var isNews: Bool { showsFullReply || card.phase.isActive }
    /// Active sessions always stand out; resting ones recede until hovered.
    private var isProminent: Bool { isHovered || isNews }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            AgentIcon(agent: card.agent, size: 15)
            VStack(alignment: .leading, spacing: 3) {
                header
                if let prompt = card.exchange.prompt {
                    promptLine(prompt)
                }
                if let reply = card.exchange.replySummary {
                    if showsFullReply {
                        ReplyMarkdownView(markdown: reply)
                            .padding(.top, 3)
                    } else {
                        Text(ReplyMarkdown.summary(of: reply).styled(isProminent: isProminent))
                            .lineLimit(2)
                    }
                }
            }
        }
        .font(.system(size: IslandMetrics.textSize))
        .foregroundStyle(isProminent ? Color.white : Color.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IslandMetrics.rowPadding)
        .background(shape.fill(.quaternary).opacity(isHovered ? 1 : 0))
        .contentShape(shape)
    }

    /// Behind the sign of a command line, which sets it apart from the reply even on a muted card.
    private func promptLine(_ prompt: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: ">")
                .fontDesign(.monospaced)
                .fontWeight(.semibold)
                .foregroundStyle(Color.highlight.opacity(isProminent ? 1 : 0.7))
                .accessibilityHidden(true)
            Text(AttributedString(prompt: prompt).styled(isProminent: isProminent))
                .foregroundStyle(isProminent ? Color.white.opacity(0.6) : Color.secondary)
                .lineLimit(1)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: IslandMetrics.rowCornerRadius, style: .continuous)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(card.title)
                .fontWeight(.semibold)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(card.modelLabel ?? card.agent.displayName)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                // A long title gives way first; it stays recognizable when shortened.
                .layoutPriority(1)
            Spacer(minLength: 8)
            // Yellow and red are reserved for sessions that need the user.
            Text(card.phase.label)
                .fontWeight(isNews ? .semibold : nil)
                .foregroundStyle(card.phase.accentColor ?? (isNews ? .white : .secondary))
                .fixedSize()
        }
    }
}

private extension SessionPhase {
    var label: String {
        switch self {
        case .thinking: "Thinking"
        case .waiting: "Waiting"
        case .done: "Done"
        case .error: "Error"
        }
    }

    var accentColor: Color? {
        switch self {
        case .thinking, .done: nil
        case .waiting: .yellow
        case .error: .red
        }
    }
}
