import Foundation
import LiteIslandCore

/// State of one conversation. Changes only through hooks; the transcript merely fills in text.
///
/// Subagents share its ID, but work on their own. They never continue the conversation by themselves,
/// and cannot ask the user anything.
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
    private var sessionTitle: String?
    private var model: String?
    private var exchange = SessionExchange()
    private var focusTarget: FocusTarget?
    private var updatedAt: Date
    /// Phase of the turn itself, regardless of an open question.
    private var turn = SessionPhase.thinking
    private var outcome: Outcome?
    /// Codex has asked the user a question. An approval does not count, because its hook fires before
    /// Codex decides whether the user or a model is asked, and does not tell which.
    private var isAsking = false
    private var finishedAt: Date?

    init?(startingWith event: CodexEvent) {
        // The main conversation may long be at rest, and its next event brings the card.
        guard event.subagentID == nil else { return nil }
        switch event.hook {
        case .request where event.requestKind != .sampling: return nil
        case .prompt, .question, .request, .stop: break
        case .response, .interrupt, .sessionEnd: return nil
        }
        id = event.sessionID
        updatedAt = event.date
        apply(event)
    }

    var phase: SessionPhase { isAsking ? .waiting : turn }

    var processIDs: [Int32] { [hostPID, terminal?.pid].compactMap(\.self) }

    func patience(silenceLimit: Duration) -> Duration? {
        outcome?.delay ?? (phase == .thinking ? silenceLimit : nil)
    }

    var card: SessionCard {
        SessionCard(
            id: "codex-\(id)",
            agent: .codex,
            title: title,
            sessionTitle: sessionTitle,
            modelLabel: model,
            phase: phase,
            exchange: exchange,
            focusTarget: terminal?.focusTarget ?? focusTarget,
            updatedAt: updatedAt,
            finishedAt: phase.isActive ? nil : finishedAt
        )
    }

    mutating func apply(_ event: CodexEvent) {
        guard event.subagentID == nil, concernsCurrentTurn(event) else { return }
        let previousPhase = phase
        let isLate = !turn.isActive && event.turnID == turnID
        hostPID = event.hostPID ?? hostPID
        title = event.title ?? title
        focusTarget = event.focusTarget
        model = event.model ?? model
        transcriptPath = event.transcriptPath ?? transcriptPath
        if let id = event.turnID, id != turnID {
            if let turnID { closedTurns.insert(turnID) }
            turnID = id
        }
        switch event.hook {
        case .prompt:
            resume()
            if let prompt = event.prompt {
                exchange = SessionExchange(prompt: prompt)
                updatedAt = event.date
            }
        case .question:
            isAsking = true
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
            isAsking = false
            exchange.replySummary = event.reply ?? exchange.replySummary
            if !isLate { outcome = Outcome(phase: .done, date: event.date, delay: Self.stopDelay) }
        case .interrupt:
            isAsking = false
            outcome = nil
            turn = .stopped
            finishedAt = nil
            if let turnID { closedTurns.insert(turnID) }
        case .sessionEnd:
            break
        }
        // Not on every event, because cards would keep swapping places while agents work.
        if phase != previousPhase { updatedAt = event.date }
    }

    private func concernsCurrentTurn(_ event: CodexEvent) -> Bool {
        guard let id = event.turnID else { return true }
        // Compacting an idle session has a turn ID, but is no turn to the user.
        if event.requestKind != .sampling { return id == turnID }
        // The reply of an interrupted turn may still arrive.
        return !closedTurns.contains(id) || (id == turnID && event.hook == .stop)
    }

    /// The next request to the model also follows every answer.
    private mutating func resume() {
        isAsking = false
        turn = .thinking
        outcome = nil
        finishedAt = nil
    }

    /// Takes over text that the hooks did not carry.
    mutating func enrich(with excerpt: CodexTranscript.Excerpt) {
        sessionTitle = excerpt.title ?? sessionTitle
        exchange.prompt = exchange.prompt ?? excerpt.prompt
        if turn.isActive, outcome == nil { exchange.replySummary = excerpt.reply ?? exchange.replySummary }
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
