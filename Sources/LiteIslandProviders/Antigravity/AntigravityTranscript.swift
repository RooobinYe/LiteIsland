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

    private static let windowSize: UInt64 = 256 * 1024

    @concurrent
    static func read(path: String) async -> Excerpt {
        guard let file = FileHandle(forReadingAtPath: path) else { return Excerpt() }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return Excerpt() }
        let start = size > windowSize ? size - windowSize : 0
        guard (try? file.seek(toOffset: start)) != nil, let window = try? file.readToEnd() else { return Excerpt() }
        return excerpt(from: window)
    }

    /// A line cut off by the window is not valid JSON and therefore skipped.
    static func excerpt(from window: Data) -> Excerpt {
        var excerpt = Excerpt()
        for line in window.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let step = try? JSONDecoder().decode(Step.self, from: line) else { continue }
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
        else { return AntigravityPrompt.singleLine(content) }
        return AntigravityPrompt.singleLine(content[start.upperBound..<end.lowerBound])
    }

    private struct Step: Decodable {
        var type: String
        var content: String?
    }
}
