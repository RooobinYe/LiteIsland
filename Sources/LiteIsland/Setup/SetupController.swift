import AppKit
import LiteIslandCore
import LiteIslandFocus
import LiteIslandUI
import SwiftUI

/// Runs the Setup & Status window and guides the user through System Settings.
@MainActor
final class SetupController: NSObject, NSWindowDelegate {
    private static let completedKey = "setupCompleted"

    private let model = SetupModel(names: [
        .automation: "Automation",
        .systemControl: SystemControlPermission.name,
    ])
    private let sendTestCard: () -> Void
    private let onClose: () -> Void
    private lazy var window = makeWindow()
    private lazy var guidePanel = GuidePanel(
        onFrame: { [weak self] in self?.updateGuide() },
        onDrop: { [weak self] in self?.systemControlGuide.hasDropped = true },
        onBack: { [weak self] in self?.leaveSettings() }
    )
    private var systemControlGuide = SystemControlPermission.Guide()
    /// Watches permissions, but only while the window is open.
    private var watcher: Task<Void, Never>?
    /// macOS is presenting its Automation prompt.
    private var isAsking = false
    private var isChecking = false
    private var hasSeenSettings = false

    init(sendTestCard: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.sendTestCard = sendTestCard
        self.onClose = onClose
    }

    static var isCompleted: Bool { UserDefaults.standard.bool(forKey: completedKey) }

    func show() {
        if !window.isVisible {
            model.step = Self.isCompleted ? .permissions : .welcome
            window.center()
            watcher = Task { [weak self] in
                while !Task.isCancelled, let self {
                    refresh()
                    try? await Task.sleep(for: permissionInProgress == nil ? .seconds(1) : .milliseconds(250))
                }
            }
        }
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        watcher?.cancel()
        leaveSettings(returning: false)
        onClose()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true
        )
        window.title = "LiteIsland Setup"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.delegate = self

        let content = NSHostingView(rootView: SetupView(model: model, actions: SetupActions(
            allow: { [weak self] in self?.allow($0) },
            // Connecting arrives together with the first provider.
            setConnected: { _, _ in },
            sendTestCard: sendTestCard,
            finish: { [weak self] in self?.window.close() }
        )).ignoresSafeArea())
        let backdrop = NSVisualEffectView()
        backdrop.material = .underWindowBackground
        content.autoresizingMask = [.width, .height]
        backdrop.addSubview(content)
        window.contentView = backdrop
        window.setContentSize(content.fittingSize)
        return window
    }

    // MARK: - Permissions

    private var permissionInProgress: SetupPermission? {
        SetupPermission.allCases.first { model.state(of: $0) == .inProgress }
    }

    private func allow(_ permission: SetupPermission) {
        if permissionInProgress != permission { leaveSettings(returning: false) }
        model.permissions[permission] = .inProgress
        hasSeenSettings = false
        let pane = switch permission {
        case .automation: "Privacy_Automation"
        case .systemControl: "Privacy_Accessibility"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
        guard permission == .automation, !isAsking, let terminal = AutomationPermission.terminal else { return }
        isAsking = true
        Task {
            // LiteIsland is only listed in System Settings once it has asked.
            _ = await AutomationPermission.status(for: terminal, asking: true)
            isAsking = false
        }
    }

    /// Gives up on the permission in progress. Its real state follows with the next refresh.
    private func leaveSettings(returning: Bool = true) {
        if let permissionInProgress { model.permissions[permissionInProgress] = .needed }
        guidePanel.hide()
        if returning { show() }
    }

    private func refresh() {
        guard model.step == .permissions else { return leaveSettings(returning: false) }
        update(.systemControl, to: SystemControlPermission.isGranted ? .granted : .needed)
        if !isAsking, !isChecking {
            isChecking = true
            // macOS answers no check while its prompt is open, so the guide must not wait for one.
            Task {
                update(.automation, to: await automationState())
                isChecking = false
            }
        }
        if permissionInProgress != nil {
            if SettingsWindows.isRunning {
                hasSeenSettings = true
            } else if hasSeenSettings {
                // The user quit System Settings without finishing.
                leaveSettings()
            }
        }
        updateGuide()
    }

    private func update(_ permission: SetupPermission, to state: PermissionState) {
        let wasInProgress = model.state(of: permission) == .inProgress
        // Until it is granted, the permission in progress stays with System Settings.
        if wasInProgress, state != .granted { return }
        if model.permissions[permission] != state { model.permissions[permission] = state }
        guard wasInProgress else { return }
        guidePanel.hide()
        show()
        guard model.isFullyPermitted else { return }
        Task {
            // Leaves a moment to see that it worked.
            try? await Task.sleep(for: .seconds(1))
            if model.step == .permissions { model.step = .agents }
        }
    }

    private func automationState() async -> PermissionState {
        guard let terminal = AutomationPermission.terminal else { return .blocked("No supported terminal is installed.") }
        return switch await AutomationPermission.status(for: terminal) {
        case .granted: .granted
        case .denied, .undetermined: .needed
        case .notRunning: .blocked("Open \(Self.name(of: terminal)) first, so that macOS can ask.")
        }
    }

    private func updateGuide() {
        guard permissionInProgress != nil, let settings = SettingsWindows.frontmost(),
              let guide = currentGuide(for: settings)
        else { return guidePanel.hide() }
        guidePanel.show(guide, beside: settings)
    }

    private func currentGuide(for settings: SettingsWindows) -> PermissionGuide? {
        switch permissionInProgress {
        case .automation:
            return PermissionGuide(title: model.name(of: .automation), steps: [
                .init("Click **Allow** in the macOS prompt"),
                .init("If there is no prompt, turn on **\(terminalName)** below **LiteIsland** in the list"),
            ], current: isAsking ? 0 : 1)
        case .systemControl:
            // Older systems only need a switch turned on.
            guard #available(macOS 27.3, *) else { return nil }
            return systemControlGuide.advance(to: settings.dialog)
        case nil:
            return nil
        }
    }

    private lazy var terminalName = AutomationPermission.terminal.map { Self.name(of: $0) } ?? ""

    private static func name(of app: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)?
            .deletingPathExtension().lastPathComponent ?? app
    }
}
