import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Codex transcript")
struct CodexTranscriptTests {
    private let earlierTurn = """
    {"type":"turn_context","payload":{"turn_id":"1","approvals_reviewer":"auto_review"}}
    {"type":"event_msg","payload":{"type":"item_completed","turn_id":"1","item":{"type":"UserMessage","content":[{"type":"text","text":"First"}]}}}
    {"type":"event_msg","payload":{"type":"item_completed","turn_id":"1","item":{"type":"AgentMessage","content":[{"type":"Text","text":"Old reply"}]}}}

    """

    private func excerpt(_ lines: String, turnID: String? = "2") -> CodexTranscript.Excerpt {
        CodexTranscript.excerpt(from: Data(lines.utf8), turnID: turnID)
    }

    @Test("takes the prompt and the latest reply of the current turn, and who approves in it")
    func currentTurn() {
        #expect(excerpt(earlierTurn + """
        {"type":"turn_context","payload":{"turn_id":"2","approvals_reviewer":"user"}}
        {"type":"event_msg","payload":{"type":"item_completed","turn_id":"2","item":{"type":"UserMessage","content":[{"type":"text","text":"Second"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","turn_id":"2","item":{"type":"AgentMessage","content":[{"type":"Text","text":"Looking"}]}}}
        {"type":"event_msg","payload":{"type":"item_completed","turn_id":"2","item":{"type":"Reasoning","content":["x"]}}}
        {"type":"response_item","payload":{"type":"function_call","name":"exec_command"}}
        {"type":"event_ms
        """) == .init(prompt: "Second", reply: "Looking", approvesAutomatically: false))
    }

    @Test("a turn that is not written yet takes over nothing from the one before it")
    func laggingTranscript() {
        #expect(excerpt(earlierTurn) == .init())
        #expect(excerpt(earlierTurn, turnID: nil) == .init())
    }

    /// They apply to later turns. The running one may follow, which Codex then writes down as well.
    @Test("new settings of the conversation count at once only if they ask the user", arguments: [
        ("user", "auto_review", false), ("auto_review", "user", false), ("auto_review", "auto_review", true),
    ])
    func changedSettings(turn: String, settings: String, expected: Bool) {
        #expect(excerpt("""
        {"type":"turn_context","payload":{"turn_id":"2","approvals_reviewer":"\(turn)"}}
        {"type":"event_msg","payload":{"type":"thread_settings_applied","thread_settings":{"approvals_reviewer":"\(settings)"}}}
        """).approvesAutomatically == expected)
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
