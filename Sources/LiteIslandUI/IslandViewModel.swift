import LiteIslandCore
import Observation

/// View state of the island: the hub's latest merged snapshot, plus the setup's test card.
@MainActor @Observable
public final class IslandViewModel {
    private var sessions: [SessionCard]
    /// Shown above the real sessions, which it never touches.
    public var testCard: SessionCard?
    /// The finished session that the island opens for. Its reply can still be completed, but once
    /// the session goes on or ends, this stays as it was, so that it can fade out.
    public var notice: SessionCard?

    public init(cards: [SessionCard] = []) {
        sessions = cards
    }

    public var cards: [SessionCard] { (testCard.map { [$0] } ?? []) + sessions }

    public var activeCount: Int { cards.count(where: \.phase.isActive) }

    /// The active sessions that go on only once the user has answered.
    public var waitingCount: Int { cards.count { $0.phase == .waiting } }

    /// False as soon as the session of the notice goes on or ends.
    public var isNoticeCurrent: Bool {
        latestNotice != nil
    }

    private var latestNotice: SessionCard? {
        guard let notice else { return nil }
        return sessions.first { $0.id == notice.id && $0.finishedAt == notice.finishedAt }
    }

    /// Shows the latest snapshot until the calling task is cancelled.
    ///
    /// - Parameter onFinish: Called for a session that has just finished its turn.
    public func follow(
        _ snapshots: AsyncStream<[SessionCard]>, onFinish: (SessionCard) -> Void = { _ in }
    ) async {
        for await cards in snapshots {
            let known = Dictionary(sessions.map { ($0.id, $0.finishedAt) }, uniquingKeysWith: { $1 })
            sessions = cards
            if let latestNotice { notice = latestNotice }
            let finished = cards.filter { $0.finishedAt != nil && $0.finishedAt != known[$0.id] ?? nil }
            if let latest = finished.max(by: { $0.updatedAt < $1.updatedAt }) { onFinish(latest) }
        }
    }
}
