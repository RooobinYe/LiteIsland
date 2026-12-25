import Foundation
import LiteIslandCore

/// Feeds a recorded `.jsonl` fixture into providers, in file order.
public enum FixtureReplayer {
    public struct Report: Sendable, Equatable {
        public var dispatchedCount = 0
        /// Envelopes for agents with no registered provider.
        public var unroutedCount = 0
        /// 1-based numbers of lines that are not valid envelopes.
        public var malformedLines: [Int] = []
    }

    public static func replay(contentsOf url: URL, into router: EventRouter) async throws -> Report {
        await replay(try Data(contentsOf: url), into: router)
    }

    public static func replay(_ fixture: Data, into router: EventRouter) async -> Report {
        var report = Report()
        let lines = fixture.split(separator: HookWire.newline, omittingEmptySubsequences: false)
        for (index, line) in lines.enumerated() where !line.isEmpty {
            guard line.count <= HookWire.maxLineBytes, let envelope = try? HookWire.decode(line) else {
                report.malformedLines.append(index + 1)
                continue
            }
            if await router.dispatch(envelope) {
                report.dispatchedCount += 1
            } else {
                report.unroutedCount += 1
            }
        }
        return report
    }
}
