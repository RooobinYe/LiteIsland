import Foundation
import LiteIslandCore
import SwiftUI

/// Static sessions for previews and visual snapshots. Agents are assigned by position, since
/// this module must not know any of them.
enum PreviewFixtures {
    static let idle: [SessionCard] = []

    static let thinking = [
        card(0, "LiteIsland", model: "opus-5.6", .thinking, prompt: "Finish the notch panel and open a PR"),
    ]

    static let mixed = [
        card(
            0, "LiteIsland", model: "opus-5.6", .thinking,
            prompt: "Why does the panel lose key focus after a click?",
            reply: "Reading `NotchPanel.swift` to see who takes key focus first."
        ),
        card(
            1, "api-gateway", model: "gpt-5.5-codex", .waiting,
            prompt: "Drop the legacy session table",
            reply: "The migration is ready. **Approve** running it against the staging database?"
        ),
        card(
            2, "website", model: nil, .done,
            prompt: "Make the hero section responsive",
            reply: "The hero now stacks below 720 px. See [the layout notes](https://example.com) for details."
        ),
        card(
            3, "dotfiles", model: "sonnet-5.6", .done,
            prompt: "Clean up my zsh startup",
            reply: "Startup went from 480 ms to 90 ms."
        ),
    ]

    static let longMarkdown = [
        card(
            0, "a-project-with-a-remarkably-long-directory-name-that-has-to-be-shortened-somewhere",
            model: "opus-5.6", .done,
            prompt: "Compare the three caching strategies we discussed, then recommend one and show me how the call site changes",
            reply: """
            ## Recommendation

            Use **write-through** caching: it is the only one that keeps `SessionStore` consistent.

            | Strategy | Reads | Consistent |
            | --- | --- | --- |
            | Write-through | Fast | Yes |
            | Write-back | Fast | No |

            1. Move the lookup into the store
            2. Delete the old cache
            """
        ),
        card(
            1, "kernel", model: "gpt-5.5-codex", .done,
            prompt: "Show the fix",
            reply: """
            The lock was released too early:

            ```swift
            lock.withLock {
                state.append(event)
                notify(state)
            }
            ```

            - Tests pass
            - No other caller is affected
            - The remaining warnings are unrelated to this change
            """
        ),
    ]

    static let error = [
        card(
            2, "data-pipeline", model: nil, .error,
            prompt: "Backfill last week's events",
            reply: "The connection was reset while uploading batch 14 of 20."
        ),
    ]

    private static func card(
        _ index: Int,
        _ title: String,
        model: String?,
        _ phase: SessionPhase,
        prompt: String,
        reply: String? = nil
    ) -> SessionCard {
        SessionCard(
            id: "preview-\(title)",
            agent: AgentKind.allCases[index],
            title: title,
            modelLabel: model,
            phase: phase,
            exchange: SessionExchange(prompt: prompt, replySummary: reply),
            updatedAt: Date(timeIntervalSince1970: 1_766_650_000 - Double(index))
        )
    }
}

/// Both island states on black, without the notch shell around them.
private struct IslandPreview: View {
    @State private var viewModel: IslandViewModel

    init(_ cards: [SessionCard]) {
        viewModel = IslandViewModel(cards: cards)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                CollapsedNotchView(viewModel: viewModel, part: .activity)
                CollapsedNotchView(viewModel: viewModel, part: .count)
            }
            .frame(height: 32)
            ExpandedSessionListView(viewModel: viewModel, onSelect: { _ in })
        }
        .frame(width: 580)
        .background(.black)
        .environment(\.colorScheme, .dark)
    }
}

#Preview("Idle") { IslandPreview(PreviewFixtures.idle) }
#Preview("Thinking") { IslandPreview(PreviewFixtures.thinking) }
#Preview("Multiple agents") { IslandPreview(PreviewFixtures.mixed) }
#Preview("Long Markdown") { IslandPreview(PreviewFixtures.longMarkdown) }
#Preview("Error") { IslandPreview(PreviewFixtures.error) }
