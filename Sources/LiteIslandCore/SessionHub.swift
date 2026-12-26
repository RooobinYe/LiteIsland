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

    /// Sessions that wait for the user come first, then the others that are active, then the resting
    /// ones. Within each group, the most recently updated comes first.
    public func currentCards() -> [SessionCard] {
        cardsByAgent.values
            .flatMap { $0 }
            .sorted { lhs, rhs in
                if lhs.phase.rank != rhs.phase.rank {
                    return lhs.phase.rank < rhs.phase.rank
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

private extension SessionPhase {
    var rank: Int {
        switch self {
        case .waiting: 0
        case .thinking: 1
        case .done, .error: 2
        }
    }
}
