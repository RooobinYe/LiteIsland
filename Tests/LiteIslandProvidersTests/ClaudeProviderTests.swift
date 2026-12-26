import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

@Suite("Claude provider", .timeLimit(.minutes(1)))
struct ClaudeProviderTests {
    private func send(_ hook: ClaudeHook, _ fields: [String: Any] = [:], pid: Int32? = nil, to provider: ClaudeProvider) async {
        await provider.ingest(claudeEnvelope(hook, fields, context: HookContext(hostPID: pid)))
    }

    @Test("a subagent's event alone brings no card")
    func subagentFirst() async {
        let provider = ClaudeProvider()
        await send(.toolBatch, ["agent_id": "a"], to: provider)
        await send(.stop, ["session_id": "other"], to: provider)
        #expect(await provider.firstCards { _ in true }?.map(\.id) == ["claude-other"])
    }

    @Test("a conversation that was merely opened gets no card")
    func reopened() async {
        let provider = ClaudeProvider()
        await send(.sessionStart, ["source": "resume"], to: provider)
        await send(.interrupt, to: provider)
        await send(.stop, ["session_id": "other"], to: provider)
        #expect(await provider.firstCards { _ in true }?.map(\.id) == ["claude-other"])
    }

    @Test("a killed process takes its card along")
    func processExit() async throws {
        let process = try sleeper()
        let provider = ClaudeProvider()
        await send(.prompt, pid: process.processIdentifier, to: provider)
        #expect(await provider.firstCards { !$0.isEmpty } != nil)
        kill(process.processIdentifier, SIGKILL)
        #expect(await provider.firstCards(where: \.isEmpty) != nil)
    }

    @Test("a process that is already gone is noticed as well")
    func alreadyExited() async throws {
        let process = try sleeper()
        kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
        let provider = ClaudeProvider()
        await send(.prompt, pid: process.processIdentifier, to: provider)
        #expect(await provider.firstCards(where: \.isEmpty) != nil)
    }

    @Test("the end of an old process does not remove a conversation that has moved to a new one")
    func replacedProcess() async throws {
        let old = try sleeper(), new = try sleeper()
        defer { kill(new.processIdentifier, SIGKILL) }
        let provider = ClaudeProvider()
        await send(.stop, ["last_assistant_message": "1"], pid: old.processIdentifier, to: provider)
        await send(.stop, ["last_assistant_message": "2"], pid: new.processIdentifier, to: provider)
        await send(.sessionEnd, pid: old.processIdentifier, to: provider)
        kill(old.processIdentifier, SIGKILL)
        old.waitUntilExit()
        try await Task.sleep(for: .milliseconds(100))
        await send(.stop, ["last_assistant_message": "3"], pid: new.processIdentifier, to: provider)
        var replies: [String?] = []
        for await cards in await provider.snapshots() {
            replies.append(cards.first?.exchange.replySummary)
            if replies.last == "3" { break }
        }
        #expect(replies == ["1", "2", "3"])
    }

    @Test("a turn that stays silent for too long ends, but a question stays open")
    func silence() async {
        let provider = ClaudeProvider(silenceLimit: .milliseconds(50))
        await send(.permission, ["session_id": "asking"], to: provider)
        await send(.prompt, ["session_id": "silent"], to: provider)
        let cards = await provider.firstCards { $0.contains { $0.phase == .done } }
        #expect(cards?.map(\.phase) == [.waiting, .done])
    }

    @Test("drift is reported once for each kind, without values, and does not stop anything")
    func drift() async {
        let provider = ClaudeProvider()
        for _ in 1...2 {
            await provider.ingest(RawHookEnvelope(agent: .claude, eventName: "BrandNew", payloadJSON: "{}"))
            await provider.ingest(RawHookEnvelope(agent: .claude, eventName: "Stop", payloadJSON: "not JSON: secret"))
            await provider.ingest(RawHookEnvelope(agent: .claude, eventName: "Stop", payloadJSON: #"{"id":"secret"}"#))
            await provider.ingest(RawHookEnvelope(agent: .claude, eventName: "Stop", payloadJSON: #"{"session_id":"s","background_tasks":7}"#))
        }
        await provider.ingest(RawHookEnvelope(agent: .claude, eventName: "UserPromptSubmit", payloadJSON: #"{"session_id":"s","transcript_path":"/nowhere"}"#))
        var events: [String] = []
        for await event in await provider.driftEvents() {
            events.append("\(event.eventName): \(event.detail)")
            if events.count == 6 { break }
        }
        #expect(events == [
            "BrandNew: Unknown event", "Stop: Payload is not a JSON object", "Stop: Missing session_id",
            "Stop: Missing transcript_path", "Stop: Missing background_tasks", "UserPromptSubmit: Missing prompt",
        ])
        #expect(await provider.firstCards { $0.first?.phase == .thinking } != nil)
    }

    @Test("a turn that LiteIsland joins halfway is completed from the transcript")
    func joinedHalfway() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("""
        {"type":"user","promptId":"p","message":{"content":"Fix it"}}
        {"type":"assistant","message":{"model":"claude-opus-5-6","content":[{"type":"text","text":"Looking."}]}}
        {"type":"custom-title","customTitle":"Repair the build","sessionId":"s"}
        """.utf8).write(to: file)
        let provider = ClaudeProvider()
        await send(.toolBatch, ["transcript_path": file.path(percentEncoded: false)], to: provider)
        let card = await provider.firstCards { $0.first?.modelLabel != nil }?.first
        #expect(card?.exchange == SessionExchange(prompt: "Fix it", replySummary: "Looking."))
        #expect(card?.modelLabel == "opus-5.6")
        #expect(card?.sessionTitle == "Repair the build")

        // The title is worth reading even if the hook tells everything else.
        let informed = ClaudeProvider()
        await send(.stop, [
            "transcript_path": file.path(percentEncoded: false), "last_assistant_message": "Done",
            "model": "claude-sonnet-5-6",
        ], to: informed)
        let titled = await informed.firstCards { $0.first?.sessionTitle != nil }?.first
        #expect(titled?.exchange.replySummary == "Done")
        #expect(titled?.modelLabel == "sonnet-5.6")
    }
}
