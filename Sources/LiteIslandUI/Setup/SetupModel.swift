import LiteIslandCore
import Observation

public enum SetupStep: Int, CaseIterable, Sendable {
    case welcome, permissions, agents
}

public enum SetupPermission: CaseIterable, Sendable {
    /// Lets LiteIsland select a terminal tab.
    case automation
    /// Accessibility, under whichever name the running system uses.
    case systemControl

    /// Setup counts as complete without it.
    public var isOptional: Bool { self == .systemControl }
}

public enum PermissionState: Hashable, Sendable {
    case needed
    /// Cannot be requested right now, for the given reason.
    case blocked(String)
    /// The user is busy with it in System Settings.
    case inProgress
    case granted
}

/// How an agent's hooks relate to LiteIsland, without saying anything about the agent itself.
public enum AgentConnection: Hashable, Sendable {
    /// LiteIsland has no provider for the agent yet.
    case unavailable
    case notDetected
    /// - Parameter path: What connecting writes to.
    case ready(path: String)
    /// - Parameter notice: What the user has to know right after connecting, shown instead of the path.
    case connected(path: String, notice: String? = nil)
    /// Connecting or disconnecting did not work, and can be tried again.
    case failed(path: String, isConnected: Bool)
}

/// View state of the Setup & Status window.
@MainActor @Observable
public final class SetupModel {
    public var step: SetupStep
    /// What System Settings calls each permission.
    private let names: [SetupPermission: String]
    public var permissions: [SetupPermission: PermissionState]
    public var agents: [AgentKind: AgentConnection]

    public init(
        step: SetupStep = .welcome,
        names: [SetupPermission: String],
        permissions: [SetupPermission: PermissionState] = [:],
        agents: [AgentKind: AgentConnection] = [:]
    ) {
        self.step = step
        self.names = names
        self.permissions = permissions
        self.agents = agents
    }

    public func name(of permission: SetupPermission) -> String { names[permission] ?? "" }

    public func state(of permission: SetupPermission) -> PermissionState {
        permissions[permission] ?? .needed
    }

    /// The permission that the user is busy with in System Settings.
    public var permissionInProgress: SetupPermission? {
        SetupPermission.allCases.first { state(of: $0) == .inProgress }
    }

    /// Takes over the state that macOS reports.
    ///
    /// The permission in progress stays with System Settings until it is granted, or until it can
    /// no longer be requested.
    /// - Returns: Whether this ended the permission in progress.
    public func update(_ permission: SetupPermission, to state: PermissionState) -> Bool {
        let wasInProgress = permission == permissionInProgress
        if wasInProgress, state == .needed { return false }
        if permissions[permission] != state { permissions[permission] = state }
        return wasInProgress
    }

    /// Whether everything but the optional permissions is granted.
    public var hasRequiredPermissions: Bool {
        SetupPermission.allCases.allSatisfy { $0.isOptional || state(of: $0) == .granted }
    }
}

/// What the setup window asks the app to do.
public struct SetupActions {
    var allow: (SetupPermission) -> Void
    var setConnected: (AgentKind, Bool) -> Void
    var sendTestCard: () -> Void
    var finish: () -> Void

    public init(
        allow: @escaping (SetupPermission) -> Void,
        setConnected: @escaping (AgentKind, Bool) -> Void,
        sendTestCard: @escaping () -> Void,
        finish: @escaping () -> Void
    ) {
        self.allow = allow
        self.setConnected = setConnected
        self.sendTestCard = sendTestCard
        self.finish = finish
    }
}
