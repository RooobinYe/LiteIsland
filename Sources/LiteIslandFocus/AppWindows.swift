import ApplicationServices

/// Picks one of another app's windows through Accessibility. Does nothing without that
/// permission, and never prompts for it.
enum AppWindows {
    /// Runs off the main actor because every call waits for the other app.
    @concurrent
    static func raise(titleContaining title: String, of process: pid_t) async {
        guard AXIsProcessTrusted() else { return }
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, 1)
        guard let windows = value(of: kAXWindowsAttribute, in: app) as? [AXUIElement],
              let window = windows.first(where: {
                  (value(of: kAXTitleAttribute, in: $0) as? String)?.localizedCaseInsensitiveContains(title) == true
              })
        else { return }
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private static func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value
    }
}
