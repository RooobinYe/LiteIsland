import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

@Suite("Claude provider", .timeLimit(.minutes(1)))
struct ClaudeProviderTests {
    private func first(
        _ provider: ClaudeProvider, where matches: @Sendable ([SessionCard]) -> Bool
    ) async -> [SessionCard]? {
        await provider.snapshots().first(where: matches)
    }

    private func send(_ hook: ClaudeHook, _ fields: [String: Any] = [:], pid: Int32? = nil, to provider: ClaudeProvider) async {
        await provider.ingest(envelope(hook.rawValue, payload: payload(fields), context: HookContext(hostPID: pid)))
    }

    private func sleeper() throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        return process
    }

    @Test("a conversation that was merely opened gets no card")
    func reopened() async {
        let provider = ClaudeProvider()
        await send(.sessionStart, ["source": "resume"], to: provider)
        await send(.interrupt, to: provider)
        await send(.stop, ["session_id": "other"], to: provider)
        #expect(await first(provider) { _ in true }?.map(\.id) == ["claude-other"])
    }

    @Test("a killed process takes its card along")
    func processExit() async throws {
        let process = try sleeper()
        let provider = ClaudeProvider()
        await send(.prompt, pid: process.processIdentifier, to: provider)
        #expect(await first(provider) { !$0.isEmpty } != nil)
        kill(process.processIdentifier, SIGKILL)
        #expect(await first(provider, where: \.isEmpty) != nil)
    }

    @Test("a process that is already gone is noticed as well")
    func alreadyExited() async throws {
        let process = try sleeper()
        kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
        let provider = ClaudeProvider()
        await send(.prompt, pid: process.processIdentifier, to: provider)
        #expect(await first(provider, where: \.isEmpty) != nil)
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
        let cards = await first(provider) { $0.contains { $0.phase == .done } }
        #expect(cards?.map(\.phase) == [.waiting, .done])
    }

    @Test("drift is reported once for each kind, without values, and does not stop anything")
    func drift() async {
        let provider = ClaudeProvider()
        for _ in 1...2 {
            await provider.ingest(envelope("BrandNew", payload: "{}"))
            await provider.ingest(envelope("Stop", payload: "not JSON: secret"))
            await provider.ingest(envelope("Stop", payload: #"{"id":"secret"}"#))
            await provider.ingest(envelope("Stop", payload: #"{"session_id":"s","background_tasks":7}"#))
        }
        await provider.ingest(envelope("UserPromptSubmit", payload: #"{"session_id":"s","transcript_path":"/nowhere"}"#))
        var events: [String] = []
        for await event in await provider.driftEvents() {
            events.append("\(event.eventName): \(event.detail)")
            if events.count == 6 { break }
        }
        #expect(events == [
            "BrandNew: Unknown event", "Stop: Payload is not a JSON object", "Stop: Missing session_id",
            "Stop: Missing transcript_path", "Stop: Missing background_tasks", "UserPromptSubmit: Missing prompt",
        ])
        #expect(await first(provider) { $0.first?.phase == .thinking } != nil)
    }

    @Test("a turn that LiteIsland joins halfway is completed from the transcript")
    func joinedHalfway() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("""
        {"type":"user","promptId":"p","message":{"content":"Fix it"}}
        {"type":"assistant","message":{"model":"claude-opus-5-6","content":[{"type":"text","text":"Looking."}]}}
        """.utf8).write(to: file)
        let provider = ClaudeProvider()
        await send(.toolBatch, ["transcript_path": file.path(percentEncoded: false)], to: provider)
        let card = await first(provider) { $0.first?.modelLabel != nil }?.first
        #expect(card?.exchange == SessionExchange(prompt: "Fix it", replySummary: "Looking."))
        #expect(card?.modelLabel == "opus-5.6")
    }
}
