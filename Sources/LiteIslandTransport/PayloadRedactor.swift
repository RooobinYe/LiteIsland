import Foundation
import LiteIslandCore

/// Strips freeform text from payloads while keeping the shape providers parse: object keys,
/// value types, numbers, booleans, and short structural identifiers.
///
/// Works from an allowlist, so fields added by an agent update are redacted by default.
enum PayloadRedactor {
    /// Generic field names, besides `*_id` / `*Id`, whose short single-token values are kept.
    private static let structuralKeys: Set<String> = [
        "id", "hook_event_name", "event", "type", "subtype", "model", "source", "reason",
        "status", "phase", "role", "tool_name", "permission_mode", "agent_type",
    ]

    static func redact(_ envelope: RawHookEnvelope) -> RawHookEnvelope {
        var focus = envelope.capturedFocus
        if case let .desktopApp(bundleIdentifier, windowHint?) = focus {
            // Window titles routinely contain project names or conversation titles.
            focus = .desktopApp(bundleIdentifier: bundleIdentifier, windowHint: placeholder(windowHint))
        }
        return RawHookEnvelope(
            agent: envelope.agent,
            eventName: envelope.eventName,
            capturedAt: envelope.capturedAt,
            payloadJSON: redact(payloadJSON: envelope.payloadJSON),
            capturedFocus: focus
        )
    }

    private static func redact(payloadJSON: String) -> String {
        guard !payloadJSON.isEmpty else { return "" }
        guard let object = try? JSONSerialization.jsonObject(
            with: Data(payloadJSON.utf8), options: .fragmentsAllowed
        ), let data = try? JSONSerialization.data(
            withJSONObject: redact(object, key: nil),
            options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]
        ) else {
            // Deliberately still malformed, so a replay takes the same path as the live event.
            return placeholder(payloadJSON)
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func redact(_ value: Any, key: String?) -> Any {
        switch value {
        case let object as [String: Any]:
            var result: [String: Any] = [:]
            for (key, value) in object {
                // Keys can be freeform too, e.g. answers keyed by question text.
                result[isToken(key) ? key : placeholder(key)] = redact(value, key: key)
            }
            return result
        case let array as [Any]:
            return array.map { redact($0, key: key) }
        case let string as String:
            let isStructural = key.map {
                structuralKeys.contains($0) || $0.hasSuffix("_id") || $0.hasSuffix("Id")
            } ?? false
            return isStructural && isToken(string) ? string : placeholder(string)
        default:
            return value
        }
    }

    private static func isToken(_ string: String) -> Bool {
        string.wholeMatch(of: /[A-Za-z0-9_.:\-\[\]]{1,128}/) != nil
    }

    private static func placeholder(_ string: String) -> String {
        "<redacted:\(string.count)>"
    }
}
