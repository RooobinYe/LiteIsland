import LiteIslandCore
import Testing
@testable import LiteIslandUI

@MainActor
@Suite("IslandViewModel")
struct IslandViewModelTests {
    @Test("counts only active sessions")
    func activity() {
        let mixed = IslandViewModel(cards: PreviewFixtures.mixed)
        #expect(mixed.activeCount == 2)
        #expect(mixed.isThinking)

        let resting = IslandViewModel(cards: PreviewFixtures.error + PreviewFixtures.longMarkdown)
        #expect(resting.activeCount == 0)
        #expect(!resting.isThinking)
    }

    @Test("follows the hub", .timeLimit(.minutes(1)))
    func followsHub() async {
        let hub = SessionHub()
        let viewModel = IslandViewModel()
        let following = Task { await viewModel.follow(hub) }
        defer { following.cancel() }

        let cards = PreviewFixtures.thinking
        await hub.update(agent: cards[0].agent, cards: cards)
        while viewModel.cards != cards { await Task.yield() }
        await hub.update(agent: cards[0].agent, cards: [])
        while !viewModel.cards.isEmpty { await Task.yield() }
    }
}
