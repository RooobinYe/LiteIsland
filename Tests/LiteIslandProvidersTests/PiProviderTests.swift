import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

@Suite("Pi provider", .timeLimit(.minutes(1)))
struct PiProviderTests {
    private func send(
        _ hook: PiHook, _ fields: [String: Any] = [:], pid: Int32? = nil, at seconds: TimeInterval = 0, to provider: PiProvider
    ) async {
        await provider.ingest(piEnvelope(hook.rawValue, fields, context: HookContext(hostPID: pid), at: seconds))
    }

    @Test("a conversation without any activity gets no card")
    func inactive() async {
        let provider = PiProvider()
        await send(.modelChange, to: provider)
        await send(.answer, to: provider)
        await send(.settled, ["aborted": true], to: provider)
        await send(.shutdown, to: provider)
        await send(.start, ["session_id": "other"], to: provider)
        #expect(await provider.firstCards { _ in true }?.map(\.id) == ["pi-other"])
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
        #expect(await provider.firstCards { $0.map(\.id) == ["pi-b"] } != nil)
        kill(process.processIdentifier, SIGKILL)
        #expect(await provider.firstCards(where: \.isEmpty) != nil)
    }

    /// The IDs of all cards after every change, up to the card of a last session without a process.
    private func history(of provider: PiProvider) async -> [[String]] {
        await send(.start, ["session_id": "last"], to: provider)
        var history: [[String]] = []
        for await cards in await provider.snapshots() {
            history.append(cards.map(\.id))
            if history.last?.contains("pi-last") == true { break }
        }
        return history
    }

    @Test("a process has a single card, even if the end of its previous session was lost", arguments: [
        (PiHook.start, [["pi-a"], ["pi-b"], ["pi-b", "pi-last"]]),
        (.modelChange, [["pi-a"], [], ["pi-last"]]),
        (.shutdown, [["pi-a"], [], ["pi-last"]]),
    ])
    func lostShutdown(first hook: PiHook, expected: [[String]]) async {
        let provider = PiProvider()
        await send(.start, ["session_id": "a"], pid: getpid(), to: provider)
        await send(hook, ["session_id": "b"], pid: getpid(), at: 1, to: provider)
        #expect(await history(of: provider) == expected)
    }

    @Test("late events of the previous session change nothing", arguments: [PiHook.start, .modelChange])
    func lateEvents(first hook: PiHook) async {
        let provider = PiProvider()
        await send(hook, ["session_id": "b"], pid: getpid(), at: 2, to: provider)
        await send(.settled, ["session_id": "a", "reason": "stop"], pid: getpid(), at: 1, to: provider)
        await send(.shutdown, ["session_id": "a"], pid: getpid(), at: 1, to: provider)
        #expect(await history(of: provider) == (hook == .start ? [["pi-b"], ["pi-b", "pi-last"]] : [["pi-last"]]))
    }

    @Test("a process can return to its previous session")
    func returnToSession() async {
        let provider = PiProvider()
        for (seconds, id) in ["a", "b", "a"].enumerated() {
            await send(.start, ["session_id": id], pid: getpid(), at: TimeInterval(seconds), to: provider)
        }
        #expect(await history(of: provider) == [["pi-a"], ["pi-b"], ["pi-a"], ["pi-a", "pi-last"]])
    }

    @Test("sessions of other or unknown processes are left alone")
    func otherProcesses() async {
        let provider = PiProvider()
        await send(.start, ["session_id": "a"], to: provider)
        await send(.start, ["session_id": "b"], to: provider)
        await send(.start, ["session_id": "c"], pid: getppid(), to: provider)
        await send(.start, ["session_id": "d"], pid: getpid(), to: provider)
        #expect(await history(of: provider).last == ["pi-a", "pi-b", "pi-c", "pi-d", "pi-last"])
    }

    @Test("drift is reported without values, and only an unusable event is dropped")
    func drift() {
        var details: [String] = []
        let events = [
            ("brand_new", "{}"), ("agent_start", "not JSON: secret"), ("agent_start", #"{"session_id":""}"#),
            ("message_end", #"{"session_id":"s","role":"secret","model":""}"#),
            ("agent_settled", #"{"session_id":"s","model":"m","aborted":"secret"}"#),
            ("agent_settled", #"{"session_id":"s","model":"m","aborted":false,"reason":"secret"}"#),
        ].map { name, payload in
            PiEvent(RawHookEnvelope(agent: .pi, eventName: name, payloadJSON: payload)) { details.append("\(name): \($0)") }
        }
        #expect(details == [
            "brand_new: Unknown event", "agent_start: Payload is not a JSON object", "agent_start: Missing session_id",
            "message_end: Missing or unknown role", "message_end: Missing model",
            "agent_settled: Missing aborted", "agent_settled: Missing or unknown reason",
        ])
        #expect(events.map { $0 != nil } == [false, false, false, true, true, true])
    }
}
