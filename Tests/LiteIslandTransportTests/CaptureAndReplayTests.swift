import Foundation
import LiteIslandCore
import Testing
@testable import LiteIslandTransport

@Suite("Capture and replay")
struct CaptureAndReplayTests {
    /// Starts a capture, records `envelopes` once it is active, and ends it early.
    private func capture(
        _ envelopes: [RawHookEnvelope],
        mode: EventRecorder.Mode,
        recorder: EventRecorder = EventRecorder()
    ) async throws -> EventCapture {
        let task = Task { try await recorder.capture(for: .seconds(60), mode: mode) }
        while !(await recorder.isCapturing) { await Task.yield() }
        for envelope in envelopes { await recorder.record(envelope) }
        task.cancel()
        return try await task.value
    }

    @Test("replays a fixture in order, to the right provider, past bad lines")
    func replayFixture() async throws {
        let codex = RecordingProvider(agent: .codex)
        let claude = RecordingProvider(agent: .claude)
        let router = EventRouter(providers: [codex, claude])
        let fixture = """
        {"agent":"codex","eventName":"SessionStart","capturedAt":1766650000000,"payloadJSON":"{}"}
        {"agent":"claude","eventName":"SessionStart","capturedAt":1766650000100,"payloadJSON":"{}"}

        {broken
        {"agent":"codex","eventName":"UserPromptSubmit","capturedAt":1766650000200,"payloadJSON":"{\\"n\\":1}"}
        {"agent":"pi","eventName":"turn_end","capturedAt":1766650000300,"payloadJSON":"{}"}
        {"agent":"codex","eventName":"Stop","capturedAt":1766650000400,"payloadJSON":"{}"}
        """

        let report = await FixtureReplayer.replay(Data(fixture.utf8), into: router)

        #expect(report == .init(dispatchedCount: 4, unroutedCount: 1, malformedLines: [4]))
        let received = await codex.received
        #expect(received.map(\.eventName) == ["SessionStart", "UserPromptSubmit", "Stop"])
        #expect(received[1].payloadJSON == #"{"n":1}"#)
        #expect(await claude.received.count == 1)
    }

    @Test("a full capture replays exactly what was recorded")
    func fullCaptureRoundTrip() async throws {
        let directory = TemporaryDirectory()
        let envelopes = [
            makeEnvelope("UserPromptSubmit", payload: "{\"prompt\":\"line 1\\nline 2\"}"),
            makeEnvelope("Stop", context: .init(hostPID: 9, tty: "/dev/ttys001", environment: ["A_ID": "x"])),
        ]
        let capture = try await capture(envelopes, mode: .full)
        #expect(capture.eventCount == 2)

        let url = try capture.write(toDirectory: directory.url)
        #expect(url.lastPathComponent.hasSuffix(".capture.jsonl"))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)

        let provider = RecordingProvider(agent: .codex)
        _ = try await FixtureReplayer.replay(contentsOf: url, into: EventRouter(providers: [provider]))
        #expect(await provider.received == envelopes)
    }

    @Test("a redacted capture keeps structure but no freeform text")
    func redaction() async throws {
        let payload = """
        {"session_id":"abc-123","hook_event_name":"PostToolUse","model":"some-model[1m]","turn":3,
         "ok":true,"none":null,"cwd":"/Users/secret/project","prompt":"secret plan",
         "status":"secret with spaces","new_field":"secret","session_name":"secret",
         "tool_input":{"command":"echo secret","api_key":"sk-secret"},
         "answers":{"Is this secret?":["secret"]}}
        """
        let capture = try await capture([
            makeEnvelope(payload: payload, context: .init(
                hostPID: 9, cwd: "/Users/secret/project", tty: "/dev/ttys001",
                environment: ["HOST_SESSION_ID": "local_1", "OTHER": "secret"]
            )),
            makeEnvelope(payload: "{malformed secret"),
        ], mode: .redacted)

        let text = String(decoding: capture.jsonl, as: UTF8.self)
        #expect(!text.contains("secret"))

        let lines = capture.jsonl.split(separator: HookWire.newline)
        let redacted = try HookWire.decode(lines[0])
        #expect(redacted.payloadJSON == #"""
        {"answers":{"<redacted:15>":["<redacted:6>"]},"cwd":"<redacted:21>",\#
        "hook_event_name":"PostToolUse","model":"some-model[1m]","new_field":"<redacted:6>",\#
        "none":null,"ok":true,"prompt":"<redacted:11>","session_id":"abc-123","session_name":"<redacted:6>",\#
        "status":"<redacted:18>","tool_input":{"api_key":"<redacted:9>","command":"<redacted:11>"},"turn":3}
        """#)
        #expect(redacted.context == HookContext(
            hostPID: 9, cwd: "<redacted:21>", tty: "/dev/ttys001",
            environment: ["HOST_SESSION_ID": "local_1", "OTHER": "<redacted:6>"]
        ))
        let malformed = Data(try HookWire.decode(lines[1]).payloadJSON.utf8)
        #expect(throws: (any Error).self) { try JSONSerialization.jsonObject(with: malformed) }
    }

    @Test("drops the oldest events beyond the size limit")
    func boundedCapture() async throws {
        let envelopes = (0..<10).map { makeEnvelope("event-\($0)") }
        let lineSize = try HookWire.encodeLine(envelopes[0]).count
        let recorder = EventRecorder(maxBytes: lineSize * 3)
        let capture = try await capture(envelopes, mode: .full, recorder: recorder)
        #expect(capture.eventCount == 3)
        #expect(capture.droppedCount == 7)
        #expect(String(decoding: capture.jsonl, as: UTF8.self).contains("event-9"))
    }

    @Test("allows one capture at a time and retains nothing outside of it")
    func captureLifecycle() async throws {
        let recorder = EventRecorder()
        await recorder.record(makeEnvelope("before"))
        let running = Task { try await recorder.capture(for: .seconds(60)) }
        while !(await recorder.isCapturing) { await Task.yield() }
        await #expect(throws: TransportError.captureInProgress) { try await recorder.capture() }
        running.cancel()
        #expect(try await running.value.eventCount == 0)
        #expect(await !recorder.isCapturing)
    }
}
