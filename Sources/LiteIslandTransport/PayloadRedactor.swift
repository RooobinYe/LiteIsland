import Foundation
import LiteIslandCore

/// Strips freeform text from payloads while keeping the shape providers parse: object keys,
/// value types, numbers, booleans, and short structural identifiers.
///
/// Works from an allowlist, so fields added by an agent update are redacted by default.
enum PayloadRedactor {
    /// Generic field names, besides `*_id` / `*_ID` / `*Id`, whose short single-token values are kept.
    private static let structuralKeys: Set<String> = [
        "id", "hook_event_name", "event", "type", "subtype", "model", "source", "reason",
        "status", "phase", "role", "tool_name", "permission_mode", "agent_type",
    ]

    static func redact(_ envelope: RawHookEnvelope) -> RawHookEnvelope {
        var context = envelope.context
        context?.cwd = envelope.context?.cwd.map(placeholder)
        context?.environment = envelope.context?.environment.map { environment in
            Dictionary(uniqueKeysWithValues: environment.map { ($0, redact($1, key: $0)) })
        }
        return RawHookEnvelope(
            agent: envelope.agent,
            eventName: envelope.eventName,
            capturedAt: envelope.capturedAt,
            payloadJSON: redact(payloadJSON: envelope.payloadJSON),
            context: context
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
            return redact(string, key: key)
        default:
            return value
        }
    }

    private static func redact(_ string: String, key: String?) -> String {
        guard let key, isToken(string) else { return placeholder(string) }
        let isStructural = structuralKeys.contains(key)
            || ["_id", "_ID", "Id"].contains(where: key.hasSuffix)
        return isStructural ? string : placeholder(string)
    }

    private static func isToken(_ string: String) -> Bool {
        string.wholeMatch(of: /[A-Za-z0-9_.:\-\[\]]{1,128}/) != nil
    }

    private static func placeholder(_ string: String) -> String {
        "<redacted:\(string.count)>"
    }
}
