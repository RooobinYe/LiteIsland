import SwiftUI

@main
struct LiteIslandApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("LiteIsland", systemImage: "sparkle") {
            Button("Quit LiteIsland") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = IslandCoordinator()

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
