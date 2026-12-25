import Foundation
import LiteIslandCore
import Testing
@testable import LiteIsland

@Suite("FixtureProvider")
struct FixtureProviderTests {
    @Test("ignores events it does not know", .timeLimit(.minutes(1)))
    func unknownEvent() async {
        let provider = FixtureProvider(agent: .claude)
        for (event, id) in [("card", "1"), ("crad", "2"), ("card", "3"), ("end", "1")] {
            await provider.ingest(RawHookEnvelope(
                agent: .claude, eventName: event, capturedAt: .now, payloadJSON: #"{"id":"\#(id)"}"#
            ))
        }
        var snapshots: [[String]] = []
        for await cards in await provider.snapshots() {
            snapshots.append(cards.map(\.id).sorted())
            if snapshots.count == 3 { break }
        }
        #expect(snapshots == [["claude-1"], ["claude-1", "claude-3"], ["claude-3"]])
    }
}
