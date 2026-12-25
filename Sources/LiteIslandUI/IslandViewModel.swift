import LiteIslandCore
import Observation

/// View state of the island: the hub's latest merged snapshot, plus the setup's test card.
@MainActor @Observable
public final class IslandViewModel {
    private var sessions: [SessionCard]
    /// Shown above the real sessions, which it never touches.
    public var testCard: SessionCard?

    public init(cards: [SessionCard] = []) {
        sessions = cards
    }

    public var cards: [SessionCard] { (testCard.map { [$0] } ?? []) + sessions }

    public var activeCount: Int { cards.count(where: \.phase.isActive) }

    /// Shows the latest snapshot until the calling task is cancelled.
    public func follow(_ snapshots: AsyncStream<[SessionCard]>) async {
        for await cards in snapshots {
            sessions = cards
        }
    }
}
