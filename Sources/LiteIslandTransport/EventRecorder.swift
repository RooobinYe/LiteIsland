import Foundation
import LiteIslandCore

/// Captures live events on explicit request. Outside a capture nothing is retained.
public actor EventRecorder {
    public enum Mode: Sendable {
        /// Freeform text is stripped before it is buffered. See `PayloadRedactor`.
        case redacted
        /// Verbatim payloads, including prompts and replies. Requires explicit user opt-in.
        case full
    }

    private struct Buffer {
        let mode: Mode
        var lines: [Data] = []
        var byteCount = 0
        var droppedCount = 0
    }

    private let maxBytes: Int
    private var buffer: Buffer?

    /// - Parameter maxBytes: The oldest events are dropped once a capture exceeds this.
    public init(maxBytes: Int = 8 * 1024 * 1024) {
        self.maxBytes = maxBytes
    }

    /// Records events arriving during the next `duration`. Cancelling the calling task ends
    /// the capture early and still returns what was recorded.
    public func capture(
        for duration: Duration = .seconds(30),
        mode: Mode = .redacted
    ) async throws -> EventCapture {
        guard buffer == nil else { throw TransportError.captureInProgress }
        buffer = Buffer(mode: mode)
        try? await Task.sleep(for: duration)
        defer { buffer = nil }
        return EventCapture(
            jsonl: Data((buffer?.lines ?? []).joined()),
            eventCount: buffer?.lines.count ?? 0,
            droppedCount: buffer?.droppedCount ?? 0
        )
    }

    var isCapturing: Bool { buffer != nil }

    func record(_ envelope: RawHookEnvelope) {
        guard let mode = buffer?.mode else { return }
        // Placeholders can be longer than the text they replace, so the line may not fit.
        guard let line = try? HookWire.encodeLine(
            mode == .full ? envelope : PayloadRedactor.redact(envelope)
        ) else {
            buffer?.droppedCount += 1
            return
        }
        buffer?.lines.append(line)
        buffer?.byteCount += line.count
        while let current = buffer, current.byteCount > maxBytes, let oldest = current.lines.first {
            buffer?.lines.removeFirst()
            buffer?.byteCount -= oldest.count
            buffer?.droppedCount += 1
        }
    }
}

/// A finished capture, exportable as a replayable `.jsonl` fixture.
public struct EventCapture: Sendable {
    public let jsonl: Data
    public let eventCount: Int
    /// Events left out to stay within the size limits.
    public let droppedCount: Int

    /// Writes an owner-only `*.capture.jsonl` file into `directory` and returns its URL.
    public func write(toDirectory directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let timestamp = Date().formatted(
            .iso8601.year().month().day().dateSeparator(.omitted)
                .time(includingFractionalSeconds: true).timeSeparator(.omitted)
        )
        let url = directory.appending(path: "liteisland-\(timestamp).capture.jsonl")
        guard FileManager.default.createFile(
            atPath: url.path(percentEncoded: false),
            contents: jsonl,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        return url
    }
}
