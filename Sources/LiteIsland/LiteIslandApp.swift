import ServiceManagement
import SwiftUI

@main
struct LiteIslandApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("LiteIsland", systemImage: "sparkle") {
            MenuContent(coordinator: delegate.coordinator)
        }
    }
}

private struct MenuContent: View {
    let coordinator: IslandCoordinator
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Button("Setup & Status…") { coordinator.showSetup() }
        Toggle("Launch at Login", isOn: $launchesAtLogin)
            // Only an app bundle can be a login item.
            .disabled(Bundle.main.bundleIdentifier == nil)
            .onChange(of: launchesAtLogin) { _, launches in
                try? launches ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                launchesAtLogin = SMAppService.mainApp.status == .enabled
            }
        Button(coordinator.isCapturing ? "Capturing Live Events…" : "Capture 30s of Live Events") {
            Task { await coordinator.captureEvents() }
        }
        .disabled(!coordinator.canCapture)
        Divider()
        Button("Quit LiteIsland") { NSApplication.shared.terminate(nil) }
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
