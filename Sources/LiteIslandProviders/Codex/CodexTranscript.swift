import Foundation

/// Reads the end of a conversation's transcript. Never decides whether a session exists or runs.
enum CodexTranscript {
    struct Excerpt: Equatable {
        var prompt: String?
        var reply: String?
        /// Whether a model decides on approvals in the current turn instead of the user.
        var approvesAutomatically: Bool?
    }

    private static let windowSize: UInt64 = 256 * 1024

    /// - Parameter turnID: The current turn. Whatever belongs to earlier turns is left out.
    @concurrent
    static func read(path: String, turnID: String?) async -> Excerpt {
        guard let file = FileHandle(forReadingAtPath: path) else { return Excerpt() }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return Excerpt() }
        let start = size > windowSize ? size - windowSize : 0
        guard (try? file.seek(toOffset: start)) != nil, let window = try? file.readToEnd() else { return Excerpt() }
        return excerpt(from: window, turnID: turnID)
    }

    /// A line cut off by the window is not valid JSON and therefore skipped.
    static func excerpt(from window: Data, turnID: String?) -> Excerpt {
        var excerpt = Excerpt()
        for line in window.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let entry = try? JSONDecoder().decode(Entry.self, from: line) else { continue }
            if excerpt.approvesAutomatically == nil {
                if let turnID, entry.payload.turn_id == turnID, let reviewer = entry.payload.approvals_reviewer {
                    excerpt.approvesAutomatically = reviewer != "user"
                } else if entry.payload.thread_settings?.approvals_reviewer == "user" {
                    // Meant for later turns, but the running one may follow. Rather ask once too often.
                    excerpt.approvesAutomatically = false
                }
            }
            if let turnID, let item = entry.payload.item, entry.payload.turn_id == turnID {
                switch item.type {
                case "AgentMessage": excerpt.reply = excerpt.reply ?? item.text.flatMap(CodexText.reply)
                // The latest one, since the user may add to a running turn.
                case "UserMessage": excerpt.prompt = excerpt.prompt ?? item.text.flatMap(CodexText.typedText)
                default: break
                }
            }
            // Written at the start of a turn.
            if entry.type == "turn_context" { break }
        }
        return excerpt
    }

    private struct Entry: Decodable {
        struct Payload: Decodable {
            var turn_id: String?
            var approvals_reviewer: String?
            var thread_settings: Settings?
            var item: Item?
        }

        struct Settings: Decodable { var approvals_reviewer: String? }

        var type: String
        var payload: Payload
    }

    private struct Item: Decodable {
        private struct Part: Decodable { var text: String? }
        private enum CodingKeys: CodingKey { case type, content }

        var type: String
        var text: String?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(String.self, forKey: .type)
            // Other items have content of other kinds.
            let parts = (try? container.decodeIfPresent([Part].self, forKey: .content)) ?? []
            let texts = parts.compactMap(\.text).filter { !$0.isEmpty }
            text = texts.isEmpty ? nil : texts.joined(separator: "\n\n")
        }
    }
}
