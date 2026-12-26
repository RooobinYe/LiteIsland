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
            if let sessionTitle = card.sessionTitle {
                // The session title gives way first. It is shortened for as long as enough of it
                // remains to recognize it, and otherwise left out.
                ViewThatFits(in: .horizontal) {
                    names(sessionTitle: Text(sessionTitle))
                    names(sessionTitle: Text(sessionTitle)
                        .frame(idealWidth: Self.minimumTitleWidth, maxWidth: .infinity, alignment: .leading))
                    names(sessionTitle: EmptyView())
                }
            } else {
                names(sessionTitle: EmptyView())
            }
            Spacer(minLength: 8)
            phase
        }
        .lineLimit(1)
    }

    private static let minimumTitleWidth: CGFloat = 60

    /// The project, the session, and the model.
    private func names(sessionTitle: some View) -> some View {
        HStack(spacing: 10) {
            Text(card.title)
                .fontWeight(.semibold)
                .truncationMode(.middle)
                .layoutPriority(1)
            sessionTitle
                .foregroundStyle(Color.secondary)
            Text(card.modelLabel ?? card.agent.displayName)
                .foregroundStyle(Color.secondary)
                // A long project name gives way before it; it stays recognizable when shortened.
                .layoutPriority(2)
        }
    }

    /// The phase, and for how long it has lasted.
    private var phase: some View {
        // Rows only exist while the island is open, and so does this timer.
        TimelineView(.periodic(from: card.updatedAt, by: 60)) { context in
            HStack(spacing: 4) {
                // Yellow and red are reserved for sessions that need the user.
                Text(card.phase.label)
                    .fontWeight(isNews ? .semibold : nil)
                    .foregroundStyle(card.phase.accentColor ?? (isNews ? .white : .secondary))
                if let age = card.age(at: context.date) {
                    Text("· \(age)")
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .fixedSize()
    }
}

extension SessionCard {
    /// The time since the latest change of phase or prompt, in its largest unit. Nil within the first minute.
    func age(at date: Date) -> String? {
        // A timer may fire slightly early.
        let minutes = Int((date.timeIntervalSince(updatedAt) + 1) / 60)
        return switch minutes {
        case ..<1: nil
        case ..<60: "\(minutes)m"
        case ..<(24 * 60): "\(minutes / 60)h"
        default: "\(minutes / (24 * 60))d"
        }
    }
}

private extension SessionPhase {
    var label: String {
        switch self {
        case .thinking: "Thinking"
        case .waiting: "Waiting"
        case .done: "Done"
        case .stopped: "Stopped"
        case .error: "Error"
        }
    }

    var accentColor: Color? {
        switch self {
        case .thinking, .done, .stopped: nil
        case .waiting: .yellow
        case .error: .red
        }
    }
}
