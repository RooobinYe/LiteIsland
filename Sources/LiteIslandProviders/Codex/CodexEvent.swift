import Foundation
import LiteIslandCore

/// The hooks LiteIsland understands. Raw values are Codex's own names.
enum CodexHook: String, CaseIterable {
    case prompt = "UserPromptSubmit"
    /// Installed for the one tool that asks the user a question.
    case question = "PreToolUse"
    case permission = "PermissionRequest"
    case request = "PreModelRequest"
    case response = "PostModelRequest"
    case stop = "Stop"
    case interrupt = "Interrupt"
    case sessionEnd = "SessionEnd"

    /// Limits a hook to the tools it is meant for.
    var matcher: String? { self == .question ? "^request_user_input$" : nil }
}

/// One hook call, reduced to what a card needs.
struct CodexEvent {
    /// What a model request is for.
    enum RequestKind: String {
        case sampling
        case foregroundCompaction = "foreground_compaction"
        case backgroundCompaction = "background_compaction"
    }

    var hook: CodexHook
    var sessionID: String
    var turnID: String?
    /// Set if a subagent caused the event. It shares the session ID of the main conversation.
    var subagentID: String?
    var prompt: String?
    var reply: String?
    var model: String?
    var transcriptPath: String?
    var requestKind = RequestKind.sampling
    /// Why a model request failed. Codex may still retry it.
    var failure: String?
    var cwd: String?
    var title: String?
    var hostPID: Int32?
    /// The app that `hostPID` runs in, or the one it was once started from.
    var bundleIdentifier: String?
    var tty: String?
    var focusTarget: FocusTarget?
    var date: Date

    static let desktopApp = "com.openai.codex"

    /// - Parameter reportDrift: Receives the name of anything missing or unknown, never a value.
    /// - Returns: `nil` also for conversations that Codex holds with itself.
    init?(_ envelope: RawHookEnvelope, reportDrift: (String) -> Void) {
        guard let hook = CodexHook(rawValue: envelope.eventName) else {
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
        let context = envelope.context
        let isDesktop = context?.bundleIdentifier == Self.desktopApp && context?.tty == nil
        self.hook = hook
        self.sessionID = sessionID
        turnID = string("turn_id")
        subagentID = string("agent_id")
        model = string("model")
        transcriptPath = string("transcript_path")
        hostPID = context?.hostPID
        bundleIdentifier = context?.bundleIdentifier
        tty = context?.tty
        date = envelope.capturedAt

        if payload["transcript_path"] == nil { reportDrift("Missing transcript_path") }
        // Codex Desktop invents titles and suggestions in conversations that it does not save.
        if isDesktop, payload["transcript_path"] is NSNull { return nil }
        // Reviews, such as the automatic ones of approvals (`guardian`), run in a thread of their own
        // under the user's session ID. They would replace the prompt, and never report their end.
        let threadID = string("thread_id") ?? transcriptPath.flatMap(Self.threadID)
        if subagentID == nil, let threadID, threadID != sessionID { return nil }

        switch hook {
        case .prompt:
            if let text = payload["prompt"] as? String {
                prompt = CodexText.typedText(in: text)
            } else {
                reportDrift("Missing prompt")
            }
        case .request, .response:
            if let kind = string("kind").flatMap(RequestKind.init) {
                requestKind = kind
            } else {
                reportDrift("Unknown kind")
            }
            guard hook == .response else { break }
            switch string("status") {
            case "completed", "cancelled": break
            case "failed": failure = CodexText.message(ofError: string("error") ?? "The request failed.")
            default: reportDrift("Unknown status")
            }
        case .stop:
            if payload["last_assistant_message"] == nil { reportDrift("Missing last_assistant_message") }
            reply = string("last_assistant_message").flatMap(CodexText.reply)
        case .question, .permission, .interrupt, .sessionEnd:
            break
        }

        cwd = string("cwd")
        title = cwd.flatMap(Self.projectName)
        focusTarget = isDesktop
            ? .desktopApp(
                bundleIdentifier: Self.desktopApp, deepLink: DeepLink(prefix: "codex://threads/", id: sessionID)
            )
            : context?.defaultFocusTarget
    }

    /// The ID at the end of `rollout-<date>-<ID>.jsonl`.
    private static func threadID(inTranscriptPath path: String) -> String? {
        path.firstMatch(of: /([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\.jsonl$/).map { String($0.output.1) }
    }

    private static func projectName(_ path: String) -> String? {
        let name = URL(filePath: path).lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }
}

enum CodexText {
    /// What the user typed, without the list of attachments that Codex Desktop puts before it.
    static func typedText(in prompt: String) -> String? {
        var text = prompt[...]
        if prompt.hasPrefix("#") || prompt.hasPrefix("<"),
           let heading = prompt.firstMatch(of: /(?:^|\n)## My request(?: for Codex)?:\s*/) {
            text = prompt[heading.range.upperBound...]
        }
        let typed = text.drop(while: \.isWhitespace)
            .prefix(maximumCharacters)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return typed.isEmpty ? nil : typed
    }

    /// The reply without instructions to Codex Desktop, such as `::git-commit{cwd="/repo"}`.
    static func reply(in text: String) -> String? {
        let reply = text.replacing(/::?[a-z]+(?:-[a-z]+)+\{[^}\n]*\}/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return reply.isEmpty ? nil : reply
    }

    /// Errors of the API arrive as the JSON it answered with.
    static func message(ofError error: String) -> String {
        struct Answer: Decodable {
            struct Failure: Decodable { var message: String }
            var error: Failure
        }
        return (try? JSONDecoder().decode(Answer.self, from: Data(error.utf8)))?.error.message ?? error
    }

    /// Far more than the one line on a card can show.
    private static let maximumCharacters = 500
}
