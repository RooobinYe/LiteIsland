import Foundation
import LiteIslandCore

/// State of one conversation. Changes only through the extension's events.
struct PiSession: AgentSession {
    let id: String
    private(set) var hostPID: Int32?
    private var title = "Pi"
    private var sessionTitle: String?
    private var model: String?
    private var exchange = SessionExchange()
    private var focusTarget: FocusTarget?
    private var updatedAt: Date
    /// Phase of the turn itself, regardless of an open question.
    private var turn = SessionPhase.thinking
    private var isWaiting = false
    /// Whether the end of the current turn is still to come. Silence may end it on the card before.
    private var isTurnOpen = true
    private var finishedAt: Date?

    init?(startingWith event: PiEvent) {
        switch event.hook {
        case .start, .message, .question: break
        case .settled where event.outcome != .interrupted: break
        case .settled, .modelChange, .rename, .answer, .shutdown: return nil
        }
        id = event.sessionID
        updatedAt = event.date
        apply(event)
    }

    var phase: SessionPhase { isWaiting ? .waiting : turn }

    var card: SessionCard {
        SessionCard(
            id: "pi-\(id)",
            agent: .pi,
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

    mutating func apply(_ event: PiEvent) {
        hostPID = event.hostPID ?? hostPID
        title = event.title ?? title
        focusTarget = event.focusTarget ?? focusTarget
        // Every event tells it, so a missing one means that there is none any more.
        sessionTitle = event.sessionTitle
        model = event.model ?? model

        let previousPhase = phase
        switch event.hook {
        case .start:
            resume()
            // The answer may have been lost. A message proves less, because it may also come from an
            // agent that goes on working beside an open question.
            isWaiting = false
        case .message:
            resume()
            if event.role == .user {
                exchange = SessionExchange()
                updatedAt = event.date
            }
        case .question:
            resume()
            isWaiting = true
        case .answer:
            isWaiting = false
        case .settled:
            isWaiting = false
            // A repeated end must not make the card look freshly finished.
            guard isTurnOpen else { break }
            isTurnOpen = false
            switch event.outcome {
            case .failed: turn = .error
            case .interrupted: turn = .stopped
            case .completed, nil: turn = .done
            }
            finishedAt = event.outcome == .interrupted ? nil : event.date
        case .modelChange, .rename, .shutdown:
            // Not part of a turn. The reply that goes along would replace the error of a failed one.
            return
        }
        exchange.prompt = event.prompt ?? exchange.prompt
        exchange.replySummary = event.reply ?? exchange.replySummary
        // The reply may have been cut off, or there may be none at all.
        if event.outcome == .failed { exchange.replySummary = event.error ?? exchange.replySummary }
        // Not on every event, because cards would keep swapping places while agents work.
        if phase != previousPhase { updatedAt = event.date }
    }

    private mutating func resume() {
        turn = .thinking
        isTurnOpen = true
    }

    /// Ends a turn that has shown no sign of life for too long. An open question may stay open.
    mutating func settle(at date: Date) {
        guard phase == .thinking else { return }
        turn = .done
        finishedAt = nil
        updatedAt = date
    }

    /// Leaves out the vendor that gateways put in front, as in `deepseek/deepseek-chat`.
    static func label(forModel model: String) -> String {
        model.split(separator: "/").last.map(String.init) ?? model
    }
}
