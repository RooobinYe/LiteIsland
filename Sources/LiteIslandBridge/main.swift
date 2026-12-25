import Foundation
import LiteIslandCore
import LiteIslandTransport

// Ultra-thin, fire-and-forget CLI invoked by agent hooks:
//
//     liteisland-bridge --agent <agent> --event <name> [--socket <path>] < payload.json
//
// Always exits 0 and never prints, because agents interpret hook output and exit codes.
// Events that cannot be delivered in time are dropped. See docs/ARCHITECTURE.md, Law 3.

/// Bounds connect + write, leaving room for process launch within the 50 ms budget.
let sendTimeout = Duration.milliseconds(30)

/// Safety net for callers that never close stdin; normally EOF arrives immediately.
let stdinTimeout = Duration.milliseconds(250)

let arguments = Array(CommandLine.arguments.dropFirst())

func value(for flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

// Read stdin first, even if the event ends up dropped: exiting while the agent is still
// writing would hand it a broken pipe.
let payload = StandardInput.read(limit: HookWire.maxLineBytes, timeout: stdinTimeout)

if let payload, let agent = value(for: "--agent").flatMap({ AgentKind(rawValue: $0.lowercased()) }) {
    let envelope = RawHookEnvelope(
        agent: agent,
        eventName: value(for: "--event") ?? "unknown",
        payloadJSON: String(decoding: payload, as: UTF8.self),
        capturedFocus: FocusCapture.current()
    )
    if let line = try? HookWire.encodeLine(envelope) {
        try? HookClient.send(
            line,
            to: value(for: "--socket") ?? HookWire.defaultSocketPath,
            timeout: sendTimeout
        )
    }
}
