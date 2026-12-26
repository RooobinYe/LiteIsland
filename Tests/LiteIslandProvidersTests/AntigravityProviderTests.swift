import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

@Suite("Antigravity provider", .timeLimit(.minutes(1)))
struct AntigravityProviderTests {
    private func send(
        _ hook: AntigravityHook, _ fields: [String: Any] = [:], pid: Int32? = nil, to provider: AntigravityProvider
    ) async {
        await provider.ingest(antigravityEnvelope(hook, fields, context: HookContext(hostPID: pid)))
    }

    @Test("a subagent gets no card, and does not end the turn it works for")
    func subagent() async {
        let provider = AntigravityProvider()
        await send(.invocation, ["conversationId": "child"], to: provider)
        await send(.invocation, to: provider)
        await send(.stop, ["fullyIdle": false], to: provider)
        await send(.stop, ["conversationId": "child"], to: provider)
        await send(.invocation, ["conversationId": "last", "rootConversationId": "last"], to: provider)
        let cards = await provider.firstCards { $0.count > 1 }
        #expect(cards?.map(\.id) == ["antigravity-c", "antigravity-last"])
        #expect(cards?.map(\.phase) == [.thinking, .thinking])
    }

    @Test("a working subagent keeps the turn alive")
    func subagentKeepsAlive() async throws {
        let provider = AntigravityProvider(silenceLimit: .milliseconds(400))
        await send(.stop, ["fullyIdle": false], to: provider)
        for _ in 1...8 {
            try await Task.sleep(for: .milliseconds(100))
            await send(.invocation, ["conversationId": "child"], to: provider)
        }
        await send(.stop, ["error": ""], to: provider)
        var phases: [SessionPhase?] = []
        for await cards in await provider.snapshots() {
            phases.append(cards.first?.phase)
            if cards.first?.phase == .done { #expect(cards.first?.finishedAt != nil); break }
        }
        #expect(phases == [.thinking, .done])
    }

    @Test("the reply comes from the transcript")
    func reply() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("""
        {"type":"USER_INPUT","content":"<USER_REQUEST>\\nHi\\n</USER_REQUEST>"}
        {"type":"PLANNER_RESPONSE","content":"**Hello**"}
        """.utf8).write(to: file)
        let provider = AntigravityProvider()
        await send(.stop, ["transcriptPath": file.path(percentEncoded: false)], to: provider)
        let card = await provider.firstCards { $0.first?.exchange.replySummary != nil }?.first
        #expect(card?.exchange == SessionExchange(prompt: "Hi", replySummary: "**Hello**"))
        #expect(card?.finishedAt == Date(timeIntervalSince1970: 0))
    }

    @Test("drift is reported without values, and only an unusable event is dropped")
    func drift() {
        var details: [String] = []
        let events = [
            ("BrandNew", "{}"), ("Stop", "not JSON: secret"), ("Stop", #"{"id":"secret"}"#),
            ("Stop", #"{"conversationId":"c","terminationReason":"SECRET"}"#),
        ].map { name, payload in
            AntigravityEvent(RawHookEnvelope(agent: .antigravity, eventName: name, payloadJSON: payload)) { details.append("\(name): \($0)") }
        }
        #expect(details == [
            "BrandNew: Unknown event", "Stop: Payload is not a JSON object", "Stop: Missing conversationId",
            "Stop: Missing transcriptPath", "Stop: Missing lastUserInput", "Stop: Missing fullyIdle",
            "Stop: Unknown terminationReason",
        ])
        #expect(events.map { $0 != nil } == [false, false, false, true])
    }
}
