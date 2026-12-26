import Foundation
import LiteIslandCore
import LiteIslandTransport
@testable import LiteIslandProviders
import Testing

/// The fixtures were recorded from Pi 1.11.0 with a local mock model.
@Suite("Pi session")
struct PiSessionTests {
    private func events(of fixture: String) throws -> [PiEvent] {
        try recording(fixture, of: .pi).map { try #require(PiEvent($0) { Issue.record("Drift: \($0)") }) }
    }

    /// The card after every event, with nil while there is none.
    private func cards(replaying fixture: String) throws -> [SessionCard?] {
        var session: PiSession?
        return try events(of: fixture).map { event in
            if event.hook == .shutdown {
                session = nil
            } else if session == nil {
                session = PiSession(startingWith: event)
            } else {
                session?.apply(event)
            }
            return session?.card
        }
    }

    @Test("recorded turns", arguments: [
        // Ends with an error that Pi does not retry, and a turn on another model.
        ("turns", [.thinking, .done, .thinking, .done, .thinking, .error, .thinking, .done]),
        // Within a reply, and while waiting for a retry, which Pi does not report as aborted.
        ("interrupted", [.thinking, .stopped, .thinking, .stopped]),
        ("retries-exhausted", [.thinking, .error]),
        ("steered", [.thinking, .done]),
        // Cloning a session and starting a new one end the previous one, but reloading does not.
        ("sessions", [.thinking, .done, nil, .thinking, .done, nil, .thinking, .done]),
        // The second turn was started by an extension, and the last question answered with Escape.
        ("question", [
            .thinking, .waiting, .thinking, .done, .thinking, .done, .thinking, .waiting, .thinking, .done,
        ]),
        ("non-interactive", [.thinking, .done, nil]),
        ("overflow-recovered", [.thinking, .done, .thinking, .done, .thinking, .done]),
        ("overflow-failed", [.thinking, .done, .thinking, .error]),
        // Compacting happens before the turn is over, or between turns without any effect.
        ("compacted", [.thinking, .done, .thinking, .done, .thinking, .done]),
    ] as [(String, [SessionPhase?])])
    func recorded(fixture: String, expected: [SessionPhase?]) throws {
        var phases: [SessionPhase?] = []
        for card in try cards(replaying: fixture) where phases.isEmpty || phases[phases.count - 1] != card?.phase {
            phases.append(card?.phase)
        }
        #expect(phases == expected)
    }

    @Test("only a turn that ended by itself counts as finished", arguments: [
        ("turns", true), ("retries-exhausted", true), ("overflow-failed", true), ("interrupted", false),
    ])
    func finished(fixture: String, isFinished: Bool) throws {
        let resting = try cards(replaying: fixture).compactMap(\.self).filter { !$0.phase.isActive }
        #expect(!resting.isEmpty)
        #expect(resting.allSatisfy { ($0.finishedAt != nil) == isFinished })
    }

    @Test("a card shows the project, the model, the latest exchange, and leads to its terminal tab")
    func card() throws {
        let cards = try cards(replaying: "turns").compactMap(\.self)
        let last = try #require(cards.last)
        #expect(last.id == "pi-00000000-0000-4000-8000-000000000001")
        #expect(last.title == "demo")
        #expect(cards.first?.modelLabel == "mock-one")
        #expect(last.modelLabel == "mock-two")
        #expect(last.exchange == SessionExchange(prompt: "Hello two", replySummary: "Reply to: Hello two"))
        #expect(last.focusTarget == .terminal(bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001"))
        let failed = try #require(cards.first { $0.phase == .error })
        #expect(failed.exchange.prompt == "MOCK FATAL")
        #expect(failed.exchange.replySummary?.contains("Mock request is invalid") == true)
    }

    @Test("a message sent while the agent works replaces the exchange once the agent gets to it")
    func steered() throws {
        let exchanges = try cards(replaying: "steered").compactMap { $0?.exchange }
        #expect(exchanges.contains(SessionExchange(prompt: "steer text")))
        #expect(exchanges.last == SessionExchange(prompt: "steer text", replySummary: "Reply to: steer text"))
    }

    @Test("a turn started by an extension keeps the prompt that the user typed")
    func wokenByExtension() throws {
        let cards = try cards(replaying: "question").compactMap(\.self)
        let woken = try #require(cards.first { $0.exchange.replySummary == "Reply to: Background task finished" })
        #expect(woken.exchange.prompt == "MOCK TOOL ask_user {}")
    }

    @Test("switching the model between turns changes nothing but the label")
    func modelChange() throws {
        var session = try #require(PiSession(startingWith: event(.message, ["role": "user", "prompt": "Hi"])))
        session.apply(try event(.settled, ["reason": "stop"], at: 1))
        let before = session.card
        session.apply(try event(.modelChange, ["model": "deepseek/deepseek-chat"], at: 2))
        var expected = before
        expected.modelLabel = "deepseek-chat"
        #expect(session.card == expected)
    }

    @Test("neither a new model nor a new name hides why a turn failed", arguments: [PiHook.modelChange, .rename])
    func changeAfterError(hook: PiHook) throws {
        var session = try #require(PiSession(startingWith: event(.message, ["role": "user", "prompt": "Hi"])))
        // The extension keeps sending the text from before the error.
        session.apply(try event(.settled, ["reason": "error", "reply": "Let me look", "error": "Overloaded"], at: 1))
        let before = session.card
        #expect(before.exchange.replySummary == "Overloaded")
        session.apply(try event(hook, ["prompt": "Hi", "reply": "Let me look"], at: 2))
        #expect(session.card == before)
    }

    @Test("a session can get a name and lose it, even between turns")
    func name() throws {
        var session = try #require(PiSession(startingWith: event(.message, ["role": "user"])))
        session.apply(try event(.settled, ["reason": "stop"], at: 1))
        var expected = session.card
        #expect(expected.sessionTitle == nil)
        session.apply(try event(.rename, ["session_name": "Tidy up"], at: 2))
        expected.sessionTitle = "Tidy up"
        #expect(session.card == expected)
        session.apply(try event(.rename, at: 3))
        #expect(session.card.sessionTitle == nil)
        #expect(PiSession(startingWith: try event(.rename)) == nil)
    }

    @Test("a repeated end does not finish the turn anew, but may fill in the reply")
    func repeatedEnd() throws {
        var session = try #require(PiSession(startingWith: event(.message, ["role": "user", "prompt": "Hi"])))
        session.apply(try event(.settled, ["reason": "stop"], at: 1))
        session.apply(try event(.settled, ["reason": "error", "reply": "Late"], at: 2))
        #expect(session.card.phase == .done)
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 1))
        #expect(session.card.updatedAt == Date(timeIntervalSince1970: 1))
        #expect(session.card.exchange.replySummary == "Late")
    }

    @Test("a repeated end does not turn an interrupted turn into a finished one")
    func endAfterInterruption() throws {
        var session = try #require(PiSession(startingWith: event(.start)))
        session.apply(try event(.settled, ["aborted": true, "reason": "aborted"], at: 1))
        session.apply(try event(.settled, ["reason": "stop"], at: 2))
        #expect(session.card.phase == .stopped)
        #expect(session.card.finishedAt == nil)
    }

    @Test("a turn that was given up for its silence still finishes when it does")
    func endAfterSilence() throws {
        var session = try #require(PiSession(startingWith: event(.start)))
        session.settle(at: Date(timeIntervalSince1970: 1))
        #expect(session.card.phase == .done)
        #expect(session.card.finishedAt == nil)
        session.apply(try event(.settled, ["reason": "stop"], at: 2))
        #expect(session.card.finishedAt == Date(timeIntervalSince1970: 2))
    }

    @Test("a question whose answer was lost ends with the next turn, but not with a message")
    func lostAnswer() throws {
        var session = try #require(PiSession(startingWith: event(.question)))
        session.apply(try event(.message, ["role": "user", "prompt": "Hi"]))
        session.apply(try event(.message, ["role": "assistant", "reply": "Hello"]))
        #expect(session.card.phase == .waiting)
        session.apply(try event(.start))
        #expect(session.card.phase == .thinking)
    }

    @Test("a prompt without text does not keep the previous exchange")
    func imageOnly() throws {
        var session = try #require(PiSession(startingWith: event(.message, ["role": "user", "prompt": "Hi", "reply": "Hello"])))
        session.apply(try event(.message, ["role": "user", "prompt": ""]))
        #expect(session.card.exchange == SessionExchange())
    }

    @Test("a turn that LiteIsland joins halfway shows its prompt")
    func joinedHalfway() throws {
        let session = try PiSession(startingWith: event(.message, ["role": "assistant", "prompt": "Fix\n it", "reply": "Looking."]))
        #expect(session?.card.phase == .thinking)
        #expect(session?.card.exchange == SessionExchange(prompt: "Fix it", replySummary: "Looking."))
    }

    @Test("project names", arguments: [("/Users/me/api gateway", "api gateway"), ("/", "Pi"), ("", "started here")])
    func projectName(folder: String, title: String) throws {
        let event = try event(.start, ["cwd": folder], context: HookContext(cwd: "/Users/me/started here"))
        #expect(PiSession(startingWith: event)?.card.title == title)
    }
}

func piEnvelope(
    _ name: String, _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
) -> RawHookEnvelope {
    let payload = ["session_id": "s", "model": "m", "aborted": false].merging(fields) { $1 }
    return envelope(.pi, name, payload, context: context, at: seconds)
}

private func event(
    _ hook: PiHook, _ fields: [String: Any] = [:], context: HookContext? = nil, at seconds: TimeInterval = 0
) throws -> PiEvent {
    try #require(PiEvent(piEnvelope(hook.rawValue, fields, context: context, at: seconds)) { Issue.record("Drift: \($0)") })
}
