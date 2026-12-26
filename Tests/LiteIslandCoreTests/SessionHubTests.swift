import Foundation
import Testing
@testable import LiteIslandCore

@Suite("SessionHub")
struct SessionHubTests {
    @Test("merges multiple providers and ranks waiting sessions first, then thinking, then resting ones")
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
            updatedAt: older.addingTimeInterval(-1_000)
        )
        let failedPi = SessionCard(
            id: "pi-1",
            agent: .pi,
            title: "Scripts",
            phase: .error,
            updatedAt: older
        )
        let thinkingCodex = SessionCard(
            id: "codex-2",
            agent: .codex,
            title: "Core",
            phase: .thinking,
            updatedAt: newer
        )

        await hub.update(agent: .claude, cards: [restingClaude])
        await hub.update(agent: .antigravity, cards: [thinkingAntigravity])
        await hub.update(agent: .codex, cards: [thinkingCodex, waitingCodex])
        await hub.update(agent: .pi, cards: [failedPi])

        let cards = await hub.currentCards()
        #expect(cards.map(\.id) == ["codex-1", "codex-2", "agy-1", "claude-1", "pi-1"])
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
