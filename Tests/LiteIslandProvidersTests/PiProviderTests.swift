import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

@Suite("Pi provider", .timeLimit(.minutes(1)))
struct PiProviderTests {
    private func first(
        _ provider: PiProvider, where matches: @Sendable ([SessionCard]) -> Bool
    ) async -> [SessionCard]? {
        await provider.snapshots().first(where: matches)
    }

    private func send(_ hook: PiHook, _ fields: [String: Any] = [:], pid: Int32? = nil, to provider: PiProvider) async {
        await provider.ingest(piEnvelope(hook.rawValue, fields, context: HookContext(hostPID: pid)))
    }

    private func sleeper() throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        return process
    }

    @Test("a conversation without any activity gets no card")
    func inactive() async {
        let provider = PiProvider()
        await send(.modelChange, to: provider)
        await send(.answer, to: provider)
        await send(.settled, ["aborted": true], to: provider)
        await send(.shutdown, to: provider)
        await send(.start, ["session_id": "other"], to: provider)
        #expect(await first(provider) { _ in true }?.map(\.id) == ["pi-other"])
    }

    @Test("a killed process takes its card along, even if it had already exited")
    func processExit() async throws {
        let process = try sleeper()
        defer { process.terminate() }
        let provider = PiProvider()
        await send(.start, pid: process.processIdentifier, to: provider)
        #expect(await first(provider) { !$0.isEmpty } != nil)
        kill(process.processIdentifier, SIGKILL)
        #expect(await first(provider, where: \.isEmpty) != nil)
        process.waitUntilExit()

        let late = PiProvider()
        await send(.start, pid: process.processIdentifier, to: late)
        #expect(await first(late, where: \.isEmpty) != nil)
    }

    @Test("the end of an old process does not remove a conversation that is open in a new one")
    func replacedProcess() async throws {
        let old = try sleeper(), new = try sleeper()
        defer { kill(new.processIdentifier, SIGKILL) }
        let provider = PiProvider()
        await send(.message, ["role": "assistant", "reply": "1"], pid: old.processIdentifier, to: provider)
        await send(.message, ["role": "assistant", "reply": "2"], pid: new.processIdentifier, to: provider)
        await send(.shutdown, pid: old.processIdentifier, to: provider)
        kill(old.processIdentifier, SIGKILL)
        old.waitUntilExit()
        try await Task.sleep(for: .milliseconds(100))
        await send(.message, ["role": "assistant", "reply": "3"], pid: new.processIdentifier, to: provider)
        var replies: [String?] = []
        for await cards in await provider.snapshots() {
            replies.append(cards.first?.exchange.replySummary)
            if replies.last == "3" { break }
        }
        #expect(replies == ["1", "2", "3"])
    }

    @Test("a process that turned to another session still takes its card along")
    func switchedSession() async throws {
        let process = try sleeper()
        let provider = PiProvider()
        await send(.start, ["session_id": "a"], pid: process.processIdentifier, to: provider)
        await send(.shutdown, ["session_id": "a"], pid: process.processIdentifier, to: provider)
        await send(.start, ["session_id": "b"], pid: process.processIdentifier, to: provider)
        #expect(await first(provider) { $0.map(\.id) == ["pi-b"] } != nil)
        kill(process.processIdentifier, SIGKILL)
        #expect(await first(provider, where: \.isEmpty) != nil)
    }

    @Test("a turn that stays silent for too long ends, but a question stays open")
    func silence() async {
        let provider = PiProvider(silenceLimit: .milliseconds(50))
        await send(.question, ["session_id": "asking"], to: provider)
        await send(.start, ["session_id": "silent"], to: provider)
        let cards = await first(provider) { $0.contains { $0.phase == .done } }
        #expect(cards?.map(\.phase) == [.waiting, .done])
    }

    @Test("drift is reported once for each kind, without values, and does not stop anything")
    func drift() async {
        let provider = PiProvider()
        for _ in 1...2 {
            await provider.ingest(piEnvelope("brand_new"))
            await provider.ingest(RawHookEnvelope(agent: .pi, eventName: "agent_start", payloadJSON: "not JSON: secret"))
            await provider.ingest(piEnvelope("agent_start", ["session_id": ""]))
            await provider.ingest(piEnvelope("message_end", ["role": "secret", "model": ""]))
            await provider.ingest(piEnvelope("agent_settled", ["aborted": "secret"]))
            await provider.ingest(piEnvelope("agent_settled", ["reason": "secret"]))
        }
        var events: [String] = []
        for await event in await provider.driftEvents() {
            events.append("\(event.eventName): \(event.detail)")
            if events.count == 7 { break }
        }
        #expect(events == [
            "brand_new: Unknown event", "agent_start: Payload is not a JSON object", "agent_start: Missing session_id",
            "message_end: Missing or unknown role", "message_end: Missing model",
            "agent_settled: Missing aborted", "agent_settled: Missing or unknown reason",
        ])
        #expect(await first(provider) { $0.first?.phase == .done } != nil)
    }
}
