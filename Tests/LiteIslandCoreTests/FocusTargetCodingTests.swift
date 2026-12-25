import Foundation
import Testing
@testable import LiteIslandCore

@Suite("FocusTarget coding")
struct FocusTargetCodingTests {
    @Test("encodes as a flat object tagged with its kind")
    func flatShape() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        let terminal = try encoder.encode(FocusTarget.terminal(.init(tty: "/dev/ttys003", hostPID: 42)))
        #expect(String(decoding: terminal, as: UTF8.self)
            == #"{"hostPID":42,"kind":"terminal","tty":"/dev/ttys003"}"#)

        let desktop = try encoder.encode(FocusTarget.desktopApp(bundleIdentifier: "com.example.app"))
        #expect(String(decoding: desktop, as: UTF8.self)
            == #"{"bundleIdentifier":"com.example.app","kind":"desktopApp"}"#)
    }

    @Test("round-trips every field", arguments: [
        FocusTarget.desktopApp(bundleIdentifier: "com.example.app", windowHint: "LiteIsland"),
        .terminal(.init(
            program: "ghostty", bundleIdentifier: "com.mitchellh.ghostty", tty: "/dev/ttys001",
            tmuxPane: "%4", tmuxSocket: "/tmp/tmux-501/default", ghosttySurfaceID: "A1", hostPID: 7
        )),
        .terminal(.init()),
    ])
    func roundTrip(target: FocusTarget) throws {
        let data = try JSONEncoder().encode(target)
        #expect(try JSONDecoder().decode(FocusTarget.self, from: data) == target)
    }
}
