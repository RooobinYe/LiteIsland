import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Codex transcript")
struct CodexTranscriptTests {
    private let earlierTurn = """
    {"type":"turn_context","payload":{"turn_id":"1"}}
    {"type":"event_msg","payload":{"type":"item_completed","turn_id":"1","item":{"type":"UserMessage","content":[{"type":"text","text":"First"}]}}}
    {"type":"event_msg","payload":{"type":"item_completed","turn_id":"1","item":{"type":"AgentMessage","content":[{"type":"Text","text":"Old reply"}]}}}

    """

    private func excerpt(_ lines: String, turnID: String? = "2") -> CodexTranscript.Excerpt {
        CodexTranscript.excerpt(from: Data(lines.utf8), turnID: turnID)
    }

    @Test("takes the prompt and the latest reply of the current turn")
    func currentTurn() {
        #expect(excerpt(earlierTurn + """
        {"type":"turn_context","payload":{"turn_id":"2"}}
        {"type":"event_msg","payload":{"type":"item_completed","turn_id":"2","item":{"type":"UserMessage","content":[{"type":"text","text":"Second"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","turn_id":"2","item":{"type":"AgentMessage","content":[{"type":"Text","text":"Looking"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","turn_id":"2","item":{"type":"Reasoning","content":["x"]}}}
        {"type":"response_item","payload":{"type":"function_call","name":"exec_command"}}
        {"type":"event_ms
        """) == .init(prompt: "Second", reply: "Looking"))
    }

    @Test("a turn that is not written yet takes over nothing from the one before it")
    func laggingTranscript() {
        #expect(excerpt(earlierTurn) == .init())
        #expect(excerpt(earlierTurn, turnID: nil) == .init())
    }

    @Test("the index tells the latest name of a conversation")
    func title() async throws {
        let index = Data(#"""
        {"id":"a","thread_name":"First","updated_at":"2026-01-02T10:00:00.5Z"}
        {"id":"b","thread_name":"Mentions a","updated_at":"2026-01-05T10:00:00.5Z"}
        {"id":"a","thread_name":"Latest\nname","updated_at":"2026-01-04T10:00:00.5Z"}
        {"id":"a","thread_name":"Second","updated_at":"2026-01-03T10:00:00.5Z"}
        {"id":"c","thread_name":" ","updated_at":"2026-01-03T10:00:00.5Z"}
        {"id":"a","thread
        """#.utf8)
        #expect(CodexIndex.title(of: "a", in: index) == "Latest name")
        #expect(CodexIndex.title(of: "c", in: index) == nil)
        #expect(CodexIndex.title(of: "d", in: index) == nil)
        #expect(await CodexIndex.title(of: "a", path: "/nowhere") == nil)
    }

    @Test("reads only the end of a long file, and nothing from a missing one")
    func file() async throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        let filler = #"{"type":"other","payload":{"text":""# + String(repeating: "é", count: 200_000) + "\"}}\n"
        let end = #"{"type":"event_msg","payload":{"turn_id":"1","item":{"type":"AgentMessage","content":[{"text":"New"}]}}}"#
        try Data((earlierTurn + filler + end).utf8).write(to: file)
        #expect(await CodexTranscript.read(path: file.path(percentEncoded: false), turnID: "1") == .init(reply: "New"))
        #expect(await CodexTranscript.read(path: "/nowhere", turnID: "1") == .init())
    }
}
