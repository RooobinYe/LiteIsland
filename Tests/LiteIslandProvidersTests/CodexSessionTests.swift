import Foundation
import LiteIslandCore
import LiteIslandTransport
@testable import LiteIslandProviders
import Testing

/// The fixtures were recorded from Codex CLI 0.177.4 and from the engine of Codex Desktop, version
/// 0.180.0-alpha.5.1, both working with a local stand-in for the model.
@Suite("Codex session")
struct CodexSessionTests {
    /// Every phase each session goes through, with nil once it is gone. Time passes as recorded.
    private func phases(replaying fixture: String) throws -> [String: [SessionPhase?]] {
        var sessions: [String: CodexSession] = [:], phases: [String: [SessionPhase?]] = [:], now = Date.distantPast
        func settle(until date: Date) {
            for (id, session) in sessions {
                guard let patience = session.patience(silenceLimit: .seconds(1800)),
                      date.timeIntervalSince(now) > patience / .seconds(1)
                else { continue }
                sessions[id]?.settle(at: date)
                note(id)
            }
            now = date
        }
        func note(_ id: String) {
            if phases[id]?.last != .some(sessions[id]?.phase) { phases[id, default: []].append(sessions[id]?.phase) }
        }
        for event in try events(of: fixture) {
            settle(until: event.date)
            if event.hook == .sessionEnd {
                sessions[event.sessionID] = nil
            } else if sessions[event.sessionID] == nil {
                sessions[event.sessionID] = CodexSession(startingWith: event)
            } else {
                sessions[event.sessionID]?.apply(event)
            }
            note(event.sessionID)
        }
        settle(until: now + 60)
        return phases
    }

    /// Fails on any drift, and leaves out what Codex does on its own.
    private func events(of fixture: String) throws -> [CodexEvent] {
        try recording(fixture, of: .codex).compactMap { CodexEvent($0) { Issue.record("Drift: \($0)") } }
    }

    @Test("recorded turns", arguments: [
        ("permission-allowed", [.thinking, .waiting, .thinking, .done, nil]),
        ("permission-denied", [.thinking, .waiting, .thinking, .done, nil]),
        ("permission-cancelled", [.thinking, .waiting, .done, nil]),
        // The review runs under the ID of the session, but in a thread of its own.
        ("question-then-review", [.thinking, .waiting, .thinking, .done, nil]),
        // The first failure is followed by another attempt, and the process ends right after the second.
        ("api-error-after-retry", [.thinking, nil]),
        // Compacting a session is no turn.
        ("compacted", [.thinking, .done, nil]),
        // One turn follows right after the other, except for a pause after the first.
        ("desktop-goal", [.thinking, .done, .thinking, .done]),
        // The subagent works on after the first turn. The process ends right after the second.
        ("subagent", [.thinking, .done, .thinking, nil]),
        ("subagent-permission", [.thinking, .waiting, .done, nil]),
        ("desktop-resumed", [.thinking, nil, .thinking, .done]),
        // A turn each: done, failed, cancelled approval, approved, interrupted, steered. The next prompt
        // came before the failure counted.
        ("terminal-turns", [
            .thinking, .done, .thinking, .waiting, .done, .thinking, .waiting, .thinking, .done,
            .thinking, .done, .thinking, .done, nil,
        ]),
    ] as [(String, [SessionPhase?])])
    func recorded(fixture: String, expected: [SessionPhase?]) throws {
        let phases = try phases(replaying: fixture)
        #expect(phases.count == 1)
        #expect(phases.values.first == expected)
    }

    @Test("a process that serves several conversations gets a card for each")
    func severalThreads() throws {
        let phases = try phases(replaying: "desktop-two-threads")
        #expect(phases.count == 2)
        #expect(phases.values.allSatisfy { $0 == [.thinking, .done, nil] || $0 == [.thinking, nil] })
    }

    @Test("a conversation that Codex Desktop does not save gets no card, but one in a terminal does")
    func unsaved() throws {
        #expect(try events(of: "desktop-unsaved").isEmpty)
        #expect(try event(.prompt, ["transcript_path": NSNull()], context: HookContext(tty: "/dev/ttys001")) != nil)
    }

    @Test("threads that Codex runs under a session's ID are left out, but not its subagents")
    func internalThreads() throws {
        let own = "00000000-0000-4000-8000-000000000001", other = "00000000-0000-4000-8000-000000000002"
        let path = "/sessions/rollout-2026-12-25T10-00-00-\(other).jsonl"
        #expect(try event(.request, ["session_id": own, "thread_id": other]) == nil)
        #expect(try event(.prompt, ["session_id": own, "transcript_path": path]) == nil)
        #expect(try event(.prompt, ["session_id": own, "transcript_path": path, "agent_id": other]) != nil)
        #expect(try event(.prompt, ["session_id": other, "transcript_path": path]) != nil)
    }

    @Test("a card shows the project and the model, and links to the thread in Codex Desktop")
    func desktopCard() throws {
        let events = try events(of: "desktop-resumed")
        let card = try #require(CodexSession(startingWith: events[0])).card
        #expect(card.id == "codex-\(events[0].sessionID)")
        #expect(card.title == "demo")
        #expect(card.modelLabel == "gpt-mock")
        #expect(card.exchange.prompt == "MOCK SAY A1")
        #expect(card.focusTarget == .desktopApp(
            bundleIdentifier: "com.openai.codex", deepLink: DeepLink(prefix: "codex://threads/", id: events[0].sessionID)
        ))
    }

    @Test("an unknown conversation does not start with the work of its subagent")
    func joinedDuringSubagent() throws {
        let events = try events(of: "subagent")
        let first = try #require(events.firstIndex { $0.hook == .stop }) + 1
        #expect(events[first].subagentID != nil)
        for event in events[first...].prefix(while: { $0.subagentID != nil }) {
            #expect(CodexSession(startingWith: event) == nil)
        }
        #expect(try #require(CodexSession(startingWith: events[first + 2])).card.exchange.prompt == "MOCK SAY after")
    }

    @Test("a subagent of an unknown conversation brings a card while it waits for the user")
    func joinedDuringSubagentQuestion() throws {
        let events = try events(of: "subagent-permission")
        let first = try #require(events.firstIndex { $0.hook == .permission })
        #expect(events[first].subagentID != nil)
        var session = try #require(CodexSession(startingWith: events[first]))
        #expect(session.phase == .waiting)
        // Nobody knows yet whether the main conversation is at work.
        session.apply(try #require(events[first...].first { $0.subagentID != nil && $0.hook == .request }))
        #expect(session.phase == .done && session.card.finishedAt == nil)
        session.apply(try #require(events[first...].first { $0.subagentID == nil && $0.hook == .request }))
        #expect(session.phase == .thinking)
        #expect(try self.session(after: event(.question, ["agent_id": "a"])).phase == .waiting)
    }

    // MARK: - Ends of a turn

    @Test("a turn counts as finished shortly after Stop, with the time of the Stop")
    func finished() throws {
        var session = try session(after: event(.prompt, at: 1), event(.stop, at: 2))
        #expect(session.phase == .thinking)
        #expect(session.patience(silenceLimit: .seconds(9)) == .milliseconds(200))
        session.settle(at: Date(timeIntervalSince1970: 3))
        #expect(session.phase == .done)
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 2))
        #expect(session.patience(silenceLimit: .seconds(9)) == nil)
    }

    @Test("a late or repeated Stop fills in the reply, but does not finish the turn again", arguments: [
        (.stop, Date(timeIntervalSince1970: 2)), (.interrupt, nil),
    ] as [(CodexHook, Date?)])
    func lateStop(end: CodexHook, finishedAt: Date?) throws {
        var session = try session(after: event(.prompt, at: 1), event(end, ["last_assistant_message": "A"], at: 2))
        session.settle(at: Date(timeIntervalSince1970: 3))
        #expect(session.phase == .done)
        session.apply(try #require(try event(.stop, ["last_assistant_message": "B"], at: 4)))
        #expect(session.patience(silenceLimit: .seconds(9)) == nil)
        session.settle(at: Date(timeIntervalSince1970: 5))
        #expect(session.phase == .done)
        #expect(session.card.finishedAt == finishedAt)
        #expect(session.card.exchange.replySummary == "B")
    }

    @Test("the next turn of a goal keeps the session working, although it has no prompt")
    func goal() throws {
        let session = try session(
            after: event(.prompt, at: 1), event(.stop, at: 2), event(.request, ["turn_id": "next"], at: 3)
        )
        #expect(session.patience(silenceLimit: .seconds(9)) == .seconds(9))
        #expect(session.card.finishedAt == nil)
    }

    @Test("late events of a turn that another one has replaced change nothing", arguments: [
        .prompt, .request, .response, .permission, .question, .stop, .interrupt,
    ] as [CodexHook])
    func replacedTurn(hook: CodexHook) throws {
        var session = try session(
            after: event(.prompt, ["turn_id": "1"], at: 1), event(.interrupt, ["turn_id": "1"], at: 2),
            event(.prompt, ["turn_id": "2", "prompt": "Second"], at: 3)
        )
        let before = session.card
        let late = ["turn_id": "1", "model": "gpt-old", "status": "failed", "error": "Old", "transcript_path": "/old"]
        session.apply(try #require(try event(hook, late, at: 4)))
        #expect(session.card == before)
        #expect(session.turnID == "2")
        #expect(session.transcriptPath == "/nowhere")
        #expect(session.patience(silenceLimit: .seconds(9)) == .seconds(9))
    }

    @Test("a late request does not revive an interrupted turn, but one after Stop continues it")
    func requestAfterEnd() throws {
        #expect(try session(after: event(.prompt), event(.interrupt), event(.request)).phase == .done)
        // Another app's Stop hook can send the agent back to work, in the same turn.
        let session = try session(after: event(.prompt), event(.stop), event(.request))
        #expect(session.phase == .thinking)
        #expect(session.patience(silenceLimit: .seconds(9)) == .seconds(9))
    }

    @Test("compacting an idle session does not take the place of its last turn")
    func compactionTurn() throws {
        var session = try session(after: event(.prompt, at: 1), event(.stop, at: 2))
        session.settle(at: Date(timeIntervalSince1970: 3))
        let compaction = ["turn_id": "c", "kind": "foreground_compaction", "status": "failed"]
        session.apply(try #require(try event(.request, compaction, at: 4)))
        session.apply(try #require(try event(.response, compaction, at: 5)))
        session.apply(try #require(try event(.stop, ["last_assistant_message": "Late"], at: 6)))
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 2))
        #expect(session.card.exchange.replySummary == "Late")
        #expect(session.patience(silenceLimit: .seconds(9)) == nil)
    }

    @Test("a failed request ends the turn unless Codex tries again")
    func failedRequest() throws {
        let failure = ["status": "failed", "error": #"{"error":{"message":"Model not found"}}"#]
        var session = try session(after: event(.prompt, at: 1), event(.response, failure, at: 2))
        #expect(session.phase == .thinking)
        session.apply(try #require(try event(.request, at: 3)))
        #expect(session.patience(silenceLimit: .seconds(1800)) == .seconds(1800))
        session.apply(try #require(try event(.response, failure, at: 4)))
        session.settle(at: Date(timeIntervalSince1970: 14))
        #expect(session.phase == .error)
        #expect(session.card.exchange.replySummary == "Model not found")
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 4))
        // A server can ask Codex to wait longer than that.
        session.apply(try #require(try event(.request, at: 30)))
        #expect(session.phase == .thinking)
        #expect(session.card.finishedAt == nil)
    }

    @Test("a turn that has gone silent ends without counting as finished")
    func silence() throws {
        var session = try session(after: event(.prompt, at: 1))
        session.settle(at: Date(timeIntervalSince1970: 2))
        #expect(session.phase == .done)
        #expect(session.card.finishedAt == nil)
    }

    // MARK: - Waiting

    @Test("the approval of one subagent does not hide that another one is waiting")
    func parallelQuestions() throws {
        var session = try session(
            after: event(.prompt), event(.permission, ["agent_id": "a"]), event(.permission, ["agent_id": "b"]),
            event(.request, ["agent_id": "a"])
        )
        #expect(session.phase == .waiting)
        session.apply(try #require(try event(.request, ["agent_id": "b"])))
        #expect(session.phase == .thinking)
    }

    @Test("an approval that a model decides on does not wait for the user, but a question does")
    func automaticApproval() throws {
        var session = try session(after: event(.prompt), event(.permission))
        #expect(session.phase == .waiting)
        session.enrich(with: .init(approvesAutomatically: true), at: .now)
        #expect(session.phase == .thinking)
        session.apply(try #require(try event(.question)))
        #expect(session.phase == .waiting)
        session.apply(try #require(try event(.request)))
        session.enrich(with: .init(approvesAutomatically: false), at: .now)
        session.apply(try #require(try event(.permission)))
        #expect(session.phase == .waiting)
    }

    @Test("the next turn asks the user again until the transcript says otherwise")
    func approvalOfNextTurn() throws {
        var session = try session(after: event(.prompt, ["turn_id": "1"]))
        session.enrich(with: .init(approvesAutomatically: true), at: .now)
        session.apply(try #require(try event(.permission, ["turn_id": "1"])))
        // Codex has not written anything about it for a while.
        session.enrich(with: .init(), at: .now)
        #expect(session.phase == .thinking)
        session.apply(try #require(try event(.prompt, ["turn_id": "2"])))
        session.apply(try #require(try event(.permission, ["turn_id": "2"])))
        session.enrich(with: .init(), at: .now)
        #expect(session.phase == .waiting)
        session.enrich(with: .init(approvesAutomatically: true), at: .now)
        #expect(session.phase == .thinking)
    }

    @Test("work of a leftover subagent does not revive a finished turn, nor change its model")
    func subagentAfterStop() throws {
        var session = try session(after: event(.prompt), event(.stop))
        session.settle(at: .now)
        session.apply(try #require(try event(.request, ["agent_id": "a", "model": "gpt-other"])))
        #expect(session.phase == .done)
        #expect(session.card.modelLabel == "gpt-mock")
    }

    @Test("a card keeps its place while its agent works")
    func stableOrder() throws {
        let session = try session(after: event(.prompt, at: 1), event(.request, at: 2), event(.response, at: 3))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 1))
    }

    // MARK: - Text

    @Test("typed text", arguments: [
        ("Fix  the\nbug", "Fix the bug"),
        ("# Files mentioned by the user:\n\n## a.png: /a.png\n\n## My request:\nFix it", "Fix it"),
        ("# Files mentioned by the user:\n\n## a.png: /a.png\n\n## My request for Codex:\nFix it", "Fix it"),
        ("<response-annotations>x</response-annotations>\n## My request:\nFix it", "Fix it"),
        ("Explain\n## My request:\nto me", "Explain ## My request: to me"),
        ("# Title", "# Title"),
        ("  ", nil),
    ] as [(String, String?)])
    func typedText(prompt: String, expected: String?) {
        #expect(CodexText.typedText(in: prompt) == expected)
    }

    @Test("a reply keeps its text, but no instructions to Codex Desktop", arguments: [
        ("Done.\n\n::git-commit{cwd=\"/repo\"}", "Done."),
        ("See :codex-file-citation{path=\"a.swift\"} there", "See  there"),
        ("Use `a::b{c}` and std::map", "Use `a::b{c}` and std::map"),
        ("::git-stage{cwd=\"/repo\"}", nil),
    ] as [(String, String?)])
    func reply(text: String, expected: String?) {
        #expect(CodexText.reply(in: text) == expected)
    }

    private func session(after events: CodexEvent?...) throws -> CodexSession {
        let events = try events.map { try #require($0) }
        var session = try #require(CodexSession(startingWith: events[0]))
        events.dropFirst().forEach { session.apply($0) }
        return session
    }

    private func event(
        _ hook: CodexHook, _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
    ) throws -> CodexEvent? {
        CodexEvent(codexEnvelope(hook, fields, context: context, at: seconds)) { Issue.record("Drift: \($0)") }
    }
}

func codexEnvelope(
    _ hook: CodexHook, _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
) -> RawHookEnvelope {
    let complete: [String: Any] = [
        "session_id": "s", "turn_id": "t", "transcript_path": "/nowhere", "model": "gpt-mock", "prompt": "Hi",
        "kind": "sampling", "status": "completed", "last_assistant_message": "Bye",
    ]
    return envelope(.codex, hook.rawValue, complete.merging(fields) { $1 }, context: context, at: seconds)
}
