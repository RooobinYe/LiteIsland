import Foundation

/// Reads the end of a conversation's transcript, because no hook carries the reply. Never decides
/// whether a session exists or runs.
enum AntigravityTranscript {
    struct Excerpt: Equatable {
        var prompt: String?
        var reply: String?
        /// Whether the latest prompt was found, so that a missing reply means there is none yet.
        var coversTurn = false
    }

    @concurrent
    static func read(path: String) async -> Excerpt {
        await TranscriptTail.read(path: path).map { excerpt(from: $0) } ?? Excerpt()
    }

    static func excerpt(from window: Data) -> Excerpt {
        var excerpt = Excerpt()
        for step in TranscriptTail.entries(Step.self, in: window) {
            switch step.type {
            case "PLANNER_RESPONSE":
                // Has no content if the model only called tools.
                if excerpt.reply == nil, step.content?.contains(where: { !$0.isWhitespace }) == true {
                    excerpt.reply = step.content
                }
            case "USER_INPUT":
                excerpt.prompt = step.content.flatMap(typedText)
                excerpt.coversTurn = true
                return excerpt
            default:
                continue
            }
        }
        return excerpt
    }

    /// What the user typed, without the metadata that Antigravity adds for the model.
    private static func typedText(in content: String) -> String? {
        guard let start = content.range(of: "<USER_REQUEST>"),
              let end = content.range(of: "</USER_REQUEST>", options: .backwards), start.upperBound <= end.lowerBound
        else { return CardText.singleLine(content) }
        return CardText.singleLine(content[start.upperBound..<end.lowerBound])
    }

    private struct Step: Decodable {
        var type: String
        var content: String?
    }
}
