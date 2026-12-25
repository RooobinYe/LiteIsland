import Darwin
import Foundation

enum StandardInput {
    /// Reads stdin until EOF or `timeout`. Input beyond `limit` is still consumed, but the
    /// result is nil: a truncated payload would only reach providers as malformed JSON.
    static func read(limit: Int, timeout: Duration) -> Data? {
        let deadline = ContinuousClock.now + timeout
        var data = Data()
        var isOversized = false
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)

        while true {
            let remaining = deadline - ContinuousClock.now
            guard remaining > .zero else { break }
            var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(remaining / .milliseconds(1)) + 1)
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { break }

            let count = Darwin.read(STDIN_FILENO, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }

            isOversized = isOversized || data.count + count > limit
            if !isOversized {
                data.append(contentsOf: buffer[..<count])
            }
        }
        return isOversized ? nil : data
    }
}
