import Foundation
import LiteIslandCore
import LiteIslandTransport

// Ultra-thin, fire-and-forget CLI invoked by agent hooks:
//
//     liteisland-bridge --agent <agent> --event <name> [--capture-env <variable>]...
//         [--socket <path>] < payload.json
//
// `--capture-env` forwards one agent-specific variable, chosen by that provider's installer.
//
// Always exits 0 and never prints, because agents interpret hook output and exit codes.
// Events that cannot be delivered in time are dropped. See docs/ARCHITECTURE.md, Law 3.

/// Bounds connect + write, leaving room for process launch within the 50 ms budget.
let sendTimeout = Duration.milliseconds(30)

/// Safety net for callers that never close stdin; normally EOF arrives immediately.
let stdinTimeout = Duration.milliseconds(250)

let arguments = Array(CommandLine.arguments.dropFirst())

func values(for flag: String) -> [String] {
    zip(arguments, arguments.dropFirst()).filter { $0.0 == flag }.map(\.1)
}

// Read stdin first, even if the event ends up dropped: exiting while the agent is still
// writing would hand it a broken pipe.
let payload = StandardInput.read(limit: HookWire.maxLineBytes, timeout: stdinTimeout)

if let payload, let agent = values(for: "--agent").first.flatMap({ AgentKind(rawValue: $0.lowercased()) }) {
    let envelope = RawHookEnvelope(
        agent: agent,
        eventName: values(for: "--event").first ?? "unknown",
        payloadJSON: String(decoding: payload, as: UTF8.self),
        context: ContextCapture.current(forwarding: values(for: "--capture-env"))
    )
    if let line = try? HookWire.encodeLine(envelope) {
        try? HookClient.send(
            line,
            to: values(for: "--socket").first ?? HookWire.defaultSocketPath,
            timeout: sendTimeout
        )
    }
}
