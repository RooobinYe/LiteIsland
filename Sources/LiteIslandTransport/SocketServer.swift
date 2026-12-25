import Darwin
import Foundation
import LiteIslandCore
import os

/// Unix domain socket server that turns NDJSON connections into an ordered envelope stream.
///
/// Entirely event-driven: the actor runs on a serial dispatch queue that also receives its
/// `DispatchSource` callbacks. An instance is single-use; `events` finishes on `stop()`.
public actor SocketServer {
    /// Decoded envelopes in connection order. Supports a single consumer.
    public nonisolated let events: AsyncStream<RawHookEnvelope>

    /// Lines rejected because they were oversized or not a valid envelope.
    public private(set) var rejectedLineCount = 0

    private struct Connection {
        let source: any DispatchSourceRead
        let fd: Int32
        var framer = LineFramer()
    }

    private static let maxConnections = 64
    private static let maxBufferedEvents = 1024
    private static let logger = Logger(subsystem: "com.rooobinye.liteisland", category: "transport")

    private let socketPath: String
    private let queue = DispatchSerialQueue(label: "com.rooobinye.liteisland.socket-server")
    private let continuation: AsyncStream<RawHookEnvelope>.Continuation
    private var listener: (source: any DispatchSourceRead, fd: Int32, inode: ino_t)?
    /// In accept order; see `pump()`.
    private var connections: [Connection] = []

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    public init(socketPath: String = HookWire.defaultSocketPath) {
        self.socketPath = socketPath
        (events, continuation) = AsyncStream.makeStream(
            bufferingPolicy: .bufferingNewest(Self.maxBufferedEvents)
        )
    }

    /// Binds and starts listening. The socket's parent directory is created if needed and
    /// restricted to `0700`, so it must be a directory dedicated to LiteIsland.
    public func start() throws {
        precondition(listener == nil, "SocketServer is already started")
        try prepareDirectory()
        try removeStaleSocket()

        let fd = try UnixSocket.open()
        do {
            let bound = try UnixSocket.withAddress(socketPath) { bind(fd, $0, $1) }
            guard bound == 0 else { throw UnixSocket.posixError("bind") }
            guard chmod(socketPath, 0o600) == 0 else { throw UnixSocket.posixError("chmod") }
            guard listen(fd, SOMAXCONN) == 0 else { throw UnixSocket.posixError("listen") }
        } catch {
            close(fd)
            throw error
        }
        listener = (makeReadSource(fd), fd, fileStatus()?.st_ino ?? 0)
    }

    public func stop() {
        guard let listener else { return }
        // Leave the path alone if another instance has replaced our socket since.
        if fileStatus()?.st_ino == listener.inode {
            unlink(socketPath)
        }
        listener.source.cancel()
        connections.forEach { $0.source.cancel() }
        connections = []
        self.listener = nil
        continuation.finish()
    }

    // MARK: - Reading

    /// Accepts and drains everything that is ready, oldest connection first.
    ///
    /// Each hook is a separate bridge process, and one hook's bridge has written everything
    /// and exited before the next hook fires. Draining in accept order therefore keeps an
    /// agent's events in order no matter which dispatch source wakes us first.
    private func pump() {
        acceptPending()
        drainAll()
    }

    private func acceptPending() {
        guard let listener else { return }
        while true {
            let fd = accept(listener.fd, nil, nil)
            guard fd >= 0 else { return }
            UnixSocket.configure(fd)
            if connections.count >= Self.maxConnections {
                // A burst of hooks frees its slots once read; only idle connections remain.
                drainAll()
                if connections.count >= Self.maxConnections {
                    connections.removeFirst().source.cancel()
                }
            }
            connections.append(Connection(source: makeReadSource(fd), fd: fd))
        }
    }

    private func drainAll() {
        connections = connections.compactMap { connection in
            var connection = connection
            return drain(&connection) ? connection : nil
        }
    }

    /// Reads all available bytes. Returns false once the connection is finished.
    private func drain(_ connection: inout Connection) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(connection.fd, &buffer, buffer.count)
            if count > 0 {
                let oversizedBefore = connection.framer.oversizedLineCount
                for line in connection.framer.append(Data(buffer[..<count])) {
                    deliver(line)
                }
                reject(connection.framer.oversizedLineCount - oversizedBefore)
            } else if count < 0, errno == EINTR {
                continue
            } else if count < 0, errno == EAGAIN {
                return true
            } else {
                // End of file or error. An unterminated trailing line is an interrupted write.
                connection.source.cancel()
                return false
            }
        }
    }

    private func deliver(_ line: Data) {
        guard let envelope = try? HookWire.decode(line) else { return reject(1) }
        continuation.yield(envelope)
    }

    private func reject(_ count: Int) {
        guard count > 0 else { return }
        rejectedLineCount += count
        // Never log line contents: they carry prompts and replies.
        Self.logger.warning("Rejected \(count) oversized or malformed line(s)")
    }

    // MARK: - Socket lifecycle

    /// The returned source owns `fd` and closes it when cancelled.
    private func makeReadSource(_ fd: Int32) -> any DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.assumeIsolated { $0.pump() }
        }
        source.setCancelHandler { close(fd) }
        source.activate()
        return source
    }

    private func prepareDirectory() throws {
        let directory = (socketPath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        // Also tightens a directory that already existed.
        guard chmod(directory, 0o700) == 0 else { throw UnixSocket.posixError("chmod") }
    }

    private func removeStaleSocket() throws {
        guard let status = fileStatus() else { return }
        guard status.st_mode & S_IFMT == S_IFSOCK else { throw TransportError.pathOccupied }

        let probe = try UnixSocket.open()
        defer { close(probe) }
        if try UnixSocket.withAddress(socketPath, { connect(probe, $0, $1) }) == 0 {
            throw TransportError.alreadyRunning
        }
        guard unlink(socketPath) == 0 else { throw UnixSocket.posixError("unlink") }
    }

    private func fileStatus() -> stat? {
        var status = stat()
        return lstat(socketPath, &status) == 0 ? status : nil
    }
}
