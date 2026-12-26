import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Claude transcript")
struct ClaudeTranscriptTests {
    private let earlierTurn = """
    {"type":"user","promptId":"1","message":{"content":"First"}}
    {"type":"assistant","message":{"model":"claude-opus-5-6","content":[{"type":"text","text":"Old reply"}]}}

    """

    private func excerpt(_ lines: String, promptID: String? = "2") -> ClaudeTranscript.Excerpt {
        ClaudeTranscript.excerpt(from: Data(lines.utf8), promptID: promptID)
    }

    @Test("takes the prompt and the latest reply of the current turn")
    func currentTurn() {
        #expect(excerpt(earlierTurn + """
        {"type":"user","promptId":"2","message":{"content":[{"type":"text","text":"<system-reminder>x</system-reminder>"},{"type":"text","text":"Second"}]}}
        {"type":"assistant","message":{"model":"claude-sonnet-5-6","content":[{"type":"text","text":"Looking"}]}}
        {"type":"assistant","message":{"model":"claude-sonnet-5-6","content":[{"type":"tool_use","name":"Bash"}]}}
        {"type":"user","promptId":"2","message":{"content":[{"type":"tool_result","content":"ok"}]}}
        {"type":"assistant","isSidechain":true,"message":{"model":"claude-haiku-5-5","content":[{"type":"text","text":"Subagent"}]}}
        {"type":"assistant","message":{"model":"<synthetic>","content":[{"type":"tool_use"}]}}
        {"type":"last-prompt","lastPrompt":"Second"}
        {"type":"assis
        """) == .init(prompt: "Second", reply: "Looking", model: "claude-sonnet-5-6"))
    }

    @Test("a turn that is not written yet takes over the model, but not the reply before it")
    func laggingTranscript() {
        #expect(excerpt(earlierTurn) == .init(model: "claude-opus-5-6"))
        #expect(excerpt(earlierTurn, promptID: nil) == .init(model: "claude-opus-5-6"))
    }

    @Test("prefers the title that the user gave, and skips empty ones", arguments: [
        ([("ai", "Generated")], "Generated"),
        ([("custom", "Mine"), ("ai", "Generated")], "Mine"),
        ([("custom", "Old"), ("custom", "New\\n title"), ("custom", "")], "New title"),
        ([("ai", "Old"), ("ai", "New"), ("custom", " ")], "New"),
        ([], nil),
    ] as [([(String, String)], String?)])
    func title(entries: [(kind: String, title: String)], expected: String?) {
        let lines = entries.map {
            #"{"type":"\#($0.kind)-title","\#($0.kind)Title":"\#($0.title)","sessionId":"s"}"# + "\n"
        }.joined()
        // Wherever they are, even before the current turn.
        #expect(excerpt(lines + earlierTurn).title == expected)
        #expect(excerpt(earlierTurn + lines).title == expected)
    }

    @Test("text that mentions a title is none", arguments: [
        #"{"type":"user","promptId":"2","message":{"content":"{\"type\":\"custom-title\",\"customTitle\":\"x\"}"}}"#,
        #"{"type":"other","customTitle":"x","kind":"custom-title"}"#,
    ])
    func quotedTitle(line: String) {
        #expect(excerpt(line).title == nil)
    }

    @Test("reads only the end of a long file, and nothing from a missing one")
    func file() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        let filler = #"{"type":"system","text":""# + String(repeating: "é", count: 200_000) + "\"}\n"
        try Data((earlierTurn + filler + #"{"type":"assistant","message":{"content":"New"}}"#).utf8).write(to: file)
        #expect(await ClaudeTranscript.read(path: file.path(percentEncoded: false), promptID: "1") == .init(reply: "New"))
        #expect(await ClaudeTranscript.read(path: "/nowhere", promptID: "1") == .init())
    }
}
