import Foundation
import LiteIslandCore
import LiteIslandTransport
@testable import LiteIslandProviders
import Testing

/// The fixtures were recorded from the engine of Antigravity 2.43.1, with a mock model. Only the
/// bundle identifier was added, because that engine ran without the app around it.
@Suite("Antigravity session")
struct AntigravitySessionTests {
    private func cards(replaying fixture: String) throws -> [SessionCard] {
        let url = try #require(Bundle.module.url(
            forResource: fixture, withExtension: "jsonl", subdirectory: "Fixtures/Antigravity"
        ))
        let events = try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).map { line in
            try #require(AntigravityEvent(HookWire.decode(Data(line))) { Issue.record("Drift: \($0)") })
        }.filter { $0.rootConversationID == nil }
        var session = try #require(AntigravitySession(startingWith: events[0]))
        return [session.card] + events.dropFirst().map {
            session.apply($0)
            return session.card
        }
    }

    @Test("recorded turns", arguments: [
        ("turn-with-tools", [.thinking, .thinking, .thinking, .done]),
        ("long-reasoning", [.thinking, .done]),
        // Nothing tells that Antigravity waited for the approval.
        ("approved-command", [.thinking, .thinking, .done]),
        // Both wake the agent up again after it stopped.
        ("background-command", [.thinking, .thinking, .thinking, .thinking, .done]),
        ("subagent", [.thinking, .thinking, .thinking, .thinking, .done]),
        // The agent does not wait for its server, and gets another turn once that has ended.
        ("background-server", [.thinking, .thinking, .done, .thinking, .done]),
        ("turn-then-error", [.thinking, .done, .thinking, .error]),
        // The interruption fires no hook.
        ("interrupted-then-prompt", [.thinking, .thinking, .done]),
        ("prompt-while-working", [.thinking, .thinking, .done]),
        // The image starts a command in the background, which wakes the agent up again.
        ("image-prompt", [.thinking, .done, .thinking, .thinking, .thinking, .thinking, .done]),
        ("image-while-working", [.thinking, .thinking, .done]),
    ] as [(String, [SessionPhase])])
    func recorded(fixture: String, phases: [SessionPhase]) throws {
        let cards = try cards(replaying: fixture)
        #expect(cards.map(\.phase) == phases)
        // Only the end of the whole turn opens the island.
        #expect(cards.map { $0.finishedAt != nil } == phases.map { !$0.isActive })
    }

    @Test("a card shows the project, the model, and leads to the app")
    func card() throws {
        let card = try #require(cards(replaying: "turn-with-tools").last)
        #expect(card.id == "antigravity-00000000-0000-4000-8000-000000000001")
        #expect(card.title == "demo")
        #expect(card.modelLabel == "gemini-3.8-flash")
        #expect(card.exchange.prompt == "Please do the tool task.")
        #expect(card.focusTarget == .desktopApp(bundleIdentifier: "com.google.antigravity"))
    }

    @Test("the error of a failed turn stands in for its reply")
    func failure() throws {
        let card = try #require(cards(replaying: "turn-then-error").last)
        #expect(card.exchange == SessionExchange(
            prompt: "Try this", replySummary: "generating and executing: INVALID_ARGUMENT (code 400): Mock failure"
        ))
        var session = try #require(AntigravitySession(startingWith: stop(["terminationReason": "ERROR", "error": "Quota"])))
        session.enrich(with: .init(reply: "Let me see.", coversTurn: true))
        #expect(session.card.exchange.replySummary == "Quota")
    }

    @Test("a prompt sent while the agent works replaces the one before")
    func promptWhileWorking() throws {
        #expect(try cards(replaying: "prompt-while-working").map(\.exchange.prompt) == [
            "Please do the slow task.", "Please do the slow task.", "And another thing",
        ])
    }

    @Test("an image alone replaces the prompt before, but a turn that Antigravity starts does not", arguments: [
        ("image-prompt", 2), ("image-while-working", 2), ("background-server", 5), ("background-command", 5),
    ])
    func promptWithoutText(fixture: String, withPrompt count: Int) throws {
        let prompts = try cards(replaying: fixture).map(\.exchange.prompt)
        #expect(prompts.prefix(count).allSatisfy { $0 != nil && $0 == prompts[0] })
        #expect(prompts.dropFirst(count).allSatisfy { $0 == nil })
    }

    @Test("a transcript without the new prompt brings nothing back", arguments: [
        ("Old", ""), ("Old", "New"), ("", "New"),
    ])
    func lateTranscript(old: String, new: String) throws {
        let stale = AntigravityTranscript.Excerpt(prompt: old.isEmpty ? nil : old, reply: "Old reply", coversTurn: true)
        let prompt = new.isEmpty ? nil : new
        var session = try #require(AntigravitySession(startingWith: invocation(["lastUserInput": old])))
        session.enrich(with: stale)
        session.apply(try stop(["lastUserInput": old]))
        session.apply(try invocation(["lastUserInput": new]))
        session.enrich(with: stale)
        #expect(session.card.exchange == SessionExchange(prompt: prompt))
        session.enrich(with: .init(prompt: prompt, reply: "New reply", coversTurn: true))
        #expect(session.card.exchange == SessionExchange(prompt: prompt, replySummary: "New reply"))
    }

    @Test("an older prompt never stands in for an image, even in a conversation that LiteIsland joins halfway")
    func imageFirst() throws {
        var session = try #require(AntigravitySession(startingWith: invocation(["lastUserInput": ""])))
        session.enrich(with: .init(prompt: "Old", coversTurn: true))
        #expect(session.card.exchange == SessionExchange())
    }

    @Test("the transcript fills in a prompt that the hooks do not tell")
    func missingInput() throws {
        var session = try #require(AntigravitySession(startingWith: invocation(["lastUserInput": NSNull()])))
        session.enrich(with: .init(prompt: "Hi", reply: "Text", coversTurn: true))
        #expect(session.card.exchange == SessionExchange(prompt: "Hi", replySummary: "Text"))
    }

    @Test("a conversation in a terminal leads to its tab")
    func terminal() throws {
        let event = try invocation(context: HookContext(bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001"))
        #expect(event.focusTarget == .terminal(bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001"))
    }

    @Test("only a turn that ended by itself counts as finished", arguments: [
        (["terminationReason": "NO_TOOL_CALL"], .done, true),
        (["terminationReason": "MAX_INVOCATIONS"], .done, true),
        (["terminationReason": "ERROR"], .error, true),
        (["terminationReason": "ERROR", "fullyIdle": false], .error, true),
        (["terminationReason": "USER_CANCELED"], .done, false),
        (["terminationReason": "USER_CANCELED", "fullyIdle": false], .done, false),
        (["terminationReason": "NO_TOOL_CALL", "fullyIdle": false], .thinking, false),
    ] as [([String: any Sendable], SessionPhase, Bool)])
    func ends(fields: [String: any Sendable], phase: SessionPhase, counts: Bool) throws {
        var session = try #require(AntigravitySession(startingWith: invocation(at: 1)))
        session.apply(try stop(fields, at: 2))
        #expect(session.phase == phase)
        #expect(session.card.finishedAt == (counts ? Date(timeIntervalSince1970: 2) : nil))
    }

    @Test("another stop does not end a turn once more", arguments: [
        ("NO_TOOL_CALL", 2), ("ERROR", 2), ("USER_CANCELED", nil),
    ] as [(String, TimeInterval?)])
    func lateStop(reason: String, finishedAt: TimeInterval?) throws {
        var session = try #require(AntigravitySession(startingWith: invocation(at: 1)))
        session.apply(try stop(["terminationReason": reason], at: 2))
        let card = session.card
        session.apply(try stop(at: 3))
        session.apply(try stop(["fullyIdle": false], at: 4))
        #expect(session.card == card)
        #expect(card.finishedAt == finishedAt.map(Date.init(timeIntervalSince1970:)))
    }

    @Test("a turn that seemed lost can still finish")
    func silentTurn() throws {
        var session = try #require(AntigravitySession(startingWith: invocation(at: 1)))
        session.settle(at: Date(timeIntervalSince1970: 2))
        #expect(session.phase == .done)
        #expect(session.card.finishedAt == nil)
        session.apply(try stop(at: 3))
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 3))
    }

    @Test("a card keeps its place while its agent works")
    func stableOrder() throws {
        var session = try #require(AntigravitySession(startingWith: invocation(at: 1)))
        session.apply(try invocation(at: 2))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 1))
        session.apply(try invocation(["lastUserInput": "More"], at: 3))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 3))
        session.apply(try stop(at: 4))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 4))
    }

    @Test("the reply of an earlier turn is gone once the same prompt is sent again")
    func repeatedPrompt() throws {
        var session = try #require(AntigravitySession(startingWith: invocation()))
        session.enrich(with: .init(prompt: "Hi", reply: "Old", coversTurn: true))
        // Interrupted without any hook, so only the transcript tells the two turns apart.
        session.apply(try invocation())
        session.enrich(with: .init(prompt: "Hi", reply: nil, coversTurn: true))
        #expect(session.card.exchange == SessionExchange(prompt: "Hi"))
        session.enrich(with: .init(prompt: "Hi", reply: "New", coversTurn: true))
        session.apply(try stop())
        session.apply(try invocation())
        #expect(session.card.exchange == SessionExchange(prompt: "Hi"))
    }

    @Test("an unreadable transcript takes nothing away")
    func unreadableTranscript() throws {
        var session = try #require(AntigravitySession(startingWith: invocation()))
        session.enrich(with: .init(reply: "Text", coversTurn: true))
        session.enrich(with: .init())
        #expect(session.card.exchange == SessionExchange(prompt: "Hi", replySummary: "Text"))
    }

    @Test("model labels", arguments: [
        ("gemini-3.8-flash-medium", "gemini-3.8-flash"), ("gemini-4-neon-xhigh", "gemini-4-neon"),
        ("claude-opus-5-5", "claude-opus-5-5"), ("auto", "auto"), ("MODEL_PLACEHOLDER_M319", nil),
    ] as [(String, String?)])
    func modelLabel(model: String, label: String?) {
        #expect(AntigravitySession.label(forModel: model) == label)
    }

    @Test("project names", arguments: [
        ("/Users/me/api gateway", "api gateway"),
        ("/Users/me/.gemini/antigravity/worktrees/api/fix-1", "api"),
        ("/Users/me/.gemini/antigravity/scratch/report", "report"),
        ("/Users/me/.gemini/antigravity/brain/00000000-0000-4000-8000-000000000001/scratch", "Scratch"),
        ("/", "Antigravity"),
    ])
    func projectName(path: String, title: String) throws {
        for fields in [["workspacePaths": [path], "cwd": "/elsewhere"], ["workspacePaths": [], "cwd": path]] as [[String: Any]] {
            #expect(try AntigravitySession(startingWith: invocation(fields))?.card.title == title)
        }
    }

    @Test("a prompt becomes a single line, and an image alone has none", arguments: [
        ("Fix  the\n\nbug", "Fix the bug"), (" \n", nil), ("", nil),
    ] as [(String, String?)])
    func prompt(input: String, expected: String?) throws {
        #expect(try invocation(["lastUserInput": input]).prompt == expected)
    }

    @Test("transcripts", arguments: [
        // The latest text of the current turn, even if tool calls followed.
        (["USER_INPUT|Old", "PLANNER_RESPONSE|Old reply", "USER_INPUT|New", "PLANNER_RESPONSE|One",
          "PLANNER_RESPONSE|Two", "PLANNER_RESPONSE|", "GENERIC|Output"],
         .init(prompt: "New", reply: "Two", coversTurn: true)),
        (["USER_INPUT|Old", "PLANNER_RESPONSE|Old reply", "USER_INPUT|New"], .init(prompt: "New", coversTurn: true)),
        // A report from the background does not start a new turn.
        (["USER_INPUT|New", "PLANNER_RESPONSE|Waiting", "SYSTEM_MESSAGE|Finished"],
         .init(prompt: "New", reply: "Waiting", coversTurn: true)),
        (["PLANNER_RESPONSE|Long turn"], .init(reply: "Long turn")),
        (["USER_INPUT|<USER_REQUEST>\nFix </USER_REQUEST>\n it\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nTime\n</ADDITIONAL_METADATA>"],
         .init(prompt: "Fix </USER_REQUEST> it", coversTurn: true)),
        ([], .init()),
    ] as [([String], AntigravityTranscript.Excerpt)])
    func transcript(steps: [String], expected: AntigravityTranscript.Excerpt) throws {
        var window = Data("cut off\"}\n".utf8)
        for step in steps {
            let parts = step.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            var line = ["type": parts[0], "status": "DONE"]
            if !parts[1].isEmpty { line["content"] = parts[1] }
            window += try JSONSerialization.data(withJSONObject: line) + Data("\n".utf8)
        }
        #expect(AntigravityTranscript.excerpt(from: window) == expected)
    }
}

func antigravityEnvelope(
    _ hook: AntigravityHook, _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
) -> RawHookEnvelope {
    var payload: [String: Any] = [
        "conversationId": "c", "rootConversationId": "c", "transcriptPath": "/nowhere", "lastUserInput": "Hi",
        "modelName": "gemini-3.8-flash-medium", "workspacePaths": [String](), "cwd": "/Users/me/demo",
    ]
    if hook == .stop { payload.merge(["terminationReason": "NO_TOOL_CALL", "fullyIdle": true, "error": ""]) { $1 } }
    let data = try? JSONSerialization.data(withJSONObject: payload.merging(fields) { $1 })
    return RawHookEnvelope(
        agent: .antigravity, eventName: hook.rawValue, capturedAt: Date(timeIntervalSince1970: seconds),
        payloadJSON: String(decoding: data ?? Data(), as: UTF8.self), context: context
    )
}

private func invocation(
    _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
) throws -> AntigravityEvent {
    try #require(AntigravityEvent(antigravityEnvelope(.invocation, fields, context: context, at: seconds)) { _ in })
}

private func stop(_ fields: [String: Any] = [:], at seconds: TimeInterval = 0) throws -> AntigravityEvent {
    try #require(AntigravityEvent(antigravityEnvelope(.stop, fields, at: seconds)) { _ in })
}
