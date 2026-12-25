import Foundation
import Testing
@testable import LiteIslandCore

@Suite("SessionHub")
struct SessionHubTests {
    @Test("merges multiple providers and ranks active sessions before resting ones")
    func mergesAndSortsSnapshots() async {
        let hub = SessionHub()
        let newer = Date()
        let older = newer.addingTimeInterval(-1_000)

        let restingClaude = SessionCard(
            id: "claude-1",
            agent: .claude,
            title: "LiteIsland",
            modelLabel: "claude-sonnet",
            phase: .done,
            updatedAt: newer
        )
        let thinkingAntigravity = SessionCard(
            id: "agy-1",
            agent: .antigravity,
            title: "LiteIsland",
            phase: .thinking,
            updatedAt: older
        )
        let waitingCodex = SessionCard(
            id: "codex-1",
            agent: .codex,
            title: "API",
            phase: .waiting,
            updatedAt: newer
        )

        await hub.update(agent: .claude, cards: [restingClaude])
        await hub.update(agent: .antigravity, cards: [thinkingAntigravity])
        await hub.update(agent: .codex, cards: [waitingCodex])

        let cards = await hub.currentCards()
        #expect(cards.map(\.id) == ["codex-1", "agy-1", "claude-1"])
    }

    @Test("replaces only the updated provider slice without touching others")
    func providerSliceIsolation() async {
        let hub = SessionHub()
        let piCard = SessionCard(id: "pi-1", agent: .pi, title: "Scripts", phase: .thinking)
        let codexCard = SessionCard(id: "codex-1", agent: .codex, title: "Core", phase: .done)

        await hub.update(agent: .pi, cards: [piCard])
        await hub.update(agent: .codex, cards: [codexCard])
        await hub.update(agent: .pi, cards: [])

        let cards = await hub.currentCards()
        #expect(cards.map(\.id) == ["codex-1"])
    }

    private func card(_ phase: SessionPhase, restingFor seconds: TimeInterval) -> SessionCard {
        SessionCard(
            id: "\(phase)-\(Int(seconds))", agent: .pi, title: "", phase: phase, updatedAt: Date(timeIntervalSinceNow: -seconds)
        )
    }

    @Test("leaves out sessions that rested for over 30 minutes, but never active ones")
    func restingLimit() async {
        let hub = SessionHub()
        await hub.update(agent: .pi, cards: [
            card(.done, restingFor: 29 * 60), card(.done, restingFor: 31 * 60), card(.error, restingFor: 31 * 60),
            card(.thinking, restingFor: 7200), card(.waiting, restingFor: 7201),
        ])
        #expect(await hub.currentCards().map(\.id) == ["thinking-7200", "waiting-7201", "done-1740"])
    }

    @Test("a resting session disappears by itself, and returns once it is active again", .timeLimit(.minutes(1)))
    func expiry() async {
        let hub = SessionHub(restingLimit: 0.1)
        var updates = await hub.stream().makeAsyncIterator()
        #expect(await updates.next() == [])
        await hub.update(agent: .pi, cards: [card(.done, restingFor: 0), card(.done, restingFor: -0.1)])
        #expect(await updates.next()?.count == 2)
        #expect(await updates.next()?.count == 1)
        #expect(await updates.next() == [])
        await hub.update(agent: .pi, cards: [card(.thinking, restingFor: 5)])
        #expect(await updates.next()?.count == 1)
    }
}
