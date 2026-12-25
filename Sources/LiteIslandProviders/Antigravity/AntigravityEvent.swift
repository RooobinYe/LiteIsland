import Foundation
import LiteIslandCore

/// The hooks LiteIsland installs. Raw values are Antigravity's own names.
///
/// Tool hooks are left out on purpose. They run synchronously around every tool call, and
/// `PreToolUse` even decides whether it may run. The next model call tells as much.
enum AntigravityHook: String, CaseIterable {
    /// Before every call of the model, not just the first one of a turn.
    case invocation = "PreInvocation"
    case stop = "Stop"
}

/// One hook call, reduced to what a card needs.
struct AntigravityEvent {
    enum End {
        case finished
        case failed
        case interrupted
        /// The agent paused until a command, timer, or subagent in the background wakes it up.
        case awaitsBackgroundWork
    }

    var hook: AntigravityHook
    var conversationID: String
    /// Set for a subagent, which is a conversation of its own. Leads to the one the user sees.
    var rootConversationID: String?
    /// Nil for input without text, such as an image alone.
    var prompt: String?
    /// Whether the hook told the input at all, even an empty one.
    var hasInput: Bool
    var model: String?
    var transcriptPath: String?
    /// Set for `stop` only.
    var end: End?
    var error: String?
    var title: String?
    var hostPID: Int32?
    var focusTarget: FocusTarget?
    var date: Date

    /// - Parameter reportDrift: Receives the name of anything missing or unknown, never a value.
    init?(_ envelope: RawHookEnvelope, reportDrift: (String) -> Void) {
        guard let payload = HookPayload<AntigravityHook>(
            envelope, sessionKey: "conversationId", reportDrift: reportDrift
        ) else { return nil }
        hook = payload.hook
        conversationID = payload.sessionID
        rootConversationID = payload.string("rootConversationId").flatMap { $0 == payload.sessionID ? nil : $0 }
        model = payload.string("modelName")
        transcriptPath = payload.string("transcriptPath")
        date = envelope.capturedAt
        if transcriptPath == nil { reportDrift("Missing transcriptPath") }
        let input = payload["lastUserInput"] as? String
        hasInput = input != nil
        prompt = input.flatMap(CardText.singleLine)
        if input == nil { reportDrift("Missing lastUserInput") }

        if hook == .stop {
            let isIdle = payload["fullyIdle"] as? Bool
            if isIdle == nil { reportDrift("Missing fullyIdle") }
            let reason = payload.string("terminationReason")
            switch reason {
            case "ERROR":
                end = .failed
                error = payload.string("error")
            case "USER_CANCELED":
                end = .interrupted
            default:
                if reason.map(Self.ordinaryReasons.contains) != true { reportDrift("Unknown terminationReason") }
                end = isIdle == false ? .awaitsBackgroundWork : .finished
            }
        }

        let workspaces = payload["workspacePaths"] as? [String]
        title = (workspaces?.first ?? payload.string("cwd")).flatMap(Self.projectName)
        hostPID = envelope.context?.hostPID
        // There is no link to an existing conversation, only one that starts a new one.
        focusTarget = envelope.context?.defaultFocusTarget
    }

    private static let ordinaryReasons: Set<String> = [
        "NO_TOOL_CALL", "MAX_INVOCATIONS", "MAX_FORCED_INVOCATIONS", "MAX_TOKEN_BUDGET_EXCEEDED",
        "TERMINAL_STEP_TYPE", "TERMINAL_CUSTOM_HOOK", "INJECTED_RESPONSE",
    ]

    /// Name of the project folder. Antigravity keeps worktrees in `~/.gemini/<app>/worktrees/<project>/`.
    private static func projectName(_ path: String) -> String? {
        if let worktree = path.firstMatch(of: /\/\.gemini\/[^\/]+\/worktrees\/([^\/]+)\//) {
            return String(worktree.output.1)
        }
        // Conversations outside of a project get a folder of their own.
        if path.contains(/\/\.gemini\/[^\/]+\/brain\/[^\/]+\/scratch/) { return "Scratch" }
        return CardText.folderName(of: path)
    }
}
