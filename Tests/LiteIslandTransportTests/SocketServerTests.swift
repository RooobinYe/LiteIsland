import Darwin
import Foundation
import LiteIslandCore
import Testing
@testable import LiteIslandTransport

@Suite("SocketServer")
struct SocketServerTests {
    private func permissions(_ path: String) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        return try #require(attributes[.posixPermissions] as? Int)
    }

    @Test("restricts the socket and its directory to the user, and removes the socket on stop")
    func permissionsAndCleanup() async throws {
        let directory = TemporaryDirectory()
        let run = directory.path + "/run"
        try FileManager.default.createDirectory(
            atPath: run, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755]
        )
        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()
        #expect(try permissions(run) == 0o700)
        #expect(try permissions(directory.socketPath) == 0o600)

        await server.stop()
        #expect(!FileManager.default.fileExists(atPath: directory.socketPath))
    }

    @Test("replaces a stale socket left behind by a crash")
    func staleSocket() async throws {
        let directory = TemporaryDirectory()
        try FileManager.default.createDirectory(
            atPath: directory.path + "/run", withIntermediateDirectories: true
        )
        let stale = try UnixSocket.open()
        #expect(try UnixSocket.withAddress(directory.socketPath) { bind(stale, $0, $1) } == 0)
        close(stale)

        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()
        try send(HookWire.encodeLine(makeEnvelope()), to: directory.socketPath)
        #expect(await server.nextEvents(1) == [makeEnvelope()])
        await server.stop()
    }

    @Test("does not steal the socket from a running instance")
    func alreadyRunning() async throws {
        let directory = TemporaryDirectory()
        let first = SocketServer(socketPath: directory.socketPath)
        try await first.start()
        let second = SocketServer(socketPath: directory.socketPath)
        await #expect(throws: TransportError.alreadyRunning) { try await second.start() }

        try send(HookWire.encodeLine(makeEnvelope()), to: directory.socketPath)
        #expect(await first.nextEvents(1) == [makeEnvelope()])
        await first.stop()
    }

    @Test("refuses to delete a regular file at the socket path")
    func occupiedPath() async throws {
        let directory = TemporaryDirectory()
        try FileManager.default.createDirectory(
            atPath: directory.path + "/run", withIntermediateDirectories: true
        )
        try Data("keep".utf8).write(to: URL(filePath: directory.socketPath))
        let server = SocketServer(socketPath: directory.socketPath)
        await #expect(throws: TransportError.pathOccupied) { try await server.start() }
        #expect(FileManager.default.fileExists(atPath: directory.socketPath))
    }

    @Test("rejects a socket path that does not fit in sockaddr_un")
    func longPath() async throws {
        let directory = TemporaryDirectory()
        let path = directory.path + "/" + String(repeating: "x", count: 104) + "/ipc.sock"
        let server = SocketServer(socketPath: path)
        await #expect(throws: TransportError.socketPathTooLong) { try await server.start() }
    }

    @Test("drops malformed and oversized lines but keeps the rest of the connection")
    func badLines() async throws {
        let directory = TemporaryDirectory()
        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()

        var data = Data("{not-json\n{\"agent\":\"unknown\"}\n".utf8)
        data.append(Data(repeating: UInt8(ascii: "x"), count: 2 * HookWire.maxLineBytes))
        data.append(Data("\n".utf8))
        data.append(try HookWire.encodeLine(makeEnvelope("good")))
        data.append(Data("{\"truncated".utf8))
        try send(data, to: directory.socketPath)

        #expect(await server.nextEvents(1).map(\.eventName) == ["good"])
        #expect(await server.rejectedLineCount == 3)
        await server.stop()
    }

    @Test("keeps order across a burst of connections, with a silent client attached")
    func burstOrdering() async throws {
        let directory = TemporaryDirectory()
        let server = SocketServer(socketPath: directory.socketPath)
        try await server.start()

        let silent = try UnixSocket.open()
        defer { close(silent) }
        #expect(try UnixSocket.withAddress(directory.socketPath) { connect(silent, $0, $1) } == 0)

        // More than the server's connection limit, but within the kernel's accept backlog (128).
        // Mixing sizes would reorder events if connections were read independently.
        let padding = String(repeating: "x", count: 200_000)
        let names = (0..<100).map { "event-\($0)" }
        for (index, name) in names.enumerated() {
            let envelope = makeEnvelope(name, payload: index.isMultiple(of: 3) ? padding : "{}")
            try send(HookWire.encodeLine(envelope), to: directory.socketPath)
        }
        #expect(await server.nextEvents(names.count).map(\.eventName) == names)
        await server.stop()
    }

    @Test("a stalled server neither blocks nor fails the sender")
    func stalledServer() throws {
        let directory = TemporaryDirectory()
        try FileManager.default.createDirectory(
            atPath: directory.path + "/run", withIntermediateDirectories: true
        )
        let listener = try UnixSocket.open()
        defer { close(listener) }
        #expect(try UnixSocket.withAddress(directory.socketPath) { bind(listener, $0, $1) } == 0)
        #expect(listen(listener, 1) == 0)

        // Nobody ever accepts; a full-size line must still fit into the kernel's buffer.
        let line = try HookWire.encodeLine(
            makeEnvelope(payload: String(repeating: "x", count: HookWire.maxLineBytes - 1024))
        )
        try HookClient.send(line, to: directory.socketPath, timeout: .milliseconds(30))
    }
}
