import Foundation
import LiteIslandCore

/// The JSON of one event, with the parts that every agent has.
struct HookPayload<Hook: RawRepresentable<String>> {
    let hook: Hook
    let sessionID: String
    private let fields: [String: Any]

    /// - Parameter reportDrift: Receives the name of anything missing or unknown, never a value.
    init?(_ envelope: RawHookEnvelope, sessionKey: String = "session_id", reportDrift: (String) -> Void) {
        guard let hook = Hook(rawValue: envelope.eventName) else {
            reportDrift("Unknown event")
            return nil
        }
        guard let fields = try? JSONSerialization.jsonObject(with: Data(envelope.payloadJSON.utf8)) as? [String: Any]
        else {
            reportDrift("Payload is not a JSON object")
            return nil
        }
        guard let sessionID = Self.string(fields[sessionKey]) else {
            reportDrift("Missing \(sessionKey)")
            return nil
        }
        self.hook = hook
        self.sessionID = sessionID
        self.fields = fields
    }

    subscript(key: String) -> Any? { fields[key] }

    /// - Returns: `nil` for an empty string too.
    func string(_ key: String) -> String? { Self.string(fields[key]) }

    private static func string(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Turns what agents report into what fits on a card.
enum CardText {
    /// Far more than the one line on a card can show.
    private static let maximumCharacters = 500

    /// - Returns: `nil` if there is no text, as for a prompt that is only an image.
    static func singleLine(_ text: some StringProtocol) -> String? {
        let line = text.drop(while: \.isWhitespace)
            .prefix(maximumCharacters)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return line.isEmpty ? nil : line
    }

    /// - Returns: `nil` for the root folder, which says nothing about a project.
    static func folderName(of path: String) -> String? {
        let name = URL(filePath: path).lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }
}
