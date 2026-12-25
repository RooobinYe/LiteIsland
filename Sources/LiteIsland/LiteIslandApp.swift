import LiteIslandCore
import SwiftUI

@main
struct LiteIslandApp: App {
    var body: some Scene {
        MenuBarExtra("LiteIsland", systemImage: "sparkle") {
            Text("LiteIsland (Skeleton)")
            Divider()
            Button("Quit LiteIsland") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
