import Foundation

/// Lightweight, agent-agnostic aggregator that merges immutable snapshots
/// emitted by each autonomous provider into a single sorted list for UI.
///
/// Leaves out sessions that have rested for too long. They return with their next activity.
public actor SessionHub {
    private var cardsByAgent: [AgentKind: [SessionCard]] = [:]
    private var continuations: [UUID: AsyncStream<[SessionCard]>.Continuation] = [:]

    private let restingLimit: TimeInterval
    /// Sleeps until the next resting card expires.
    private var expiry: Task<Void, Never>?

    /// - Parameter restingLimit: How long a resting session stays in the list.
    public init(restingLimit: TimeInterval = 30 * 60) {
        self.restingLimit = restingLimit
    }

    /// Replace the snapshot slice owned by a single agent provider.
    public func update(agent: AgentKind, cards: [SessionCard]) {
        cardsByAgent[agent] = cards
        publish()
    }

    private func publish() {
        let merged = currentCards()
        for continuation in continuations.values {
            continuation.yield(merged)
        }

        expiry?.cancel()
        expiry = merged.filter { !$0.phase.isActive }.map(\.updatedAt).min().map { oldest in
            Task { [weak self, restingLimit] in
                let remaining = oldest.addingTimeInterval(restingLimit).timeIntervalSinceNow
                try? await Task.sleep(for: .seconds(max(remaining, 0)))
                guard !Task.isCancelled else { return }
                await self?.publish()
            }
        }
    }

    /// Active sessions sort ahead of resting ones; within each group, most recently updated first.
    public func currentCards() -> [SessionCard] {
        let oldest = Date(timeIntervalSinceNow: -restingLimit)
        return cardsByAgent.values
            .flatMap { $0 }
            .filter { $0.phase.isActive || $0.updatedAt > oldest }
            .sorted { lhs, rhs in
                if lhs.phase.isActive != rhs.phase.isActive {
                    return lhs.phase.isActive
                }
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.id < rhs.id
            }
    }

    /// Observe merged card updates. Immediately yields the current snapshot on subscribe.
    public func stream() -> AsyncStream<[SessionCard]> {
        let id = UUID()
        let initial = currentCards()
        return AsyncStream { continuation in
            continuations[id] = continuation
            continuation.yield(initial)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id: id) }
            }
        }
    }

    private func removeContinuation(id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
