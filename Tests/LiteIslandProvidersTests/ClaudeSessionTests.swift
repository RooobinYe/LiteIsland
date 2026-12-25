import Foundation
import LiteIslandCore
import LiteIslandTransport
@testable import LiteIslandProviders
import Testing

/// The fixtures were recorded from the engine of Claude Desktop, version 2.1.358.
@Suite("Claude session")
struct ClaudeSessionTests {
    /// Every phase the only session goes through, with nil once it is gone.
    private func phases(replaying fixture: String) throws -> [SessionPhase?] {
        var session: ClaudeSession?
        var phases: [SessionPhase?] = []
        for event in try events(of: fixture) {
            if event.hook == .sessionEnd {
                session = nil
            } else if session == nil {
                session = ClaudeSession(startingWith: event)
            } else {
                session?.apply(event)
            }
            if phases.isEmpty || phases[phases.count - 1] != session?.phase { phases.append(session?.phase) }
        }
        return phases
    }

    private func events(of fixture: String) throws -> [ClaudeEvent] {
        let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "jsonl", subdirectory: "Fixtures"))
        return try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).map { line in
            try #require(ClaudeEvent(HookWire.decode(Data(line))) { Issue.record("Drift: \($0)") })
        }
    }

    @Test("recorded turns", arguments: [
        ("turn-then-api-error", [nil, .thinking, .done, .thinking, .error, nil]),
        ("interrupted", [nil, .thinking, .done, .thinking, .done, nil]),
        ("permission-allowed", [nil, .thinking, .waiting, .thinking, .done, nil]),
        ("permission-denied", [nil, .thinking, .waiting, .thinking, .done, nil]),
        ("question", [nil, .thinking, .waiting, .thinking, .done, nil]),
        // The second turn reports that the shell has finished.
        ("background-shell", [nil, .thinking, .done, .thinking, .done, nil]),
        ("background-subagent", [nil, .thinking, .done, nil]),
        // Compacting starts the session anew without any activity, and so does /clear.
        ("compact-then-clear", [nil, .thinking, .done, nil]),
    ] as [(String, [SessionPhase?])])
    func recorded(fixture: String, expected: [SessionPhase?]) throws {
        let phases = try phases(replaying: fixture)
        #expect(phases == expected)
    }

    @Test("a finished background task keeps the prompt that the user typed")
    func backgroundTaskPrompt() throws {
        let events = try events(of: "background-shell").filter { $0.hook != .sessionStart && $0.hook != .sessionEnd }
        var session = try #require(ClaudeSession(startingWith: events[0]))
        events.dropFirst().forEach { session.apply($0) }
        #expect(session.card.exchange.prompt?.hasPrefix("MOCK TOOL") == true)
        #expect(session.card.exchange.replySummary == "Finished: **ok**.")
    }

    @Test("a card shows the project, the model, and links to the conversation in Claude Desktop")
    func card() throws {
        let events = try events(of: "turn-then-api-error")
        var session = try #require(ClaudeSession(startingWith: events[1]))
        session.apply(events[2])
        #expect(session.card.title == "demo")
        #expect(session.card.modelLabel == "haiku-5.5")
        #expect(session.card.focusTarget == .desktopApp(
            bundleIdentifier: "com.anthropic.claudefordesktop",
            deepLink: DeepLink(
                prefix: "claude://code/continue?session=", id: "local_11111111-2222-3333-4444-555555555555"
            )
        ))
    }

    @Test("a session in a terminal leads to its tab, even one opened inside of Claude Desktop's environment")
    func terminal() throws {
        let event = try event(.prompt, context: HookContext(
            bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001",
            environment: [ClaudeEvent.hostSessionVariable: "local_1"]
        ))
        #expect(event.focusTarget == .terminal(bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001"))
    }

    @Test("a malformed host session ID still leads to the app")
    func malformedHostSession() throws {
        let event = try event(.prompt, context: HookContext(
            bundleIdentifier: "com.anthropic.claudefordesktop",
            environment: [ClaudeEvent.hostSessionVariable: "local_1&evil=1"]
        ))
        #expect(event.focusTarget == .desktopApp(bundleIdentifier: "com.anthropic.claudefordesktop"))
    }

    @Test("the approval of one subagent does not hide that another one is waiting")
    func parallelQuestions() throws {
        var session = try #require(ClaudeSession(startingWith: event(.prompt)))
        session.apply(try event(.permission, ["agent_id": "a"]))
        session.apply(try event(.permission, ["agent_id": "b"]))
        session.apply(try event(.toolBatch, ["agent_id": "a"]))
        #expect(session.phase == .waiting)
        session.apply(try event(.toolBatch, ["agent_id": "b"]))
        #expect(session.phase == .thinking)
    }

    @Test("tools of a leftover subagent do not revive a finished turn, nor change its model")
    func subagentAfterStop() throws {
        var session = try #require(ClaudeSession(startingWith: event(.stop, ["model": "claude-opus-5-6"])))
        session.apply(try event(.toolBatch, ["agent_id": "a", "model": "claude-haiku-5-5"]))
        #expect(session.phase == .done)
        #expect(session.card.modelLabel == "opus-5.6")
    }

    @Test("a turn goes on while work in the background will report back", arguments: [
        ("subagent", "running", .thinking), ("workflow", "running", .thinking),
        ("subagent", "completed", .done), ("shell", "running", .done), ("brand-new", "running", .done),
    ] as [(String, String, SessionPhase)])
    func backgroundWork(type: String, status: String, phase: SessionPhase) throws {
        let stop = try event(.stop, ["background_tasks": [["type": type, "status": status]]])
        #expect(ClaudeSession(startingWith: stop)?.phase == phase)
    }

    private static let shellOutput = ["prompt": "<bash-input>make</bash-input><bash-stdout>ok</bash-stdout>", "prompt_id": "q"]

    @Test("the output of a shell command leaves a finished card alone")
    func shellOutput() throws {
        var session = try #require(ClaudeSession(startingWith: event(.prompt, at: 1)))
        session.apply(try event(.stop, ["last_assistant_message": "Hello"], at: 2))
        let card = session.card
        session.apply(try event(.prompt, Self.shellOutput, at: 3))
        #expect(session.card == card)
        session.apply(try event(.stop, ["last_assistant_message": "Noted"], at: 4))
        #expect(session.card == card)
        session.apply(try event(.prompt, ["prompt": "Next"], at: 5))
        #expect(session.phase == .thinking)
        #expect(session.card.exchange == SessionExchange(prompt: "Next"))
    }

    @Test("a shell command shows once Claude acts upon it, even in a new session")
    func shellOutputWithWork() throws {
        var session = try #require(ClaudeSession(startingWith: event(.prompt, Self.shellOutput, at: 1)))
        #expect(session.isHidden)
        session.apply(try event(.toolBatch, at: 2))
        #expect(!session.isHidden)
        #expect(session.phase == .thinking)
        #expect(session.card.exchange.prompt == "! make")
        session.apply(try event(.stop, at: 3))
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 3))
    }

    @Test("only a turn that ended by itself counts as finished", arguments: [
        (.stop, true), (.failure, true), (.interrupt, false),
    ] as [(ClaudeHook, Bool)])
    func finished(hook: ClaudeHook, counts: Bool) throws {
        var session = try #require(ClaudeSession(startingWith: event(.prompt, at: 1)))
        session.apply(try event(.stop, at: 2))
        session.apply(try event(.prompt, at: 3))
        #expect(session.card.finishedAt == nil)
        session.apply(try event(hook, at: 4))
        #expect(session.card.finishedAt == (counts ? Date(timeIntervalSince1970: 4) : nil))
    }

    @Test("a card keeps its place while its agent works")
    func stableOrder() throws {
        var session = try #require(ClaudeSession(startingWith: event(.prompt, at: 1)))
        session.apply(try event(.toolBatch, at: 2))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 1))
        session.apply(try event(.stop, at: 3))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 3))
    }

    @Test("model labels", arguments: [
        ("claude-opus-5-6", "opus-5.6"), ("claude-opus-5-6[1m]", "opus-5.6"), ("claude-sonnet-5", "sonnet-5"),
        ("claude-haiku-4-5-20251001", "haiku-4.5"), ("some/other-model", "some/other-model"),
    ])
    func modelLabel(model: String, label: String) {
        #expect(ClaudeSession.label(forModel: model) == label)
    }

    @Test("project names", arguments: [
        ("/Users/me/api gateway", "api gateway"),
        ("/Users/me/api/.claude/worktrees/fix-1", "api"),
        ("/Users/me/Library/Application Support/Claude/scratch-workspaces/a/b/scratch-1", "Scratch"),
        ("/", "Claude"),
    ])
    func projectName(path: String, title: String) throws {
        let event = try event(.prompt, context: HookContext(environment: [ClaudeEvent.projectVariable: path]))
        #expect(ClaudeSession(startingWith: event)?.card.title == title)
    }

    @Test("typed text", arguments: [
        ("Fix  the\nbug", "Fix the bug"),
        ("<system-reminder>\nWorktree\n</system-reminder>\n\nFix it", "Fix it"),
        ("<task-notification>\n<task-id>1</task-id>\n</task-notification>", nil),
        ("<agent-message from=\"a\">Done</agent-message>", nil),
        ("Look: <pasted_content id=\"1\">log</pasted_content>", "Look: log"),
        ("<bash-input>swift test</bash-input><bash-stdout>ok</bash-stdout>", "! swift test"),
        ("<div>Center this</div>", "<div>Center this</div>"),
        ("<never-closed> tag", "<never-closed> tag"),
        ("  ", nil),
    ] as [(String, String?)])
    func typedText(prompt: String, expected: String?) {
        #expect(ClaudePrompt.typedText(in: prompt) == expected)
    }
}

func envelope(
    _ name: String, payload: String, context: HookContext? = nil, at seconds: TimeInterval = 0
) -> RawHookEnvelope {
    RawHookEnvelope(
        agent: .claude, eventName: name, capturedAt: Date(timeIntervalSince1970: seconds),
        payloadJSON: payload, context: context
    )
}

func payload(_ fields: [String: Any] = [:]) -> String {
    let complete: [String: Any] = [
        "session_id": "s", "prompt_id": "p", "transcript_path": "/nowhere", "prompt": "Hi", "background_tasks": [Any](),
    ]
    let data = try? JSONSerialization.data(withJSONObject: complete.merging(fields) { $1 })
    return String(decoding: data ?? Data(), as: UTF8.self)
}

private func event(
    _ hook: ClaudeHook, _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
) throws -> ClaudeEvent {
    try #require(ClaudeEvent(envelope(hook.rawValue, payload: payload(fields), context: context, at: seconds)) { _ in })
}
