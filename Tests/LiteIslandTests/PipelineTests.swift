import Foundation
import LiteIslandCore
import LiteIslandTransport
import LiteIslandUI
import Testing
@testable import LiteIsland

/// Runs the built `liteisland-bridge` against the app's own wiring, up to what the island shows.
@MainActor
@Suite("Pipeline from hook to island", .timeLimit(.minutes(1)))
final class PipelineTests {
    private final class BundleToken {}

    /// Executables are built next to the test bundle.
    private static let bridge = Bundle(for: BundleToken.self).bundleURL
        .deletingLastPathComponent().appending(path: "liteisland-bridge")

    /// Short, because socket paths are limited to 103 bytes.
    private let folder = NSTemporaryDirectory() + "li-" + UUID().uuidString.prefix(8)
    private let coordinator = IslandCoordinator()
    private var finished: [SessionCard] = []

    deinit { try? FileManager.default.removeItem(atPath: folder) }

    private var cards: [SessionCard] { coordinator.viewModel.cards }

    /// Everything that the app starts, except for the notch.
    private func withPipeline(_ body: () async throws -> Void) async throws {
        let following = Task { await coordinator.followSessions { finished.append($0) } }
        defer { following.cancel() }
        let providers = IslandCoordinator.liveProviders()
        await coordinator.connect(providers)
        await coordinator.listen(with: EventRouter(providers: providers), at: folder + "/run/ipc.sock")
        let transport = try #require(coordinator.transport)
        try await body()
        await transport.stop()
    }

    private func fire(_ agent: AgentKind, _ event: String, _ payload: [String: Any]) throws {
        let process = Process(), input = Pipe()
        process.executableURL = Self.bridge
        process.arguments = ["--agent", agent.rawValue, "--event", event, "--socket", folder + "/run/ipc.sock"]
        process.standardInput = input
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: payload))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    private func wait(until isReached: () -> Bool) async throws {
        while !isReached() { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("a session appears, waits, finishes, and disappears")
    func lifecycle() async throws {
        func fire(_ event: String, _ fields: [String: Any] = [:]) throws {
            let common: [String: Any] = ["session_id": "s", "prompt_id": "p", "transcript_path": "/nowhere"]
            try self.fire(.claude, event, common.merging(fields) { $1 })
        }
        try await withPipeline {
            try fire("UserPromptSubmit", ["prompt": "Fix it"])
            try await wait { cards.first?.phase == .thinking }
            #expect(cards.map(\.id) == ["claude-s"])
            #expect(cards.first?.exchange.prompt == "Fix it")

            try fire("PermissionRequest")
            try await wait { cards.first?.phase == .waiting }
            #expect(finished.isEmpty)

            try fire("Stop", ["last_assistant_message": "Fixed", "background_tasks": [Any]()])
            try await wait { !finished.isEmpty }
            #expect(finished.map(\.phase) == [.done])
            #expect(cards.first?.exchange == SessionExchange(prompt: "Fix it", replySummary: "Fixed"))

            try fire("SessionEnd")
            try await wait { cards.isEmpty }
            #expect(finished.count == 1)
            #expect(coordinator.drift.isEmpty)
        }
    }

    @Test("every agent that calls the bridge gets its card into the same list")
    func allAgents() async throws {
        try await withPipeline {
            try fire(.claude, "UserPromptSubmit", ["session_id": "a", "transcript_path": "/nowhere", "prompt": "Hi"])
            try fire(.codex, "UserPromptSubmit", [
                "session_id": "b", "turn_id": "t", "transcript_path": "/nowhere", "model": "m", "prompt": "Hi",
            ])
            try fire(.antigravity, "PreInvocation", [
                "conversationId": "c", "rootConversationId": "c", "transcriptPath": "/nowhere", "lastUserInput": "Hi",
            ])
            try await wait { cards.count == 3 }
            #expect(Set(cards.map(\.id)) == ["claude-a", "codex-b", "antigravity-c"])
            #expect(cards.allSatisfy { $0.phase == .thinking && $0.exchange.prompt == "Hi" })
        }
    }
}
