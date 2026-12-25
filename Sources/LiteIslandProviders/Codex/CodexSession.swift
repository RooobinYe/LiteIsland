import Foundation
import LiteIslandCore

/// State of one conversation. Changes only through hooks; the transcript merely fills in text and
/// tells who decides on approvals.
struct CodexSession: AgentSession {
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
    /// Turns that were interrupted or followed by another one. Their hooks may still be on their way.
    /// `Stop` alone does not close a turn, because the hook of another app can make Codex continue it.
    private var closedTurns: Set<String> = []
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
    /// Codex can let a model decide on approvals. The hook fires all the same. Only known for a turn
    /// once it has been read from the transcript, and until then the user is asked.
    private var approvesAutomatically = false
    private var finishedAt: Date?

    init?(startingWith event: CodexEvent) {
        switch event.hook {
        case .request where event.requestKind != .sampling: return nil
        case .question, .permission: break
        // The work of a subagent alone says nothing about the main conversation, whose next event
        // brings the card.
        case .prompt, .request, .stop: guard event.subagentID == nil else { return nil }
        case .response, .interrupt, .sessionEnd: return nil
        }
        // The subagent waits, but the main conversation may long be at rest. Its next event tells.
        if event.subagentID != nil { turn = .done }
        id = event.sessionID
        updatedAt = event.date
        apply(event)
    }

    var phase: SessionPhase {
        questions.isEmpty && (approvals.isEmpty || approvesAutomatically) ? turn : .waiting
    }

    var processIDs: [Int32] { [hostPID, terminal?.pid].compactMap(\.self) }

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
        guard concernsCurrentTurn(event) else { return }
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

    private func concernsCurrentTurn(_ event: CodexEvent) -> Bool {
        // Subagents have turns of their own.
        guard event.subagentID == nil, let id = event.turnID else { return true }
        // Compacting an idle session has a turn ID, but is no turn to the user.
        if event.requestKind != .sampling { return id == turnID }
        // The reply of an interrupted turn may still arrive.
        return !closedTurns.contains(id) || (id == turnID && event.hook == .stop)
    }

    /// Subagents work on their own and never continue the main conversation by themselves.
    private mutating func applyToTurn(_ event: CodexEvent) {
        let isLate = !turn.isActive && event.turnID == turnID
        model = event.model ?? model
        transcriptPath = event.transcriptPath ?? transcriptPath
        if let id = event.turnID, id != turnID {
            if let turnID { closedTurns.insert(turnID) }
            turnID = id
            approvesAutomatically = false
        }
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
            if let turnID { closedTurns.insert(turnID) }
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
