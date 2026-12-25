/// Terminals that can select the tab or split running on a given TTY.
enum TerminalApp: String, CaseIterable {
    case ghostty = "com.mitchellh.ghostty"
    case iTerm = "com.googlecode.iterm2"
    case appleTerminal = "com.apple.Terminal"

    var bundleIdentifier: String { rawValue }

    /// - Parameter program: Value of `TERM_PROGRAM`.
    init?(program: String) {
        switch program {
        case "ghostty": self = .ghostty
        case "iTerm.app": self = .iTerm
        case "Apple_Terminal": self = .appleTerminal
        default: return nil
        }
    }

    /// Selects the tab but leaves activating the app to the caller. Fails if there is no such tab.
    func selectTab(tty: String) -> Command {
        .appleScript(selectTabScript, arguments: [tty])
    }

    /// The variable must not be called `tty`, which would refer to the property of the same name.
    private var selectTabScript: StaticString {
        switch self {
        case .ghostty:
            """
            on run argv
                set targetTTY to item 1 of argv
                tell application id "com.mitchellh.ghostty"
                    focus (first terminal whose tty is targetTTY)
                end tell
            end run
            """
        case .iTerm:
            """
            on run argv
                set targetTTY to item 1 of argv
                tell application id "com.googlecode.iterm2"
                    repeat with aWindow in windows
                        repeat with aTab in tabs of aWindow
                            repeat with aSession in sessions of aTab
                                if tty of aSession is targetTTY then
                                    if miniaturized of aWindow then set miniaturized of aWindow to false
                                    select aWindow
                                    select aTab
                                    select aSession
                                    return
                                end if
                            end repeat
                        end repeat
                    end repeat
                end tell
                error "No such tab"
            end run
            """
        case .appleTerminal:
            // Terminal can keep an invisible window whose tabs cannot be read, hence the `try`.
            """
            on run argv
                set targetTTY to item 1 of argv
                tell application id "com.apple.Terminal"
                    repeat with aWindow in windows
                        try
                            repeat with aTab in tabs of aWindow
                                if tty of aTab is targetTTY then
                                    if miniaturized of aWindow then set miniaturized of aWindow to false
                                    set selected tab of aWindow to aTab
                                    set index of aWindow to 1
                                    return
                                end if
                            end repeat
                        end try
                    end repeat
                end tell
                error "No such tab"
            end run
            """
        }
    }
}
