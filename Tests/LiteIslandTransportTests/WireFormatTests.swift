import Foundation
import LiteIslandCore
import Testing
@testable import LiteIslandTransport

@Suite("Wire format")
struct WireFormatTests {
    @Test("encodes one line with millisecond timestamps")
    func encodedShape() throws {
        let line = try HookWire.encodeLine(makeEnvelope(payload: "{\"a\":\n1}"))
        #expect(String(decoding: line, as: UTF8.self) == #"""
        {"agent":"codex","capturedAt":1766650000000,"eventName":"Stop","payloadJSON":"{\"a\":\n1}"}

        """#)
        #expect(try HookWire.decode(line.dropLast()) == makeEnvelope(payload: "{\"a\":\n1}"))
    }

    @Test("refuses to encode a line over the limit")
    func oversizedEnvelope() {
        // Fits as a payload, but not once its quotes are escaped inside the envelope.
        let payload = String(repeating: "\"", count: HookWire.maxLineBytes - 1024)
        #expect(throws: TransportError.lineTooLong) {
            try HookWire.encodeLine(makeEnvelope(payload: payload))
        }
    }

    private func frame(_ chunks: [String], limit: Int) -> (lines: [String], oversized: Int) {
        var framer = LineFramer(maxLineBytes: limit)
        let lines = chunks.flatMap { framer.append(Data($0.utf8)) }
        return (lines.map { String(decoding: $0, as: UTF8.self) }, framer.oversizedLineCount)
    }

    @Test("reassembles lines split across reads and skips blank ones")
    func splitLines() {
        let result = frame(["ab", "c\n\nde", "\n", "f\ng\nunterminated"], limit: 16)
        #expect(result.lines == ["abc", "de", "f", "g"])
        #expect(result.oversized == 0)
    }

    @Test("accepts a line exactly at the limit")
    func lineAtLimit() {
        let result = frame(["1234\n12345\n"], limit: 4)
        #expect(result.lines == ["1234"])
        #expect(result.oversized == 1)
    }

    @Test("discards an oversized line once and recovers at the next newline")
    func oversizedLine() {
        let result = frame(["123", "456", "789", "0\nok\n"], limit: 4)
        #expect(result.lines == ["ok"])
        #expect(result.oversized == 1)
    }
}
