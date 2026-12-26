import Foundation
import LiteIslandCore

/// The events that `PiExtension` forwards, under Pi's own names.
enum PiHook: String, CaseIterable {
    /// The agent starts to work, for the first time or to retry after an error.
    case start = "agent_start"
    case message = "message_end"
    case modelChange = "model_select"
    /// The user or an extension gave the session a name, or took it away.
    case rename = "session_info_changed"
    /// An extension asks the user something, such as for a permission.
    case question = "ui_prompt_start"
    case answer = "ui_prompt_end"
    /// The agent has stopped for good, with no retry or queued message left.
    case settled = "agent_settled"
    /// Pi quits or turns to another session.
    case shutdown = "session_shutdown"
}

/// One event, reduced to what a card needs.
struct PiEvent {
    enum Role: String { case user, assistant }
    enum Outcome { case completed, failed, interrupted }

    var hook: PiHook
    var sessionID: String
    var role: Role?
    /// The latest prompt and the reply to it, which go along with every event.
    var prompt: String?
    var reply: String?
    /// Set once the agent has settled.
    var outcome: Outcome?
    var error: String?
    var model: String?
    /// The current name of the session, if it has one.
    var sessionTitle: String?
    var title: String?
    var hostPID: Int32?
    var focusTarget: FocusTarget?
    var date: Date

    /// - Parameter reportDrift: Receives the name of anything missing or unknown, never a value.
    init?(_ envelope: RawHookEnvelope, reportDrift: (String) -> Void) {
        guard let payload = HookPayload<PiHook>(envelope, reportDrift: reportDrift) else { return nil }
        hook = payload.hook
        sessionID = payload.sessionID
        prompt = payload.string("prompt").flatMap(CardText.singleLine)
        reply = payload.string("reply")
        error = payload.string("error")
        model = payload.string("model")
        sessionTitle = payload.string("session_name").flatMap(CardText.singleLine)
        date = envelope.capturedAt

        switch hook {
        case .message:
            role = payload.string("role").flatMap(Role.init)
            if role == nil { reportDrift("Missing or unknown role") }
            if model == nil { reportDrift("Missing model") }
        case .settled:
            outcome = Self.outcome(of: payload, reportDrift: reportDrift)
        default:
            break
        }

        let context = envelope.context
        hostPID = context?.hostPID
        // A resumed session may belong to another folder than the one Pi was started in.
        title = (payload.string("cwd") ?? context?.cwd).flatMap(CardText.folderName)
        focusTarget = context?.defaultFocusTarget
    }

    private static func outcome(of payload: HookPayload<PiHook>, reportDrift: (String) -> Void) -> Outcome {
        guard let isAborted = payload["aborted"] as? Bool else {
            reportDrift("Missing aborted")
            return .completed
        }
        if isAborted || payload["retry_cancelled"] as? Bool == true { return .interrupted }
        switch payload["reason"] as? String {
        case "stop", "length", "toolUse": return .completed
        case "error": return .failed
        case "aborted": return .interrupted
        default:
            reportDrift("Missing or unknown reason")
            return .completed
        }
    }
}
