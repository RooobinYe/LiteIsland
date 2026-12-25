import Foundation
import Testing
@testable import LiteIslandFocus

@Suite("Commands")
struct CommandTests {
    static let trickyValues = [
        "/Users/me/My Repo",
        #"it's "quoted""#,
        #"back\slash\"#,
        "two\nlines",
        #"" & (do shell script "exit 1") & ""#,
        "$(exit 1); `exit 1`",
        "-e",
        "--",
        "",
        "名前 🏝️",
    ]

    /// Runs the real `osascript`, but no script that talks to another app.
    @Test("a script receives dynamic values unchanged", arguments: trickyValues)
    func scriptArgument(value: String) throws {
        let script = Command.appleScript("on run argv\nreturn item 1 of argv\nend run", arguments: [value])
        #expect(script.arguments.last == value)
        #expect(try output(of: script) == value + "\n")
    }

    @Test("a tab script only ever differs in its last argument", arguments: trickyValues)
    func tabScripts(value: String) throws {
        for app in TerminalTab.scripts.keys {
            let command = try #require(TerminalTab.select(tty: value, in: app))
            let other = try #require(TerminalTab.select(tty: "/dev/ttys001", in: app))
            #expect(command.arguments.dropLast() == other.arguments.dropLast())
            #expect(command.arguments.last == value)
            // A typo here would silently turn every exact jump into a plain activation.
            #expect(command.arguments[1].contains(#"tell application id "\#(app)""#))
            #expect(command.arguments[1].contains(#"if application id "\#(app)" is not running then error"#))
        }
    }

    @Test("a succeeding program succeeds")
    func success() async {
        #expect(await Command(executable: "/usr/bin/true", arguments: []).run())
    }

    @Test("a failing or missing program does not succeed")
    func failure() async {
        #expect(await Command(executable: "/usr/bin/false", arguments: []).run() == false)
        #expect(await Command(executable: "/nonexistent", arguments: []).run() == false)
        #expect(await Command.appleScript("error \"No such tab\"", arguments: []).run() == false)
    }

    @Test("a hanging program is stopped, even if it ignores requests to quit", .timeLimit(.minutes(1)))
    func timeout() async {
        let command = Command(executable: "/bin/bash", arguments: ["-c", "trap '' TERM; sleep 3; exit 0"])
        let start = ContinuousClock.now
        #expect(await command.run(timeout: .milliseconds(200)) == false)
        #expect(.now - start < .seconds(2))
    }

    private func output(of command: Command) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: command.executable)
        process.arguments = command.arguments
        process.standardOutput = output
        try process.run()
        return String(decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    }
}
