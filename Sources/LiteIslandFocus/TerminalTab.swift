/// Selects the tab or split that runs on a TTY.
///
/// The TTY identifies a tab in any terminal, but only the terminal itself can select it, and
/// each one scripts that differently. Supporting another terminal takes one more entry here.
enum TerminalTab {
    /// - Parameter app: Bundle identifier of the terminal.
    /// - Returns: `nil` for a terminal without a script. The command fails if there is no such tab.
    static func select(tty: String, in app: String) -> Command? {
        scripts[app].map { .appleScript($0, arguments: [tty]) }
    }

    /// Scripts by bundle identifier. `tell` would launch a terminal that has quit, so every script
    /// has to check first. A script's variable must not be called `tty`, which would
    /// refer to the property of the same name.
    static let scripts: [String: StaticString] = [
        // The `tty` property was added in Ghostty 1.4.
        "com.mitchellh.ghostty": """
            on run argv
                set targetTTY to item 1 of argv
                if application id "com.mitchellh.ghostty" is not running then error "Not running"
                tell application id "com.mitchellh.ghostty"
                    focus (first terminal whose tty is targetTTY)
                end tell
            end run
            """,
    ]
}
