import Foundation
import LiteIslandCore
@testable import LiteIslandTransport

/// A unique directory, kept short because socket paths are limited to 103 bytes.
struct TemporaryDirectory: ~Copyable {
    let path = NSTemporaryDirectory() + "li-" + UUID().uuidString.prefix(8)
    var socketPath: String { path + "/run/ipc.sock" }
    var url: URL { URL(filePath: path, directoryHint: .isDirectory) }

    deinit { try? FileManager.default.removeItem(atPath: path) }
}

actor RecordingProvider: SessionProvider {
    nonisolated let agent: AgentKind
    private(set) var received: [RawHookEnvelope] = []

    init(agent: AgentKind) {
        self.agent = agent
    }

    func ingest(_ envelope: RawHookEnvelope) {
        received.append(envelope)
    }

    func snapshots() -> AsyncStream<[SessionCard]> {
        AsyncStream { $0.finish() }
    }

    func driftEvents() -> AsyncStream<SchemaDriftEvent> {
        AsyncStream { $0.finish() }
    }
}

func makeEnvelope(
    _ eventName: String = "Stop",
    agent: AgentKind = .codex,
    payload: String = "{}",
    focus: FocusTarget? = nil
) -> RawHookEnvelope {
    RawHookEnvelope(
        agent: agent,
        eventName: eventName,
        capturedAt: Date(timeIntervalSince1970: 1_766_650_000),
        payloadJSON: payload,
        capturedFocus: focus
    )
}

func send(_ data: Data, to path: String) throws {
    try HookClient.send(data, to: path, timeout: .seconds(1))
}

extension SocketServer {
    /// Waits for the next `count` events, or returns fewer if they do not arrive in time.
    nonisolated func nextEvents(_ count: Int) async -> [RawHookEnvelope] {
        await withTaskGroup(of: [RawHookEnvelope]?.self) { group in
            group.addTask { [events] in
                var received: [RawHookEnvelope] = []
                for await event in events {
                    received.append(event)
                    if received.count == count { break }
                }
                return received
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return nil
            }
            // On timeout, cancelling the reader makes it return what it has so far.
            let first = await group.next() ?? nil
            group.cancelAll()
            if let first { return first }
            return await group.next().flatMap { $0 } ?? []
        }
    }
}
