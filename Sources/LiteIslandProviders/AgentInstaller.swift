import LiteIslandCore

/// Connects LiteIsland to one agent and undoes it again. Installing twice changes nothing.
public protocol AgentInstaller: Sendable {
    var agent: AgentKind { get }
    /// The file or folder that installing writes to, as shown to the user.
    var path: String { get }
    /// What the user has to know right after connecting.
    var notice: String? { get }
    /// Whether the agent itself is on this Mac.
    var isAgentPresent: Bool { get }
    var isInstalled: Bool { get }

    func install() throws
    /// Removes only what `install` added.
    func uninstall() throws
}
