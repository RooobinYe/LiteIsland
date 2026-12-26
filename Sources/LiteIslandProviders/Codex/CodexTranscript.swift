import Foundation

/// Reads the end of a conversation's transcript. Never decides whether a session exists or runs.
enum CodexTranscript {
    struct Excerpt: Equatable {
        /// Not part of the transcript, but read along with it. See `CodexIndex`.
        var title: String?
        var prompt: String?
        var reply: String?
    }

    /// - Parameter turnID: The current turn. Whatever belongs to earlier turns is left out.
    @concurrent
    static func read(path: String, turnID: String?) async -> Excerpt {
        await TranscriptTail.read(path: path).map { excerpt(from: $0, turnID: turnID) } ?? Excerpt()
    }

    static func excerpt(from window: Data, turnID: String?) -> Excerpt {
        var excerpt = Excerpt()
        for entry in TranscriptTail.entries(Entry.self, in: window) {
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
            var item: Item?
        }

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

/// Codex's list of all conversations, with one line for every name that one was given.
enum CodexIndex {
    static let path = URL.homeDirectory.appending(path: ".codex/session_index.jsonl").path(percentEncoded: false)

    @concurrent
    static func title(of sessionID: String, path: String) async -> String? {
        await TranscriptTail.read(path: path).flatMap { title(of: sessionID, in: $0) }
    }

    static func title(of sessionID: String, in window: Data) -> String? {
        // The dates are in UTC and of one format, so that their text sorts like the dates themselves.
        TranscriptTail.entries(Entry.self, in: window, containing: sessionID)
            .filter { $0.id == sessionID }
            .max { $0.updated_at < $1.updated_at }
            .flatMap { CardText.singleLine($0.thread_name) }
    }

    private struct Entry: Decodable {
        var id: String
        var thread_name: String
        var updated_at: String
    }
}
