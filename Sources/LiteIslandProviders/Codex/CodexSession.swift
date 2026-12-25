import Foundation
import LiteIslandCore

/// State of one conversation. Changes only through hooks; the transcript merely fills in text and
/// tells who decides on approvals.
struct CodexSession {
    /// How the turn seems to have ended. It counts once Codex has stayed silent for `delay`.
    private struct Outcome {
        var phase: SessionPhase
        var date: Date
        var delay: Duration
    }

    /// A goal starts its next turn right after the last one, which should not flash up as finished.
    private static let stopDelay = Duration.milliseconds(200)
    /// No hook reports a failed turn, only each failed request. Codex waits up to 6 s before it
    /// retries, or longer if the server says so. The card then returns to `.thinking`.
    private static let failureDelay = Duration.seconds(10)

    let id: String
    /// Serves this session alone, or many at once in Codex Desktop and for most terminals.
    private(set) var hostPID: Int32?
    /// The terminal that shows the session, if it is not the host's own.
    var terminal: CodexTerminal?
    private(set) var transcriptPath: String?
    private(set) var turnID: String?
    private var title = "Codex"
    private var model: String?
    private var exchange = SessionExchange()
    private var focusTarget: FocusTarget?
    private var updatedAt: Date
    /// Phase of the turn itself, regardless of open questions.
    private var turn = SessionPhase.thinking
    private var outcome: Outcome?
    /// Who asks for the user: subagents by ID, and the main conversation as "".
    private var approvals: Set<String> = []
    private var questions: Set<String> = []
    /// Codex can let a model decide on approvals. The hook fires all the same.
    private var approvesAutomatically = false
    private var finishedAt: Date?

    /// - Returns: `nil` for events that are no activity in a conversation LiteIsland does not know yet.
    init?(startingWith event: CodexEvent) {
        switch event.hook {
        case .request where event.requestKind != .sampling: return nil
        case .prompt, .question, .permission, .request, .stop: break
        case .response, .interrupt, .sessionEnd: return nil
        }
        id = event.sessionID
        updatedAt = event.date
        apply(event)
    }

    var phase: SessionPhase {
        questions.isEmpty && (approvals.isEmpty || approvesAutomatically) ? turn : .waiting
    }

    /// How long the session may stay silent before `settle` applies, or nil if it may forever.
    func patience(silenceLimit: Duration) -> Duration? {
        outcome?.delay ?? (phase == .thinking ? silenceLimit : nil)
    }

    var card: SessionCard {
        SessionCard(
            id: "codex-\(id)",
            agent: .codex,
            title: title,
            modelLabel: model,
            phase: phase,
            exchange: exchange,
            focusTarget: terminal?.focusTarget ?? focusTarget,
            updatedAt: updatedAt,
            finishedAt: phase.isActive ? nil : finishedAt
        )
    }

    mutating func apply(_ event: CodexEvent) {
        let previousPhase = phase
        hostPID = event.hostPID ?? hostPID
        title = event.title ?? title
        focusTarget = event.focusTarget

        let waiter = event.subagentID ?? ""
        switch event.hook {
        case .permission: approvals.insert(waiter)
        case .question: questions.insert(waiter)
        // Follows every answer, also a refusal, once all tools of the last request are through.
        case .request where event.requestKind == .sampling:
            approvals.remove(waiter)
            questions.remove(waiter)
        default: break
        }
        if event.subagentID == nil { applyToTurn(event) }
        // Not on every event, because cards would keep swapping places while agents work.
        if phase != previousPhase { updatedAt = event.date }
    }

    /// Subagents work on their own and never continue the main conversation by themselves.
    private mutating func applyToTurn(_ event: CodexEvent) {
        let isLate = !turn.isActive && event.turnID == turnID
        model = event.model ?? model
        transcriptPath = event.transcriptPath ?? transcriptPath
        turnID = event.turnID ?? turnID
        switch event.hook {
        case .prompt:
            approvals = []
            questions = []
            resume()
            if let prompt = event.prompt {
                exchange = SessionExchange(prompt: prompt)
                updatedAt = event.date
            }
        case .request:
            // Compaction may also follow a finished turn, but within one it is a sign of life.
            if event.requestKind == .sampling { resume() } else if outcome?.phase == .error { outcome = nil }
        case .response:
            guard let failure = event.failure, event.requestKind != .backgroundCompaction,
                  turn.isActive, outcome == nil
            else { break }
            outcome = Outcome(phase: .error, date: event.date, delay: Self.failureDelay)
            exchange.replySummary = failure
        case .stop:
            approvals.remove("")
            questions.remove("")
            exchange.replySummary = event.reply ?? exchange.replySummary
            if !isLate { outcome = Outcome(phase: .done, date: event.date, delay: Self.stopDelay) }
        case .interrupt:
            approvals = []
            questions = []
            outcome = nil
            turn = .done
            finishedAt = nil
        case .permission, .question, .sessionEnd:
            break
        }
    }

    private mutating func resume() {
        turn = .thinking
        outcome = nil
        finishedAt = nil
    }

    /// Takes over what the hooks did not carry.
    mutating func enrich(with excerpt: CodexTranscript.Excerpt, at date: Date) {
        let previousPhase = phase
        approvesAutomatically = excerpt.approvesAutomatically ?? approvesAutomatically
        exchange.prompt = exchange.prompt ?? excerpt.prompt
        if turn.isActive, outcome == nil { exchange.replySummary = excerpt.reply ?? exchange.replySummary }
        if phase != previousPhase { updatedAt = date }
    }

    /// Ends a turn after `patience` has run out. An open question may stay open.
    mutating func settle(at date: Date) {
        guard outcome != nil || phase == .thinking else { return }
        turn = outcome?.phase ?? .done
        finishedAt = outcome?.date
        updatedAt = outcome?.date ?? date
        outcome = nil
    }
}
