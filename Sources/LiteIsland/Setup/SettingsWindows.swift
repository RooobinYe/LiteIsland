import AppKit

/// Where System Settings has its windows. This reads no window titles or contents, which would
/// need Screen Recording.
struct SettingsWindows: Equatable {
    /// Front to back, in global coordinates with a top-left origin. Dialogs come before the main window.
    var frames: [CGRect]

    static let bundleIdentifier = "com.apple.systempreferences"

    @MainActor
    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    /// `nil` unless System Settings is in front and has a window. A macOS prompt becomes the
    /// frontmost app, but leaves the menu bar to the app below it.
    ///
    /// Stays on the main thread: macOS stalls for half a second when one thread reads window
    /// positions while another moves a window.
    @MainActor
    static func frontmost() -> SettingsWindows? {
        guard let app = NSWorkspace.shared.menuBarOwningApplication, app.bundleIdentifier == bundleIdentifier
        else { return nil }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[CFString: Any]] ?? []
        return SettingsWindows(windows, of: app.processIdentifier)
    }

    /// - Parameter windows: The window list of `CGWindowListCopyWindowInfo`.
    init?(_ windows: [[CFString: Any]], of app: pid_t) {
        frames = windows.compactMap { window in
            guard window[kCGWindowOwnerPID] as? pid_t == app,
                  // The file dialog is modal and thus on a higher layer than the main window. Menus
                  // are even higher and not a step of their own.
                  let layer = window[kCGWindowLayer] as? Int, layer <= NSWindow.Level.modalPanel.rawValue,
                  let bounds = window[kCGWindowBounds] as? NSDictionary
            else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        if frames.isEmpty { return nil }
    }

    init(frames: [CGRect]) { self.frames = frames }

    /// The step that a dialog in front of the main window belongs to, judged by its size alone.
    enum Dialog {
        case fileChooser, accessChoice, warnings, authentication
    }

    var dialog: Dialog? {
        guard frames.count > 1, let size = frames.first?.size else { return nil }
        return switch size.width {
        case ..<400: .authentication
        case 700...: .fileChooser
        default: size.height < 450 ? .accessChoice : .warnings
        }
    }

    /// Places the guide to the right of all windows, or to the left where the display ends,
    /// centered on the main window. Without room on either side, it covers as little as possible
    /// of the front window.
    func guideOrigin(size: CGSize, display: CGRect) -> CGPoint {
        let gap: CGFloat = 8
        // Giving up the gap beats changing sides whenever a dialog opens.
        func right(of edge: CGFloat) -> CGFloat { min(edge + gap, display.maxX - size.width) }
        func left(of edge: CGFloat) -> CGFloat { max(edge - gap - size.width, display.minX) }

        let front = frames.first ?? .zero
        let all = frames.reduce(front) { $0.union($1) }
        let x = if right(of: all.maxX) >= all.maxX {
            right(of: all.maxX)
        } else if left(of: all.minX) + size.width <= all.minX {
            left(of: all.minX)
        } else if front.maxX - right(of: front.maxX) <= left(of: front.minX) + size.width - front.minX {
            right(of: front.maxX)
        } else {
            left(of: front.minX)
        }
        return CGPoint(x: x, y: (frames.last?.midY ?? 0) - size.height / 2)
    }
}
