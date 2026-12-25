import Foundation
import LiteIslandCore
import LiteIslandProviders
import LiteIslandUI
import os

/// Connects agents through their installers, and tells the setup window how each one stands.
@MainActor
struct AgentConnections {
    private static let logger = Logger(subsystem: "com.rooobinye.liteisland", category: "setup")

    private let installers: [AgentKind: any AgentInstaller]

    init(installers: [any AgentInstaller] = [
        ClaudeInstaller(bridge: bridge), CodexInstaller(bridge: bridge), AntigravityInstaller(bridge: bridge),
        PiInstaller(),
    ]) {
        self.installers = Dictionary(uniqueKeysWithValues: installers.map { ($0.agent, $0) })
    }

    /// Inside the app bundle, or next to the bare executable that `swift run` starts.
    private static var bridge: URL {
        let folder = Bundle.main.executableURL?.deletingLastPathComponent() ?? .currentDirectory()
        let helper = folder.deletingLastPathComponent().appending(path: "Helpers/liteisland-bridge")
        return FileManager.default.fileExists(atPath: helper.path(percentEncoded: false))
            ? helper : folder.appending(path: "liteisland-bridge")
    }

    var states: [AgentKind: AgentConnection] { installers.mapValues(Self.state) }

    /// - Returns: The resulting state, with whatever the user should know about it.
    func set(_ agent: AgentKind, connected: Bool) -> AgentConnection {
        guard let installer = installers[agent] else { return .unavailable }
        do {
            try connected ? installer.install() : installer.uninstall()
        } catch {
            Self.logger.error("Cannot change the \(agent.rawValue, privacy: .public) hooks: \(error)")
            return .failed(path: installer.path, isConnected: installer.isInstalled)
        }
        guard connected, let notice = installer.notice else { return Self.state(of: installer) }
        return .connected(path: installer.path, notice: notice)
    }

    /// Brings the hooks of connected agents up to date with this version of LiteIsland.
    func refresh() {
        for installer in installers.values where installer.isInstalled {
            _ = set(installer.agent, connected: true)
        }
    }

    private static func state(of installer: any AgentInstaller) -> AgentConnection {
        if installer.isInstalled { return .connected(path: installer.path) }
        return installer.isAgentPresent ? .ready(path: installer.path) : .notDetected
    }
}
