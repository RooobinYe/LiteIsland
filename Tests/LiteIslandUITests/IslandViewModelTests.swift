import Foundation
import LiteIslandCore
import Testing
@testable import LiteIslandUI

@MainActor
@Suite("IslandViewModel")
struct IslandViewModelTests {
    @Test("counts only active sessions, and those of them that wait")
    func activity() {
        let mixed = IslandViewModel(cards: PreviewFixtures.mixed)
        #expect(mixed.activeCount == 2)
        #expect(mixed.waitingCount == 1)
        #expect(IslandViewModel(cards: PreviewFixtures.thinking).waitingCount == 0)

        let resting = IslandViewModel(cards: PreviewFixtures.error + PreviewFixtures.longMarkdown)
        #expect(resting.activeCount == 0)
    }

    @Test("an open list keeps its rows in place, drops ended sessions, and adds new ones at the end")
    func rowOrder() {
        func cards(_ ids: String...) -> [SessionCard] {
            ids.map { SessionCard(id: $0, agent: AgentKind.allCases[0], title: $0, phase: .thinking) }
        }
        var order = RowOrder()
        func rows(_ cards: [SessionCard]) -> String {
            let shown = order.apply(to: cards)
            order.update(with: cards)
            // What is drawn right after a change is what stays.
            #expect(order.apply(to: cards) == shown)
            return shown.map(\.id).joined()
        }
        #expect(rows(cards("a", "b", "c")) == "abc")
        #expect(rows(cards("c", "b", "a")) == "abc")
        #expect(rows(cards("d", "c", "a")) == "acd")
        #expect(rows(cards("e", "d", "c", "a")) == "acde")
        // Came back after it had ended.
        #expect(rows(cards("b", "e", "d", "c", "a")) == "acdeb")
        #expect(rows([]) == "")
        #expect(rows(cards("c", "a")) == "ca")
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

    @Test("tells the age of a phase in its largest unit", arguments: [
        (0, "just"), (58, "just"), (60, "1m"), (59 * 60 + 58, "59m"), (60 * 60, "1h"), (26 * 60 * 60, "1d"),
        // The clock was set back.
        (-600, "just"),
    ] as [(TimeInterval, String)])
    func age(seconds: TimeInterval, expected: String) {
        let card = SessionCard(id: "a", agent: AgentKind.allCases[0], title: "", phase: .thinking, updatedAt: .now)
        #expect(card.age(at: card.updatedAt.addingTimeInterval(seconds)) == expected)
    }

    @Test("reports each finished turn once, but no interrupted one", .timeLimit(.minutes(1)))
    func finishedTurns() async {
        let hub = SessionHub()
        let viewModel = IslandViewModel()
        var finished: [SessionCard] = []
        let following = Task { await viewModel.follow(hub.stream()) { finished.append($0) } }
        defer { following.cancel() }
        func update(_ phase: SessionPhase, reply: String, finishedAt: Date? = nil) async -> SessionCard {
            let card = SessionCard(
                id: "a", agent: AgentKind.allCases[0], title: "", phase: phase,
                exchange: SessionExchange(replySummary: reply), finishedAt: finishedAt
            )
            await hub.update(agent: card.agent, cards: [card])
            while viewModel.cards != [card] { await Task.yield() }
            return card
        }

        _ = await update(.thinking, reply: "1")
        let first = await update(.done, reply: "2", finishedAt: Date(timeIntervalSince1970: 1))
        #expect(finished == [first])
        viewModel.notice = first
        #expect(viewModel.isNoticeCurrent)
        // The rest of the reply arrives later. It belongs into the same notice.
        let completed = await update(.done, reply: "3", finishedAt: Date(timeIntervalSince1970: 1))
        #expect(finished.count == 1)
        #expect(viewModel.notice == completed)

        _ = await update(.thinking, reply: "4")
        #expect(!viewModel.isNoticeCurrent)
        #expect(viewModel.notice == completed)
        _ = await update(.stopped, reply: "interrupted")
        #expect(finished.count == 1)
        let failed = await update(.error, reply: "5", finishedAt: Date(timeIntervalSince1970: 2))
        #expect(finished == [first, failed])
    }
}
