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

        let resting = IslandViewModel(cards: PreviewFixtures.error + PreviewFixtures.longMarkdown)
        #expect(resting.activeCount == 0)
    }

    @Test("shows the test card without touching real sessions")
    func testCard() {
        let viewModel = IslandViewModel(cards: PreviewFixtures.error)
        viewModel.testCard = PreviewFixtures.thinking[0]
        #expect(viewModel.cards == PreviewFixtures.thinking + PreviewFixtures.error)
        viewModel.testCard = nil
        #expect(viewModel.cards == PreviewFixtures.error)
    }

    @Test("follows the hub", .timeLimit(.minutes(1)))
    func followsHub() async {
        let hub = SessionHub()
        let viewModel = IslandViewModel()
        let following = Task { await viewModel.follow(hub.stream()) }
        defer { following.cancel() }

        let cards = PreviewFixtures.thinking
        await hub.update(agent: cards[0].agent, cards: cards)
        while viewModel.cards != cards { await Task.yield() }
        await hub.update(agent: cards[0].agent, cards: [])
        while !viewModel.cards.isEmpty { await Task.yield() }
    }
}
