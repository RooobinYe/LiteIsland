import Foundation
import LiteIslandCore
@testable import LiteIslandProviders
import Synchronization
import Testing

@Suite("Codex provider", .timeLimit(.minutes(1)))
struct CodexProviderTests {
    /// What the provider sees of the processes on this Mac.
    private final class Processes: Sendable {
        private let state = Mutex<(servers: Set<Int32>, terminals: [CodexTerminal])>(([], []))

        init(servers: Set<Int32> = [], terminals: [CodexTerminal] = []) {
            state.withLock { $0 = (servers, terminals) }
        }

        func setTerminals(_ terminals: [CodexTerminal]) { state.withLock { $0.terminals = terminals } }

        var lookup: CodexTerminals {
            CodexTerminals(
                isServer: { pid in self.state.withLock { $0.servers.contains(pid) } },
                open: { self.state.withLock { $0.terminals } }
            )
        }
    }

    private func provider(
        silenceLimit: Duration = .seconds(1800), processes: Processes = Processes()
    ) -> CodexProvider {
        CodexProvider(silenceLimit: silenceLimit, terminals: processes.lookup)
    }

    private func send(
        _ hook: CodexHook, _ fields: [String: Any] = [:], pid: Int32? = nil, tty: String? = nil, app: String? = nil,
        at seconds: TimeInterval = 0, to provider: CodexProvider
    ) async {
        let context = HookContext(hostPID: pid, bundleIdentifier: app, tty: tty)
        await provider.ingest(codexEnvelope(hook, fields, context: context, at: seconds))
    }

    private func terminal(_ pid: Int32, tty: String = "/dev/ttys001", input seconds: TimeInterval = 0) -> CodexTerminal {
        CodexTerminal(
            pid: pid, tty: tty, cwd: "/demo", bundleIdentifier: "com.mitchellh.ghostty",
            lastInput: Date(timeIntervalSince1970: seconds)
        )
    }

    @Test("events that are no activity create no card")
    func noActivity() async {
        let provider = provider()
        await send(.interrupt, to: provider)
        await send(.response, to: provider)
        await send(.request, ["kind": "background_compaction"], to: provider)
        await send(.sessionEnd, to: provider)
        await send(.prompt, ["session_id": "other"], to: provider)
        #expect(await provider.firstCards { _ in true }?.map(\.id) == ["codex-other"])
    }

    @Test("a killed process takes all of its cards along")
    func processExit() async throws {
        let process = try sleeper()
        let provider = provider()
        await send(.prompt, ["session_id": "a"], pid: process.processIdentifier, to: provider)
        await send(.stop, ["session_id": "b"], pid: process.processIdentifier, to: provider)
        #expect(await provider.firstCards { $0.count == 2 } != nil)
        kill(process.processIdentifier, SIGKILL)
        #expect(await provider.firstCards(where: \.isEmpty) != nil)
    }

    @Test("the end of an old process does not remove a conversation that has moved to a new one")
    func replacedProcess() async throws {
        let old = try sleeper(), new = try sleeper()
        defer { kill(new.processIdentifier, SIGKILL) }
        let provider = provider()
        await send(.prompt, ["prompt": "1"], pid: old.processIdentifier, to: provider)
        await send(.prompt, ["prompt": "2"], pid: new.processIdentifier, to: provider)
        await send(.sessionEnd, pid: old.processIdentifier, to: provider)
        kill(old.processIdentifier, SIGKILL)
        old.waitUntilExit()
        try await Task.sleep(for: .milliseconds(100))
        await send(.prompt, ["prompt": "3"], pid: new.processIdentifier, to: provider)
        var prompts: [String?] = []
        for await cards in await provider.snapshots() {
            prompts.append(cards.first?.exchange.prompt)
            if prompts.last == "3" { break }
        }
        #expect(prompts == ["1", "2", "3"])
    }

    @Test("Stop ends the turn by itself after a moment")
    func stop() async {
        let provider = provider()
        await send(.prompt, at: 1, to: provider)
        await send(.stop, at: 2, to: provider)
        let card = await provider.firstCards { $0.first?.phase == .done }?.first
        #expect(card?.finishedAt == Date(timeIntervalSince1970: 2))
        #expect(card?.exchange == SessionExchange(prompt: "Hi", replySummary: "Bye"))
    }

    @Test("a turn that stays silent for too long ends, but a question stays open")
    func silence() async {
        let provider = provider(silenceLimit: .milliseconds(50))
        await send(.permission, ["session_id": "asking"], to: provider)
        await send(.prompt, ["session_id": "silent"], to: provider)
        let cards = await provider.firstCards { $0.contains { $0.phase == .done } }
        #expect(cards?.map(\.phase) == [.waiting, .done])
    }

    // MARK: - Shared background server

    @Test("a session of the background server leads to the terminal that was typed in, and stays there")
    func sharedServer() async throws {
        let one = try sleeper(), two = try sleeper(), server = try sleeper()
        defer { [one, two, server].forEach { kill($0.processIdentifier, SIGKILL) } }
        let processes = Processes(servers: [server.processIdentifier])
        let provider = provider(processes: processes)
        // The server still has the app in its environment that it was once started from.
        for (id, date, inputs) in [("a", 10.1, (10.0, 5.0)), ("b", 20.1, (10.0, 20.0))] {
            processes.setTerminals([
                terminal(one.processIdentifier, tty: "/dev/ttys001", input: inputs.0),
                terminal(two.processIdentifier, tty: "/dev/ttys002", input: inputs.1),
            ])
            await send(.prompt, ["session_id": id], pid: server.processIdentifier, app: "com.apple.Terminal", at: date, to: provider)
        }
        await send(.permission, ["session_id": "a"], pid: server.processIdentifier, app: "com.apple.Terminal", at: 21, to: provider)
        let cards = await provider.firstCards { $0.first?.phase == .waiting }
        #expect(cards?.map(\.focusTarget) == [
            .terminal(bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001"),
            .terminal(bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys002"),
        ])
    }

    @Test("closing the terminal removes a resting session of the background server, and lets a working one finish")
    func closedTerminal() async throws {
        let window = try sleeper(), server = try sleeper()
        defer { kill(server.processIdentifier, SIGKILL) }
        let processes = Processes(servers: [server.processIdentifier], terminals: [terminal(window.processIdentifier)])
        let provider = provider(processes: processes)
        await send(.prompt, ["session_id": "resting"], pid: server.processIdentifier, to: provider)
        await send(.interrupt, ["session_id": "resting"], pid: server.processIdentifier, to: provider)
        // The app is the one that the server was once started from, and not a way back to the session.
        await send(.prompt, ["session_id": "working"], pid: server.processIdentifier, app: "com.apple.Terminal", to: provider)
        kill(window.processIdentifier, SIGKILL)
        let left = await provider.firstCards { $0.map(\.id) == ["codex-working"] }
        #expect(left?.first?.phase == .thinking)
        #expect(left?.first?.focusTarget == nil)
        await send(.stop, ["session_id": "working"], pid: server.processIdentifier, to: provider)
        #expect(await provider.firstCards { $0.first?.phase == .done } != nil)
    }

    @Test("Codex Desktop and sessions with a terminal of their own do not look for another one")
    func ownTerminal() async {
        let provider = provider(processes: Processes(servers: [1], terminals: [terminal(2, tty: "/dev/ttys009")]))
        await send(.prompt, ["session_id": "a"], pid: 1, app: CodexEvent.desktopApp, to: provider)
        await send(.prompt, ["session_id": "b"], pid: 1, tty: "/dev/ttys003", app: "com.apple.Terminal", to: provider)
        let cards = await provider.firstCards { $0.count == 2 }
        #expect(cards?.map(\.focusTarget) == [
            .desktopApp(
                bundleIdentifier: CodexEvent.desktopApp, deepLink: DeepLink(prefix: "codex://threads/", id: "a")
            ),
            .terminal(bundleIdentifier: "com.apple.Terminal", tty: "/dev/ttys003"),
        ])
    }

    @Test("which terminal a prompt came from")
    func chooseTerminal() {
        let one = terminal(1, input: 10), two = terminal(2, input: 50), date = Date(timeIntervalSince1970: 50.3)
        func choose(cwd: String? = "/demo", current: CodexTerminal? = nil, promptDate: Date?) -> Int32? {
            CodexTerminal.choose(from: [one, two], cwd: cwd, current: current, promptDate: promptDate)?.pid
        }
        // Even if the session was shown elsewhere before.
        #expect(choose(current: one, promptDate: date) == 2)
        // Sent from a queue.
        #expect(choose(current: one, promptDate: date + 60) == 1)
        #expect(choose(promptDate: date + 60) == 2)
        #expect(choose(cwd: "/elsewhere", promptDate: date + 60) == nil)
        // Joined halfway, with two candidates.
        #expect(choose(promptDate: nil) == nil)
    }

    @Test("which terminal a prompt came from if several were typed in around that time")
    func chooseAmongRecentTerminals() {
        let date = Date(timeIntervalSince1970: 50)
        func choose(_ inputs: [TimeInterval], folders: [String], current: Int32? = nil) -> Int32? {
            let terminals = zip(inputs, folders).enumerated().map { index, terminal in
                CodexTerminal(
                    pid: Int32(index + 1), tty: "/dev/ttys00\(index)", cwd: terminal.1, bundleIdentifier: nil,
                    lastInput: date + terminal.0
                )
            }
            let current = terminals.first { $0.pid == current }
            return CodexTerminal.choose(from: terminals, cwd: "/demo", current: current, promptDate: date)?.pid
        }
        // The user moves on to another terminal right after sending the prompt.
        #expect(choose([-0.1, 0.01], folders: ["/demo", "/other"], current: 1) == 1)
        #expect(choose([-0.1, 0.01], folders: ["/demo", "/other"]) == 1)
        #expect(choose([-0.1, 0.01], folders: ["/demo", "/demo"]) == 1)
        #expect(choose([-0.1, 0.01], folders: ["/other", "/other"]) == 1)
        #expect(choose([-0.3, -0.1], folders: ["/demo", "/demo"]) == 2)
        #expect(choose([-0.3, -0.1], folders: ["/demo", "/demo"], current: 1) == 1)
        // The user goes on typing in the right one.
        #expect(choose([0.2, -5], folders: ["/demo", "/demo"]) == 1)
        #expect(choose([0.2, -0.1], folders: ["/demo", "/other"], current: 1) == 1)
        // The conversation was resumed in another terminal.
        #expect(choose([-5, -0.1], folders: ["/demo", "/demo"], current: 1) == 2)
    }

    @Test("looks up real processes")
    func liveLookup() throws {
        // The way Codex starts the server. The shell has to stay around, hence the second command.
        let server = Process()
        server.executableURL = URL(filePath: "/bin/sh")
        server.arguments = ["-c", "sleep 60; true", "codex", "app-server", "--listen", "unix://"]
        try server.run()
        let other = try sleeper()
        defer { [server, other].forEach { kill($0.processIdentifier, SIGKILL) } }
        #expect(CodexTerminals.live.isServer(server.processIdentifier))
        #expect(!CodexTerminals.live.isServer(other.processIdentifier))
        #expect(!CodexTerminals.live.isServer(-1))
        #expect(CodexTerminals.live.open().allSatisfy { $0.tty.hasPrefix("/dev/tty") })
    }

    // MARK: - Drift and transcript

    @Test("drift is reported once for each kind, without values, and does not stop anything")
    func drift() async {
        let provider = provider()
        func ingest(_ name: String, _ payload: String) async {
            await provider.ingest(RawHookEnvelope(agent: .codex, eventName: name, capturedAt: .now, payloadJSON: payload, context: nil))
        }
        for _ in 1...2 {
            await ingest("BrandNew", "{}")
            await ingest("Stop", "not JSON: secret")
            await ingest("Stop", #"{"id":"secret"}"#)
            await ingest("PostModelRequest", #"{"session_id":"s","transcript_path":"/x","kind":"secret","status":"secret"}"#)
            await ingest("UserPromptSubmit", #"{"session_id":"s"}"#)
        }
        await ingest("Stop", #"{"session_id":"s","transcript_path":"/x"}"#)
        var events: [String] = []
        for await event in await provider.driftEvents() {
            events.append("\(event.eventName): \(event.detail)")
            if events.count == 8 { break }
        }
        #expect(events == [
            "BrandNew: Unknown event", "Stop: Payload is not a JSON object", "Stop: Missing session_id",
            "PostModelRequest: Unknown kind", "PostModelRequest: Unknown status",
            "UserPromptSubmit: Missing transcript_path", "UserPromptSubmit: Missing prompt",
            "Stop: Missing last_assistant_message",
        ])
        #expect(await provider.firstCards { $0.first?.phase == .done } != nil)
    }

    @Test("a turn that LiteIsland joins halfway is completed from the transcript, and so is who approves")
    func joinedHalfway() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("""
        {"type":"turn_context","payload":{"turn_id":"t","approvals_reviewer":"auto_review"}}
        {"type":"event_msg","payload":{"turn_id":"t","item":{"type":"UserMessage","content":[{"type":"text","text":"Fix it"}]}}}
        {"type":"event_msg","payload":{"turn_id":"t","item":{"type":"AgentMessage","content":[{"type":"Text","text":"Looking."}]}}}
        """.utf8).write(to: file)
        let provider = provider()
        await send(.permission, ["transcript_path": file.path(percentEncoded: false)], to: provider)
        let card = await provider.firstCards { $0.first?.exchange.prompt != nil }?.first
        #expect(card?.exchange == SessionExchange(prompt: "Fix it", replySummary: "Looking."))
        #expect(card?.phase == .thinking)
    }

    @Test("a subagent's own transcript tells who approves in an unknown conversation, and nothing else", arguments: [
        ("auto_review", SessionPhase.done), ("user", .waiting),
    ])
    func subagentReviewer(reviewer: String, phase: SessionPhase) async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("""
        {"type":"turn_context","payload":{"turn_id":"t","approvals_reviewer":"\(reviewer)"}}
        {"type":"event_msg","payload":{"turn_id":"t","item":{"type":"UserMessage","content":[{"type":"text","text":"Task"}]}}}
        {"type":"event_msg","payload":{"turn_id":"t","item":{"type":"AgentMessage","content":[{"type":"Text","text":"Working."}]}}}
        """.utf8).write(to: file)
        let provider = provider()
        await send(.permission, ["agent_id": "a", "transcript_path": file.path(percentEncoded: false)], to: provider)
        // Until it is read, the user is asked. A real question stays open.
        if phase == .waiting { try await Task.sleep(for: .milliseconds(100)) }
        let card = await provider.firstCards { $0.first?.phase == phase }?.first
        #expect(card?.phase == phase)
        #expect(card?.exchange == SessionExchange())
        #expect(card?.modelLabel == nil)
    }
}
