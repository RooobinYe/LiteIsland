import Foundation

/// Reads the end of a conversation's transcript. Never decides whether a session exists or runs.
enum ClaudeTranscript {
    struct Excerpt: Equatable {
        var title: String?
        var prompt: String?
        var reply: String?
        var model: String?
    }

    /// - Parameter promptID: The current turn. Text from earlier turns is left out.
    @concurrent
    static func read(path: String, promptID: String?) async -> Excerpt {
        await TranscriptTail.read(path: path).map { excerpt(from: $0, promptID: promptID) } ?? Excerpt()
    }

    static func excerpt(from window: Data, promptID: String?) -> Excerpt {
        var excerpt = Excerpt(title: title(in: window))
        var hasSeenCurrentTurn = false
        for entry in TranscriptTail.entries(Entry.self, in: window) where entry.isSidechain != true {
            guard let message = entry.message else { continue }
            switch entry.type {
            case "assistant":
                // Error messages name a placeholder such as `<synthetic>`.
                if excerpt.model == nil, let model = message.model, !model.hasPrefix("<") { excerpt.model = model }
                if excerpt.reply == nil { excerpt.reply = message.text }
            case "user":
                guard let id = entry.promptId else { continue }
                guard id == promptID else {
                    // Reached an earlier turn. Without anything from this one in between, the reply
                    // found so far belongs to it as well.
                    if !hasSeenCurrentTurn { excerpt.reply = nil }
                    return excerpt
                }
                hasSeenCurrentTurn = true
                if entry.isMeta != true, let prompt = message.text.flatMap(ClaudePrompt.typedText) {
                    excerpt.prompt = prompt
                    return excerpt
                }
            default:
                continue
            }
        }
        return excerpt
    }

    /// The title that the user gave the conversation, or else the one that Claude Code came up with.
    /// Both are written again now and then, so that they stay near the end.
    private static func title(in window: Data) -> String? {
        var generated: String?
        for entry in TranscriptTail.entries(Title.self, in: window, containing: "-title\"") {
            // Empty ones occur in between, and mean nothing.
            if entry.type == "custom-title", let title = entry.customTitle.flatMap(CardText.singleLine) { return title }
            if entry.type == "ai-title" { generated = generated ?? entry.aiTitle.flatMap(CardText.singleLine) }
        }
        return generated
    }

    private struct Title: Decodable {
        var type: String
        var customTitle: String?
        var aiTitle: String?
    }

    private struct Entry: Decodable {
        var type: String
        var promptId: String?
        var isSidechain: Bool?
        var isMeta: Bool?
        var message: Message?
    }

    private struct Message: Decodable {
        private struct Block: Decodable {
            var type: String
            var text: String?
        }

        var model: String?
        /// `nil` for messages made up of tool calls or results.
        var text: String?

        private enum CodingKeys: CodingKey { case model, content }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            model = try container.decodeIfPresent(String.self, forKey: .model)
            if let content = try? container.decode(String.self, forKey: .content) {
                text = content
            } else {
                let blocks = try container.decodeIfPresent([Block].self, forKey: .content) ?? []
                let texts = blocks.compactMap { $0.type == "text" ? $0.text : nil }.filter { !$0.isEmpty }
                text = texts.isEmpty ? nil : texts.joined(separator: "\n\n")
            }
        }
    }
}
