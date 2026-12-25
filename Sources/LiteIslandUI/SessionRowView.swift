import LiteIslandCore
import SwiftUI

/// A clickable session row that brightens while the pointer is over it.
struct SessionRowView: View {
    let card: SessionCard
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            SessionRowContent(card: card, isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
        }
    }
}

/// The row's appearance for a given hover state.
struct SessionRowContent: View {
    let card: SessionCard
    let isHovered: Bool

    /// Active sessions always stand out; resting ones recede until hovered.
    private var isProminent: Bool { isHovered || card.phase.isActive }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            if let prompt = card.exchange.prompt {
                Text(prompt)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            if let reply = card.exchange.replySummary {
                ReplyMarkdownView(markdown: reply)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(isProminent ? Color.primary : Color.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IslandMetrics.rowPadding)
        .background(shape.fill(.quaternary).opacity(isHovered ? 1 : 0))
        .overlay(alignment: .leading) { attentionAccent }
        .contentShape(shape)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: IslandMetrics.rowCornerRadius, style: .continuous)
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: card.agent.symbolName)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 14)
                .accessibilityLabel(card.agent.displayName)
            Text(card.title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(card.modelLabel ?? card.agent.displayName)
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                // A long title gives way first; it stays recognizable when shortened.
                .layoutPriority(1)
            Spacer(minLength: 8)
            PhaseChip(phase: card.phase)
        }
    }

    /// The only color in the island, reserved for sessions that need the user.
    @ViewBuilder private var attentionAccent: some View {
        if let color = card.phase.accentColor {
            Capsule()
                .fill(color)
                .frame(width: 3)
                .padding(.vertical, IslandMetrics.rowCornerRadius)
        }
    }
}

/// Solid while the session is active, borderless and muted once it rests.
struct PhaseChip: View {
    let phase: SessionPhase

    var body: some View {
        Text(phase.label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(phase.isActive ? Color.black : Color.secondary)
            .padding(.horizontal, phase.isActive ? 7 : 0)
            .padding(.vertical, 2)
            .background { if phase.isActive { Capsule().fill(Color.primary) } }
            .fixedSize()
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
        case .waiting: .orange
        case .error: .red
        }
    }
}
