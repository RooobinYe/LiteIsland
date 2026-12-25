import AppKit
import LiteIslandUI

/// Accessibility. macOS 27 renamed it, and 27.3 replaced its switch with a longer procedure.
enum SystemControlPermission {
    /// The first check after a launch also puts LiteIsland under Recently Requested for a while.
    static var isGranted: Bool {
        // Since macOS 27.3, access to a single app counts as well unless asked for all of them.
        guard let target = constant("kAXTrustedCheckOptionTargetBundleIdentifier"),
              let all = constant("kAXTrustedCheckTargetAllApplications")
        else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions([target: all] as CFDictionary)
    }

    /// Finds a public constant at run time, because the SDK only has it since Xcode 27.3.
    private static func constant(_ name: String) -> CFString? {
        let everyLibrary = UnsafeMutableRawPointer(bitPattern: -2)
        return dlsym(everyLibrary, name)?.load(as: CFString.self)
    }

    static var name: String {
        if #available(macOS 27.3, *) {
            "System & App Protection Override"
        } else if #available(macOS 27, *) {
            "Device Control and Data Access"
        } else {
            "Accessibility"
        }
    }

    /// Follows the user through System Settings.
    struct Guide {
        /// The user has dragged LiteIsland into the file dialog.
        var hasDropped = false
        /// LiteIsland was not under Recently Requested. The steps stay the same after the file dialog has closed.
        private var usesFileChooser = false

        mutating func advance(to dialog: SettingsWindows.Dialog?) -> PermissionGuide {
            if dialog == .fileChooser { usesFileChooser = true } else { hasDropped = false }
            if dialog == nil { usesFileChooser = false }

            let choice: [PermissionGuide.Step] = usesFileChooser ? [
                .init("Drag **LiteIsland** into the file list", offersApp: dialog == .fileChooser),
                .init("Click **Add**"),
            ] : [
                .init("Choose **LiteIsland** under **Recently Requested**, or **Choose App…** if it is not there"),
            ]
            let current = switch dialog {
            case nil: 0
            case .fileChooser: hasDropped ? 2 : 1
            case .accessChoice: choice.count + 1
            case .warnings: choice.count + 2
            case .authentication: choice.count + 3
            }
            return PermissionGuide(title: name, steps: [.init("Click **+** below the app list")] + choice + [
                .init("Click **Override System Protections**"),
                .init("Read and click **OK** for each warning, then click **Allow System & App Protection Override**"),
                .init("Use **Touch ID**, or click **Use Password…**, enter your password and click **Modify Settings**"),
            ], current: current)
        }
    }
}
