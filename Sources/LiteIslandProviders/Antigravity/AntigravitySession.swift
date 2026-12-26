import Foundation
import LiteIslandCore

/// State of one conversation. Changes only through hooks; the transcript merely fills in text.
///
/// Never `.waiting`, because no hook tells that Antigravity asks for an approval or an answer.
struct AntigravitySession: AgentSession {
    let id: String
    private(set) var hostPID: Int32?
    private(set) var transcriptPath: String?
    private var title = "Antigravity"
    private var model: String?
    private var exchange = SessionExchange()
    private var previousExchange: SessionExchange?
    /// Whether the hooks told the prompt, even if it has no text.
    private var knowsPrompt = false
    private var focusTarget: FocusTarget?
    private var updatedAt: Date
    private var turn = SessionPhase.thinking
    /// The turn has shown no sign of life for too long, but may still go on.
    private var isSilent = false
    private var finishedAt: Date?

    /// - Returns: `nil` for the end of a turn that LiteIsland does not know and the user cut short.
    init?(startingWith event: AntigravityEvent) {
        if event.end == .interrupted { return nil }
        id = event.conversationID
        updatedAt = event.date
        apply(event)
        previousExchange = nil
    }

    var phase: SessionPhase { isSilent ? .done : turn }

    var card: SessionCard {
        SessionCard(
            id: "antigravity-\(id)",
            agent: .antigravity,
            title: title,
            modelLabel: model.flatMap(Self.label(forModel:)),
            phase: phase,
            exchange: exchange,
            focusTarget: focusTarget,
            updatedAt: updatedAt,
            finishedAt: phase.isActive ? nil : finishedAt
        )
    }

    mutating func apply(_ event: AntigravityEvent) {
        hostPID = event.hostPID ?? hostPID
        transcriptPath = event.transcriptPath ?? transcriptPath
        title = event.title ?? title
        focusTarget = event.focusTarget ?? focusTarget
        model = event.model ?? model

        let previousPhase = phase
        isSilent = false
        // A prompt sent while the agent works joins the turn, so it may first show up in its end.
        // One without text is new as well: a turn that Antigravity starts by itself, such as after a
        // command in the background, repeats the prompt before it.
        let hasNewPrompt = event.hasInput && event.prompt != exchange.prompt
        knowsPrompt = event.hasInput
        if hasNewPrompt { previousExchange = exchange }
        if hasNewPrompt || event.hook == .invocation && !turn.isActive {
            exchange = SessionExchange(prompt: event.prompt)
            turn = .thinking
            finishedAt = nil
        }
        // Whatever still arrives for a turn that has ended does not end it once more.
        if turn.isActive, let end = event.end {
            switch end {
            case .awaitsBackgroundWork:
                break
            case .finished:
                turn = .done
                finishedAt = event.date
            case .failed:
                turn = .error
                finishedAt = event.date
                exchange.replySummary = event.error ?? exchange.replySummary
            case .interrupted:
                turn = .stopped
            }
        }
        // Not on every event, because cards would keep swapping places while agents work.
        if hasNewPrompt || phase != previousPhase { updatedAt = event.date }
    }

    /// Takes over text that the hooks did not carry.
    mutating func enrich(with excerpt: AntigravityTranscript.Excerpt) {
        // The transcript does not have the new prompt yet, so its reply is the previous one.
        if excerpt.coversTurn, let previousExchange, excerpt.prompt == previousExchange.prompt,
           excerpt.prompt != exchange.prompt { return }
        if !knowsPrompt { exchange.prompt = exchange.prompt ?? excerpt.prompt }
        // The error says more than what the agent wrote before it.
        guard turn != .error else { return }
        if excerpt.reply != nil || excerpt.coversTurn { exchange.replySummary = excerpt.reply }
    }

    /// Ends a turn that has shown no sign of life for too long.
    mutating func settle(at date: Date) {
        guard phase == .thinking else { return }
        isSilent = true
        updatedAt = date
    }

    /// Leaves out how hard the model thinks: `gemini-3.8-flash-medium` becomes `gemini-3.8-flash`.
    static func label(forModel model: String) -> String? {
        // Stands in for a model that has no name yet.
        if model.hasPrefix("MODEL_") { return nil }
        return model.replacing(/-(?:low|medium|high|xhigh)$/, with: "")
    }
}
