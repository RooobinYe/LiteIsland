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
            1, "api-gateway", model: "gpt-5.5-codex", .waiting,
            prompt: "Drop the legacy session table",
            reply: "The migration is ready. **Approve** running it against the staging database?"
        ),
        card(
            0, "LiteIsland", model: "opus-5.6", .thinking,
            prompt: "Why does the panel lose key focus after a click?",
            reply: "Reading `NotchPanel.swift` to see who takes key focus first."
        ),
        card(
            2, "website", model: nil, .done,
            prompt: "Make the hero section responsive",
            reply: "The hero now stacks below 720 px. See [the layout notes](https://example.com) for details."
        ),
        card(
            3, "dotfiles", model: "sonnet-5.6", .done,
            prompt: "Clean up ~/.zshrc and ~/.config/zsh/*.zsh",
            reply: "Startup went from 450~480 ms to **90 ms**."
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

    /// Every setup step, with each state that a permission and an agent can be in.
    @MainActor static var setups: [String: SetupModel] {
        let names: [SetupPermission: String] = [
            .automation: "Automation", .systemControl: "System & App Protection Override",
        ]
        let path = "~/.example/extensions/liteisland"
        let states: [AgentConnection] = [.connected(path: path), .ready(path: path), .notDetected, .unavailable]
        func model(_ step: SetupStep, _ permissions: [SetupPermission: PermissionState] = [:]) -> SetupModel {
            SetupModel(
                step: step, names: names, permissions: permissions,
                agents: Dictionary(uniqueKeysWithValues: zip(AgentKind.allCases, states))
            )
        }
        return [
            "1-welcome": model(.welcome),
            "2-permissions": model(.permissions),
            "2-permissions-in-progress": model(.permissions, [.automation: .granted, .systemControl: .inProgress]),
            "2-permissions-blocked": model(.permissions, [
                .automation: .blocked("Open Ghostty first, so that macOS can ask."),
            ]),
            "2-permissions-granted": model(.permissions, [.automation: .granted, .systemControl: .granted]),
            "3-agents": model(.agents),
            "3-agents-unavailable": SetupModel(step: .agents, names: names),
            "3-agents-changed": SetupModel(step: .agents, names: names, agents: Dictionary(
                uniqueKeysWithValues: zip(AgentKind.allCases, [
                    .connected(path: path, notice: "Run /reload-plugins in open sessions"),
                    .failed(path: path, isConnected: false),
                ])
            )),
        ]
    }

    static let guide = PermissionGuide(title: "System & App Protection Override", steps: [
        .init("Click **+** below the app list"),
        .init("Drag **LiteIsland** into the file list", offersApp: true),
        .init("Read and click **OK** for each warning, then click **Allow System & App Protection Override**"),
    ], current: 1)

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
            CollapsedNotchView(viewModel: viewModel)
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
#Preview("Setup") { SetupView(model: SetupModel(names: [:]), actions: .none) }

extension SetupActions {
    @MainActor static let none = SetupActions(allow: { _ in }, setConnected: { _, _ in }, sendTestCard: {}, finish: {})
}
