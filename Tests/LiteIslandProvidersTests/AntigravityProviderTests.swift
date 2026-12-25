import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

@Suite("Antigravity provider", .timeLimit(.minutes(1)))
struct AntigravityProviderTests {
    private func first(
        _ provider: AntigravityProvider, where matches: @Sendable ([SessionCard]) -> Bool
    ) async -> [SessionCard]? {
        await provider.snapshots().first(where: matches)
    }

    private func send(
        _ hook: AntigravityHook, _ fields: [String: Any] = [:], pid: Int32? = nil, to provider: AntigravityProvider
    ) async {
        await provider.ingest(antigravityEnvelope(hook, fields, context: HookContext(hostPID: pid)))
    }

    private func sleeper() throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        return process
    }

    @Test("a subagent gets no card, and does not end the turn it works for")
    func subagent() async {
        let provider = AntigravityProvider()
        await send(.invocation, ["conversationId": "child"], to: provider)
        await send(.invocation, to: provider)
        await send(.stop, ["fullyIdle": false], to: provider)
        await send(.stop, ["conversationId": "child"], to: provider)
        await send(.invocation, ["conversationId": "last", "rootConversationId": "last"], to: provider)
        let cards = await first(provider) { $0.count > 1 }
        #expect(cards?.map(\.id) == ["antigravity-c", "antigravity-last"])
        #expect(cards?.map(\.phase) == [.thinking, .thinking])
    }

    @Test("the exit of the app takes all of its cards along, but not those of another process")
    func processExit() async throws {
        let app = try sleeper(), other = try sleeper()
        defer { kill(other.processIdentifier, SIGKILL) }
        let provider = AntigravityProvider()
        for id in ["a", "b", "moved"] {
            await send(.invocation, ["conversationId": id, "rootConversationId": id], pid: app.processIdentifier, to: provider)
        }
        // Antigravity goes on with interrupted turns once it runs again.
        await send(.invocation, ["conversationId": "moved", "rootConversationId": "moved"], pid: other.processIdentifier, to: provider)
        kill(app.processIdentifier, SIGKILL)
        #expect(await first(provider) { $0.map(\.id) == ["antigravity-moved"] } != nil)
    }

    @Test("a turn that stays silent for too long ends without counting as finished")
    func silence() async {
        let provider = AntigravityProvider(silenceLimit: .milliseconds(50))
        await send(.stop, ["fullyIdle": false], to: provider)
        let cards = await first(provider) { $0.first?.phase == .done }
        #expect(cards?.first?.finishedAt == nil)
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
        let card = await first(provider) { $0.first?.exchange.replySummary != nil }?.first
        #expect(card?.exchange == SessionExchange(prompt: "Hi", replySummary: "**Hello**"))
        #expect(card?.finishedAt == Date(timeIntervalSince1970: 0))
    }

    @Test("drift is reported once for each kind, without values, and does not stop anything")
    func drift() async {
        let provider = AntigravityProvider()
        for _ in 1...2 {
            for (name, payload) in [
                ("BrandNew", "{}"), ("Stop", "not JSON: secret"), ("Stop", #"{"id":"secret"}"#),
                ("Stop", #"{"conversationId":"c","terminationReason":"SECRET"}"#),
            ] {
                await provider.ingest(RawHookEnvelope(agent: .antigravity, eventName: name, payloadJSON: payload))
            }
        }
        await provider.ingest(RawHookEnvelope(agent: .antigravity, eventName: "Last", payloadJSON: "{}"))
        var events: [String] = []
        for await event in await provider.driftEvents() {
            if event.eventName == "Last" { break }
            events.append("\(event.eventName): \(event.detail)")
        }
        #expect(events == [
            "BrandNew: Unknown event", "Stop: Payload is not a JSON object", "Stop: Missing conversationId",
            "Stop: Missing transcriptPath", "Stop: Missing lastUserInput", "Stop: Missing fullyIdle",
            "Stop: Unknown terminationReason",
        ])
        #expect(await first(provider) { $0.first?.phase == .done } != nil)
    }
}
