import Foundation
import Testing
@testable import LiteIslandCore

@Suite("SessionHub")
struct SessionHubTests {
    @Test("merges multiple providers and ranks active sessions before resting ones")
    func mergesAndSortsSnapshots() async {
        let hub = SessionHub()
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)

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
}
