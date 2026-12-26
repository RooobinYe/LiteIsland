import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Testing

/// What all providers share, shown with Claude's.
@Suite("Session tracking", .timeLimit(.minutes(1)))
struct SessionTrackingTests {
    private func send(_ hook: ClaudeHook, id: String = "s", pid: Int32? = nil, to provider: ClaudeProvider) async {
        await provider.ingest(claudeEnvelope(hook, ["session_id": id], context: HookContext(hostPID: pid)))
    }

    @Test("a killed process takes all of its cards along, but not those of another one")
    func processExit() async throws {
        let process = try sleeper(), other = try sleeper()
        defer { kill(other.processIdentifier, SIGKILL) }
        let provider = ClaudeProvider()
        for id in ["a", "b", "moved"] { await send(.prompt, id: id, pid: process.processIdentifier, to: provider) }
        await send(.prompt, id: "moved", pid: other.processIdentifier, to: provider)
        kill(process.processIdentifier, SIGKILL)
        #expect(await provider.firstCards { $0.map(\.id) == ["claude-moved"] } != nil)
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

    @Test("a turn that stays silent for too long ends, but a question stays open")
    func silence() async {
        let provider = ClaudeProvider(silenceLimit: .milliseconds(50))
        await send(.permission, id: "asking", to: provider)
        await send(.prompt, id: "silent", to: provider)
        let cards = await provider.firstCards { $0.contains { $0.phase == .done } }
        #expect(cards?.map(\.phase) == [.waiting, .done])
    }

    @Test("drift is reported once for each kind")
    func drift() async {
        let provider = ClaudeProvider()
        for name in ["New", "New", "Newer", "New", "Last"] {
            await provider.ingest(RawHookEnvelope(agent: .claude, eventName: name, payloadJSON: "{}"))
        }
        var names: [String] = []
        for await event in await provider.driftEvents() {
            names.append(event.eventName)
            if names.last == "Last" { break }
        }
        #expect(names == ["New", "Newer", "Last"])
    }
}
