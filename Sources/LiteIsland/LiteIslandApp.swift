import ServiceManagement
import SwiftUI

@main
struct LiteIslandApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(coordinator: delegate.coordinator)
        } label: {
            Image(nsImage: .menuBarIcon)
        }
    }
}

private struct MenuContent: View {
    let coordinator: IslandCoordinator
    @State private var loginItem = SMAppService.mainApp.status

    var body: some View {
        Button("Setup & Status…") { coordinator.showSetup() }
        Toggle("Launch at Login", isOn: Binding { loginItem == .enabled } set: { setLaunchesAtLogin($0) })
            // Only an app bundle can be a login item.
            .disabled(Bundle.main.bundleIdentifier == nil)
            // The user can change it in System Settings as well, so it is read whenever the menu opens.
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
                loginItem = SMAppService.mainApp.status
            }
        Button(coordinator.isCapturing ? "Capturing Live Events…" : "Capture 30s of Live Events") {
            Task { await coordinator.captureEvents() }
        }
        .disabled(!coordinator.canCapture)
        if !coordinator.drift.isEmpty {
            Menu("Schema Drift (\(coordinator.drift.count))") {
                ForEach(coordinator.drift) { event in
                    Text("\(event.agent.displayName) \(event.eventName): \(event.detail)")
                }
            }
        }
        Divider()
        Button("Quit LiteIsland") { NSApplication.shared.terminate(nil) }
    }

    private func setLaunchesAtLogin(_ launches: Bool) {
        var failure: (any Error)?
        do {
            try launches ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            failure = error
        }
        loginItem = SMAppService.mainApp.status
        if launches, loginItem == .requiresApproval {
            // Turned off in System Settings, which is also the only place to turn it on again.
            SMAppService.openSystemSettingsLoginItems()
        } else if let failure {
            NSApplication.shared.activate()
            NSApplication.shared.presentError(failure)
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = IslandCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` starts the bare executable, without the Info.plist that sets LSUIElement.
        NSApplication.shared.setActivationPolicy(.accessory)
        coordinator.start(replaying: Self.fixtureURL)
    }

    /// `LiteIsland --replay <fixture.jsonl>` shows recorded sessions instead of live ones.
    private static var fixtureURL: URL? {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--replay"), arguments.indices.contains(flag + 1)
        else { return nil }
        return URL(filePath: arguments[flag + 1])
    }
}
