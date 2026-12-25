import Foundation
import Testing
@testable import LiteIslandCore

@Suite("Resting sessions", .timeLimit(.minutes(1)))
struct RestingSessionsTests {
    private func card(_ phase: SessionPhase, restingFor seconds: TimeInterval) -> SessionCard {
        SessionCard(
            id: "\(phase)-\(Int(seconds))", agent: .pi, title: "", phase: phase, updatedAt: Date(timeIntervalSinceNow: -seconds)
        )
    }

    @Test("leaves out sessions that rested for over 30 minutes, but never active ones")
    func limit() async {
        let (snapshots, source) = AsyncStream<[SessionCard]>.makeStream()
        source.yield([
            card(.thinking, restingFor: 7200), card(.waiting, restingFor: 7201),
            card(.done, restingFor: 29 * 60), card(.done, restingFor: 31 * 60), card(.error, restingFor: 31 * 60),
        ])
        var visible = snapshots.droppingRested().makeAsyncIterator()
        #expect(await visible.next()?.map(\.id) == ["thinking-7200", "waiting-7201", "done-1740"])
    }

    @Test("a resting session disappears by itself, and returns once it is active again")
    func expiry() async {
        let (snapshots, source) = AsyncStream<[SessionCard]>.makeStream()
        var visible = snapshots.droppingRested(after: 0.2).makeAsyncIterator()
        source.yield([card(.done, restingFor: 0), card(.error, restingFor: -0.2)])
        #expect(await visible.next()?.count == 2)
        #expect(await visible.next()?.map(\.phase) == [.error])
        #expect(await visible.next() == [])
        source.yield([card(.thinking, restingFor: 5)])
        #expect(await visible.next()?.count == 1)
    }

    @Test("passes on every snapshot in order, and ends with its source")
    func order() async {
        let (snapshots, source) = AsyncStream<[SessionCard]>.makeStream()
        let sent = (1...200).map { [card(.thinking, restingFor: TimeInterval($0))] }
        sent.forEach { source.yield($0) }
        source.finish()
        var received: [[SessionCard]] = []
        for await cards in snapshots.droppingRested(after: 0.001) { received.append(cards) }
        #expect(received.last == sent.last)
        #expect(received == sent.filter(received.contains))
    }
}
