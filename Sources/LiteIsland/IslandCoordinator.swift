import Foundation
import LiteIslandChrome
import LiteIslandCore
import LiteIslandFocus
import LiteIslandTransport
import LiteIslandUI
import Observation
import os

/// Wires the pipeline together: transport → providers → hub → view model → notch.
@MainActor
final class IslandCoordinator {
    private static let logger = Logger(subsystem: "com.rooobinye.liteisland", category: "app")

    private let hub = SessionHub()
    private let viewModel = IslandViewModel()
    private let focusRouter = FocusRouter()
    private var notch: NotchPanelController<CollapsedNotchView, ExpandedSessionListView>?
    private var transport: HookTransport?

    /// - Parameter fixture: Events to replay instead of listening for live ones.
    func start(replaying fixture: URL?) {
        showIsland()
        // Real providers arrive with M5. Until then live events have no consumer.
        let providers: [any SessionProvider] = fixture == nil ? [] : AgentKind.allCases.map(FixtureProvider.init)
        Task {
            await connect(providers)
            let router = EventRouter(providers: providers)
            if let fixture {
                await replay(fixture, into: router)
            } else {
                await listen(with: router)
            }
        }
    }

    private func showIsland() {
        let notch = NotchPanelController { [viewModel] in
            CollapsedNotchView(viewModel: viewModel)
        } expandedContent: { [viewModel, weak self] in
            ExpandedSessionListView(viewModel: viewModel) { card in self?.open(card) }
        }
        self.notch = notch

        Task { [viewModel, hub] in await viewModel.follow(hub) }
        Task { [viewModel] in
            for await hasSessions in Observations({ !viewModel.cards.isEmpty }) {
                notch.isPresented = hasSessions
            }
        }
    }

    private func open(_ card: SessionCard) {
        // Collapsing returns key focus to the previous app, so it has to come before the jump.
        notch?.collapse()
        guard let target = card.focusTarget else { return }
        Task { [focusRouter] in
            if await !focusRouter.focus(target) {
                Self.logger.error("Cannot find the app of a \(card.agent.rawValue, privacy: .public) session")
            }
        }
    }

    private func connect(_ providers: [any SessionProvider]) async {
        for provider in providers {
            let snapshots = await provider.snapshots()
            Task { [hub] in
                for await cards in snapshots {
                    await hub.update(agent: provider.agent, cards: cards)
                }
            }
        }
    }

    private func listen(with router: EventRouter) async {
        let transport = HookTransport(router: router)
        self.transport = transport
        do {
            try await transport.start()
        } catch {
            Self.logger.error("Cannot receive hook events: \(String(describing: error), privacy: .public)")
        }
    }

    private func replay(_ fixture: URL, into router: EventRouter) async {
        do {
            let report = try await FixtureReplayer.replay(contentsOf: fixture, into: router)
            Self.logger.info("Replayed \(report.dispatchedCount) event(s), \(report.malformedLines.count) malformed")
        } catch {
            Self.logger.error("Cannot replay the fixture: \(String(describing: error), privacy: .public)")
        }
    }
}
