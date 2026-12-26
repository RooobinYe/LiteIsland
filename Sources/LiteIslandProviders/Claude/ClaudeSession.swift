import Foundation
import LiteIslandCore

/// State of one conversation. Changes only through hooks; the transcript merely fills in text.
struct ClaudeSession: AgentSession {
    let id: String
    private(set) var hostPID: Int32?
    private(set) var transcriptPath: String?
    private(set) var promptID: String?
    private var title = "Claude"
    private var sessionTitle: String?
    private var model: String?
    private var exchange = SessionExchange()
    private var focusTarget: FocusTarget?
    private var updatedAt: Date
    /// Phase of the turn itself, regardless of open questions.
    private var turn = SessionPhase.thinking
    /// Who waits for the user: subagents by ID, and the main conversation as "".
    private var waiting: Set<String> = []
    private var finishedAt: Date?

    init?(startingWith event: ClaudeEvent) {
        switch event.hook {
        case .permission, .question: break
        // The work of a subagent alone says nothing about the main conversation, whose next event
        // brings the card.
        case .prompt, .toolBatch, .stop, .failure: guard event.subagentID == nil else { return nil }
        case .sessionStart, .answer, .interrupt, .sessionEnd: return nil
        }
        id = event.sessionID
        updatedAt = event.date
        apply(event)
    }

    var phase: SessionPhase { waiting.isEmpty ? turn : .waiting }

    var card: SessionCard {
        SessionCard(
            id: "claude-\(id)",
            agent: .claude,
            title: title,
            sessionTitle: sessionTitle,
            modelLabel: model.map(Self.label(forModel:)),
            phase: phase,
            exchange: exchange,
            focusTarget: focusTarget,
            updatedAt: updatedAt,
            finishedAt: phase.isActive ? nil : finishedAt
        )
    }

    mutating func apply(_ event: ClaudeEvent) {
        hostPID = event.hostPID ?? hostPID
        transcriptPath = event.transcriptPath ?? transcriptPath
        title = event.title ?? title
        focusTarget = event.focusTarget ?? focusTarget
        // Subagents may run on another model.
        if event.subagentID == nil {
            model = event.model ?? model
            promptID = event.promptID ?? promptID
        }

        let previousPhase = phase
        let waiter = event.subagentID ?? ""
        switch event.hook {
        case .prompt:
            waiting.remove("")
            turn = .thinking
            if let prompt = event.prompt {
                exchange = SessionExchange(prompt: prompt)
                updatedAt = event.date
            }
        case .permission, .question:
            waiting.insert(waiter)
        case .answer:
            waiting.remove(waiter)
        case .toolBatch:
            waiting.remove(waiter)
            if event.subagentID == nil { turn = .thinking }
        case .stop:
            if event.awaitsBackgroundWork { waiting.remove("") } else { waiting = [] }
            turn = event.awaitsBackgroundWork ? .thinking : .done
            finishedAt = event.date
            exchange.replySummary = event.reply ?? exchange.replySummary
        case .failure:
            waiting = []
            turn = .error
            finishedAt = event.date
            exchange.replySummary = event.reply ?? exchange.replySummary
        case .interrupt:
            waiting = []
            turn = .stopped
            finishedAt = nil
        case .sessionStart, .sessionEnd:
            break
        }
        // Not on every event, because cards would keep swapping places while agents work.
        if phase != previousPhase { updatedAt = event.date }
    }

    /// Takes over text that the hooks did not carry.
    mutating func enrich(with excerpt: ClaudeTranscript.Excerpt) {
        sessionTitle = excerpt.title ?? sessionTitle
        model = excerpt.model ?? model
        exchange.prompt = exchange.prompt ?? excerpt.prompt
        exchange.replySummary = excerpt.reply ?? exchange.replySummary
    }

    /// Ends a turn that has shown no sign of life for too long. An open question may stay open.
    mutating func settle(at date: Date) {
        guard phase == .thinking else { return }
        turn = .done
        finishedAt = nil
        updatedAt = date
    }

    /// Shortens `claude-opus-5-6` to `opus-5.6`. Unfamiliar names stay as they are.
    static func label(forModel model: String) -> String {
        guard let match = model.wholeMatch(of: /claude-([a-z]+)-(\d{1,2})(?:-(\d{1,2}))?(?:-\d{8})?(?:\[1m\])?/)
        else { return model }
        let (_, family, major, minor) = match.output
        return "\(family)-\(major)" + (minor.map { ".\($0)" } ?? "")
    }
}

private func measured() -> Int { 1 }
