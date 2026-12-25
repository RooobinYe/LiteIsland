import AppKit

/// Permission to select tabs in a terminal, which macOS grants per controlled app.
public enum AutomationPermission: Sendable {
    case granted
    case denied
    /// macOS has not asked the user yet.
    case undetermined
    /// Unknown, because macOS only answers while the terminal is running.
    case notRunning

    /// The installed terminal whose tabs can be selected, by bundle identifier.
    @MainActor
    public static var terminal: String? {
        TerminalTab.scripts.keys.sorted().first {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        }
    }

    /// - Parameter asking: Presents the system's prompt if needed, and waits for its answer.
    @concurrent
    public static func status(for terminal: String, asking: Bool = false) async -> AutomationPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: terminal)
        let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, asking)
        return switch Int(status) {
        case Int(noErr): .granted
        case procNotFound: .notRunning
        case errAEEventWouldRequireUserConsent: .undetermined
        default: .denied
        }
    }
}
