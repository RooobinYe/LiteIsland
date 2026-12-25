import Foundation
import LiteIslandCore

/// The NDJSON format shared by the bridge, the socket server, and `.jsonl` fixtures.
///
/// One envelope per line, dates as milliseconds since 1970:
/// `{"agent":"pi","eventName":"turn_end","capturedAt":1766650000000,"payloadJSON":"{...}",
///   "capturedFocus":{"kind":"terminal","tty":"/dev/ttys003","hostPID":123}}`
public enum HookWire {
    /// Upper bound for one encoded line, excluding its newline. Payloads are escaped inside
    /// the envelope, so the largest payload that fits is somewhat smaller than this.
    public static let maxLineBytes = 256 * 1024

    static let newline = UInt8(ascii: "\n")

    public static var defaultSocketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/LiteIsland/run/ipc.sock")
            .path(percentEncoded: false)
    }

    /// Encodes one newline-terminated line, or throws if it would exceed `maxLineBytes`.
    public static func encodeLine(_ envelope: RawHookEnvelope) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        var line = try encoder.encode(envelope)
        guard line.count <= maxLineBytes else { throw TransportError.lineTooLong }
        line.append(newline)
        return line
    }

    public static func decode(_ line: Data) throws -> RawHookEnvelope {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(RawHookEnvelope.self, from: line)
    }
}

public enum TransportError: Error, Equatable {
    case lineTooLong
    case timedOut
    case socketPathTooLong
    /// Something other than a socket already exists at the socket path.
    case pathOccupied
    /// Another live server is already listening on the socket path.
    case alreadyRunning
    case captureInProgress
    case posix(operation: String, code: Int32)
}
