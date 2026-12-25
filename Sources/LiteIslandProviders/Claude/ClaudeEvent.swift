import Foundation
import LiteIslandCore

/// The hooks LiteIsland understands. Raw values are Claude Code's own names.
enum ClaudeHook: String, CaseIterable {
    case sessionStart = "SessionStart"
    case prompt = "UserPromptSubmit"
    case toolBatch = "PostToolBatch"
    case permission = "PermissionRequest"
    case question = "Elicitation"
    case answer = "ElicitationResult"
    case stop = "Stop"
    case failure = "StopFailure"
    case interrupt = "Interrupt"
    case sessionEnd = "SessionEnd"

    /// Hooks worth installing. A starting session has nothing to show yet, and Claude Desktop also
    /// starts sessions ahead of time or merely to display an old conversation.
    static let installed = allCases.filter { $0 != .sessionStart }
}

/// One hook call, reduced to what a card needs.
struct ClaudeEvent {
    var hook: ClaudeHook
    var sessionID: String
    /// Identifies the turn.
    var promptID: String?
    /// Set if a subagent caused the event.
    var subagentID: String?
    /// Text typed by the user, or nil if Claude Code started the turn itself.
    var prompt: String?
    /// The prompt is a shell command typed as `! command`, together with its output.
    var isShellCommand = false
    var reply: String?
    var model: String?
    var transcriptPath: String?
    /// The turn ended, but only until a subagent or workflow in the background reports back.
    var awaitsBackgroundWork = false
    var title: String?
    var hostPID: Int32?
    var focusTarget: FocusTarget?
    var date: Date

    /// Variables the bridge has to forward.
    static let hostSessionVariable = "CLAUDE_CODE_HOST_SESSION_ID"
    static let projectVariable = "CLAUDE_PROJECT_DIR"

    private static let desktopApp = "com.anthropic.claudefordesktop"

    /// - Parameter reportDrift: Receives the name of anything missing or unknown, never a value.
    init?(_ envelope: RawHookEnvelope, reportDrift: (String) -> Void) {
        guard let hook = ClaudeHook(rawValue: envelope.eventName) else {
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
        promptID = string("prompt_id")
        subagentID = string("agent_id")
        model = string("model")
        transcriptPath = string("transcript_path")
        date = envelope.capturedAt
        if transcriptPath == nil { reportDrift("Missing transcript_path") }

        switch hook {
        case .prompt:
            if let text = payload["prompt"] as? String {
                prompt = ClaudePrompt.typedText(in: text)
                isShellCommand = prompt?.hasPrefix("! ") == true && text.contains("<bash-input>")
            } else {
                reportDrift("Missing prompt")
            }
        case .stop:
            reply = string("last_assistant_message")
            if let tasks = payload["background_tasks"] as? [[String: Any]] {
                // A shell in the background may be a server that never ends, so it does not count.
                awaitsBackgroundWork = tasks.contains {
                    ["subagent", "workflow"].contains($0["type"] as? String) && $0["status"] as? String == "running"
                }
            } else {
                reportDrift("Missing background_tasks")
            }
        case .failure:
            reply = string("last_assistant_message")
        default:
            break
        }

        let context = envelope.context
        hostPID = context?.hostPID
        title = (context?.environment?[Self.projectVariable] ?? string("cwd")).flatMap(Self.projectName)
        focusTarget = context?.defaultFocusTarget
        if context?.bundleIdentifier == Self.desktopApp, context?.tty == nil,
           let id = context?.environment?[Self.hostSessionVariable] {
            // `session_id` does not work here: Claude Desktop has its own IDs.
            focusTarget = .desktopApp(
                bundleIdentifier: Self.desktopApp,
                deepLink: DeepLink(prefix: "claude://code/continue?session=", id: id)
            )
        }
    }

    /// Name of the project folder. A worktree in `.claude/worktrees` belongs to the project around it.
    private static func projectName(_ path: String) -> String? {
        let project = path.range(of: "/.claude/worktrees/").map { String(path[..<$0.lowerBound]) } ?? path
        // Claude Desktop invents a folder for conversations without one.
        if project.contains("/Claude/scratch-workspaces/") { return "Scratch" }
        let name = URL(filePath: project).lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }
}

enum ClaudePrompt {
    /// What the user typed, without the blocks that Claude Code and Claude Desktop add to it.
    ///
    /// - Returns: `nil` if nothing is left, as for the report of a finished background task.
    static func typedText(in prompt: String) -> String? {
        var text = prompt[...].drop(while: \.isWhitespace)
        // Their tags contain a hyphen, such as `<system-reminder>`, which HTML's own never do.
        while let tag = text.prefixMatch(of: /<([a-z]+(?:-[a-z]+)+)(?:\s[^>]*)?>/),
              let end = text.range(of: "</\(tag.output.1)>") {
            // A shell command typed as `! command`, followed by its output.
            if tag.output.1 == "bash-input" { return typedText(in: "! " + text[tag.range.upperBound..<end.lowerBound]) }
            text = text[end.upperBound...].drop(while: \.isWhitespace)
        }
        let typed = text.replacing(/<\/?pasted_content[^>]*>/, with: "")
            .prefix(maximumCharacters)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return typed.isEmpty ? nil : typed
    }

    /// Far more than the one line on a card can show.
    private static let maximumCharacters = 500
}
