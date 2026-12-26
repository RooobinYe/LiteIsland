import AppKit
import LiteIslandChrome
import LiteIslandCore
import LiteIslandFocus
import LiteIslandProviders
import LiteIslandTransport
import LiteIslandUI
import Observation
import os

/// Wires the pipeline together: transport → providers → hub → view model → notch.
@MainActor @Observable
final class IslandCoordinator {
    private static let logger = Logger(subsystem: "com.rooobinye.liteisland", category: "app")

    /// Enough to notice it and read the first lines. Pointing at the island keeps it open.
    private static let noticeDuration = Duration.seconds(8)

    private let hub = SessionHub()
    let viewModel = IslandViewModel()
    private let focusRouter = FocusRouter()
    private var notch: NotchPanelController<
        CollapsedNotchView, ExpandedSessionListView, FinishedSessionView, SnowBackdrop
    >?
    private(set) var transport: HookTransport?
    private(set) var isCapturing = false
    /// Signs that an agent has changed its hooks since LiteIsland was built.
    private(set) var drift: [SchemaDriftEvent] = []
    private let connections = AgentConnections()
    @ObservationIgnored private lazy var setup = SetupController(
        connections: connections,
        sendTestCard: { [viewModel] in viewModel.testCard = .test },
        onClose: { [viewModel] in viewModel.testCard = nil }
    )

    /// - Parameter fixture: Events to replay instead of listening for live ones.
    func start(replaying fixture: URL?) {
        showIsland()
        let providers = fixture == nil ? Self.liveProviders() : AgentKind.allCases.map(FixtureProvider.init)
        if fixture == nil { connections.refresh() }
        Task {
            await connect(providers)
            let router = EventRouter(providers: providers)
            if let fixture {
                await replay(fixture, into: router)
            } else {
                await listen(with: router)
            }
        }
        if fixture == nil, !SetupController.isCompleted { showSetup() }
    }

    static func liveProviders() -> [any SessionProvider] {
        [ClaudeProvider(), CodexProvider(), AntigravityProvider(), PiProvider()]
    }

    func showSetup() { setup.show() }

    /// Only live events can be captured, not a replay.
    var canCapture: Bool { transport != nil && !isCapturing }

    /// Records 30 seconds of live events, with freeform text removed, and reveals the file.
    func captureEvents() async {
        guard canCapture, let transport else { return }
        isCapturing = true
        defer { isCapturing = false }
        do {
            let capture = try await transport.recorder.capture()
            let folder = URL.applicationSupportDirectory.appending(path: "LiteIsland/captures")
            NSWorkspace.shared.activateFileViewerSelecting([try capture.write(toDirectory: folder)])
        } catch {
            Self.logger.error("Cannot capture events: \(String(describing: error), privacy: .public)")
        }
    }

    private func showIsland() {
        let notch = NotchPanelController { [viewModel] in
            CollapsedNotchView(viewModel: viewModel)
        } expandedContent: { [viewModel, weak self] in
            ExpandedSessionListView(viewModel: viewModel) { card in self?.open(card) }
        } noticeContent: { [viewModel, weak self] in
            FinishedSessionView(viewModel: viewModel) { card in self?.open(card) }
        } backdrop: { barHeight in
            SnowBackdrop(barHeight: barHeight)
        }
        self.notch = notch

        Task { [viewModel] in
            await followSessions { card in
                // The first session of all may be the one that has just finished.
                notch.isPresented = true
                notch.showNotice(for: Self.noticeDuration) { viewModel.notice = card }
            }
        }
        Task { [viewModel] in
            for await isCurrent in Observations({ viewModel.isNoticeCurrent }) where !isCurrent {
                notch.dismissNotice()
            }
        }
        Task { [viewModel] in
            for await hasSessions in Observations({ !viewModel.cards.isEmpty }) {
                notch.isPresented = hasSessions
            }
        }
    }

    private func open(_ card: SessionCard) {
        // Collapsing returns key focus to the previous app, so it has to come before the jump.
        notch?.collapse()
        if card.id == SessionCard.test.id {
            viewModel.testCard = nil
            return showSetup()
        }
        guard let target = card.focusTarget else { return }
        Task { [focusRouter] in
            if await !focusRouter.focus(target) {
                Self.logger.error("Cannot find the app of a \(card.agent.rawValue, privacy: .public) session")
            }
        }
    }

    func followSessions(onFinish: (SessionCard) -> Void) async {
        await viewModel.follow(hub.stream().droppingRested(), onFinish: onFinish)
    }

    func connect(_ providers: [any SessionProvider]) async {
        for provider in providers {
            let snapshots = await provider.snapshots()
            let driftEvents = await provider.driftEvents()
            Task { [hub] in
                for await cards in snapshots {
                    await hub.update(agent: provider.agent, cards: cards)
                }
            }
            Task { [weak self] in
                for await event in driftEvents { self?.drift.append(event) }
            }
        }
    }

    func listen(with router: EventRouter, at socketPath: String = HookWire.defaultSocketPath) async {
        let transport = HookTransport(router: router, socketPath: socketPath)
        do {
            try await transport.start()
            // Without a running transport there is nothing to capture.
            self.transport = transport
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

private extension SessionCard {
    static let test = SessionCard(
        id: "setup-test",
        agent: AgentKind.allCases[0],
        title: "LiteIsland",
        modelLabel: "Test Card",
        phase: .waiting,
        exchange: SessionExchange(prompt: "Does the island work?", replySummary: "Yes. **Click this card** to return to setup.")
    )
}
