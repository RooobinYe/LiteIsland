import Foundation
import LiteIslandCore

/// The events that `PiExtension` forwards, under Pi's own names.
enum PiHook: String, CaseIterable {
    /// The agent starts to work, for the first time or to retry after an error.
    case start = "agent_start"
    case message = "message_end"
    case modelChange = "model_select"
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
    var title: String?
    var hostPID: Int32?
    var focusTarget: FocusTarget?
    var date: Date

    /// - Parameter reportDrift: Receives the name of anything missing or unknown, never a value.
    init?(_ envelope: RawHookEnvelope, reportDrift: (String) -> Void) {
        guard let hook = PiHook(rawValue: envelope.eventName) else {
            reportDrift("Unknown event")
            return nil
        }
        guard let payload = try? JSONSerialization.jsonObject(with: Data(envelope.payloadJSON.utf8)) as? [String: Any]
        else {
            reportDrift("Payload is not a JSON object")
            return nil
        }
        func string(_ key: String) -> String? {
            (payload[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let sessionID = string("session_id") else {
            reportDrift("Missing session_id")
            return nil
        }
        self.hook = hook
        self.sessionID = sessionID
        prompt = string("prompt").flatMap(Self.singleLine)
        reply = string("reply")
        error = string("error")
        model = string("model")
        date = envelope.capturedAt

        switch hook {
        case .message:
            role = string("role").flatMap(Role.init)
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
        title = (string("cwd") ?? context?.cwd).flatMap(Self.projectName)
        focusTarget = context?.defaultFocusTarget
    }

    private static func outcome(of payload: [String: Any], reportDrift: (String) -> Void) -> Outcome {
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

    private static func projectName(_ path: String) -> String? {
        let name = URL(filePath: path).lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }

    /// Far more than the one line on a card can show.
    private static let maximumPromptCharacters = 500

    private static func singleLine(_ text: String) -> String? {
        let line = text.prefix(maximumPromptCharacters).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : line
    }
}
