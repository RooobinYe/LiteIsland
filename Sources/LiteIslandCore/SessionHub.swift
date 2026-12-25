import Foundation

/// Lightweight, agent-agnostic aggregator that merges immutable snapshots
/// emitted by each autonomous provider into a single sorted list for UI.
public actor SessionHub {
    private var cardsByAgent: [AgentKind: [SessionCard]] = [:]
    private var continuations: [UUID: AsyncStream<[SessionCard]>.Continuation] = [:]

    public init() {}

    /// Replace the snapshot slice owned by a single agent provider.
    public func update(agent: AgentKind, cards: [SessionCard]) {
        cardsByAgent[agent] = cards
        let merged = currentCards()
        for continuation in continuations.values {
            continuation.yield(merged)
        }
    }

    /// Active sessions sort ahead of resting ones; within each group, most recently updated first.
    public func currentCards() -> [SessionCard] {
        cardsByAgent.values
            .flatMap { $0 }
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
