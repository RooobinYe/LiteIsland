import Darwin
import Foundation

/// Minimal POSIX helpers shared by the bridge's client side and the socket server.
enum UnixSocket {
    /// Opens a non-blocking, close-on-exec stream socket that never raises SIGPIPE.
    static func open() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw posixError("socket") }
        configure(fd)
        return fd
    }

    static func configure(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func withAddress<Result>(
        _ path: String,
        _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result
    ) throws -> Result {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        // Keep one byte for the terminating NUL.
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw TransportError.socketPathTooLong
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    static func posixError(_ operation: String) -> TransportError {
        .posix(operation: operation, code: errno)
    }
}

/// One-shot, fire-and-forget sender used by `liteisland-bridge`.
public enum HookClient {
    /// Connects, writes `line`, and closes, spending at most `timeout` overall.
    public static func send(_ line: Data, to socketPath: String, timeout: Duration) throws {
        let deadline = ContinuousClock.now + timeout
        let fd = try UnixSocket.open()
        defer { close(fd) }

        // The default 8 KB buffer would make large events wait for the server to read.
        // Sized for a whole line, the kernel takes the event even while the server is stalled.
        var bufferSize = Int32(HookWire.maxLineBytes * 2)
        setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &bufferSize, socklen_t(MemoryLayout<Int32>.size))

        let connected = try UnixSocket.withAddress(socketPath) { connect(fd, $0, $1) }
        if connected != 0 {
            guard errno == EINPROGRESS else { throw UnixSocket.posixError("connect") }
            try waitUntilWritable(fd, deadline: deadline)
        }

        var remaining = line[...]
        while !remaining.isEmpty {
            let written = remaining.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if written > 0 {
                remaining = remaining.dropFirst(written)
            } else if errno == EAGAIN {
                try waitUntilWritable(fd, deadline: deadline)
            } else if errno != EINTR {
                throw UnixSocket.posixError("write")
            }
        }
    }

    private static func waitUntilWritable(_ fd: Int32, deadline: ContinuousClock.Instant) throws {
        let remaining = deadline - ContinuousClock.now
        guard remaining > .zero else { throw TransportError.timedOut }
        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        // Rounded up so that a sub-millisecond remainder does not become a busy loop.
        let milliseconds = Int32(remaining / .milliseconds(1)) + 1
        guard poll(&descriptor, 1, milliseconds) != 0 else { throw TransportError.timedOut }
    }
}
