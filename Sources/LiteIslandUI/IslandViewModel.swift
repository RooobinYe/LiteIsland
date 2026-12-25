import LiteIslandCore
import Observation

/// View state of the island: the hub's latest merged snapshot.
@MainActor @Observable
public final class IslandViewModel {
    public private(set) var cards: [SessionCard]

    public init(cards: [SessionCard] = []) {
        self.cards = cards
    }

    public var activeCount: Int { cards.count(where: \.phase.isActive) }
    public var isThinking: Bool { cards.contains { $0.phase == .thinking } }

    /// Follows the hub until the calling task is cancelled.
    public func follow(_ hub: SessionHub) async {
        for await cards in await hub.stream() {
            self.cards = cards
        }
    }
}
