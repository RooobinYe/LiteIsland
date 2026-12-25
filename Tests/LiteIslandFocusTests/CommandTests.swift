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
    func scriptArgument(value: String) async {
        let script = Command.appleScript("on run argv\nreturn item 1 of argv\nend run", arguments: [value])
        #expect(script.arguments.last == value)
        #expect(await script.run() == value + "\n")
    }

    @Test("a tab script only ever differs in its last argument", arguments: trickyValues)
    func tabScripts(value: String) throws {
        for app in TerminalTab.scripts.keys {
            let command = try #require(TerminalTab.select(tty: value, in: app))
            let other = try #require(TerminalTab.select(tty: "/dev/ttys001", in: app))
            #expect(command.arguments.dropLast() == other.arguments.dropLast())
            #expect(command.arguments.last == value)
            // A typo here would silently turn every exact jump into a plain activation.
            #expect(command.arguments[1].contains(#"application id "\#(app)""#))
        }
    }

    @Test("a failing or missing program has no output")
    func failure() async {
        #expect(await Command(executable: "/usr/bin/false", arguments: []).run() == nil)
        #expect(await Command(executable: "/nonexistent", arguments: []).run() == nil)
        #expect(await Command.appleScript("error \"No such tab\"", arguments: []).run() == nil)
    }

    @Test("a hanging program is stopped")
    func timeout() async {
        let start = ContinuousClock.now
        let output = await Command(executable: "/bin/sleep", arguments: ["30"]).run(timeout: .milliseconds(100))
        #expect(output == nil)
        #expect(.now - start < .seconds(5))
    }
}
