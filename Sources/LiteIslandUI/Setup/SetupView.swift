import AppKit
import LiteIslandCore
import SwiftUI

/// Measurements of the setup window, modelled on Skydive's.
enum SetupMetrics {
    static let windowSize = CGSize(width: 600, height: 600)
    static let cardWidth: CGFloat = 500
    static let cardCornerRadius: CGFloat = 22

    static func background(_ colorScheme: ColorScheme) -> Color {
        Color(white: colorScheme == .dark ? 0.13 : 0.88)
    }
}

/// The three setup steps: Welcome, Permissions, Agents.
public struct SetupView: View {
    private let model: SetupModel
    private let actions: SetupActions
    @Environment(\.colorScheme) private var colorScheme

    public init(model: SetupModel, actions: SetupActions) {
        self.model = model
        self.actions = actions
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            page
                .id(model.step)
                .transition(.opacity)
                .frame(maxHeight: .infinity, alignment: .top)
            navigation.padding(12)
        }
        .frame(width: SetupMetrics.windowSize.width, height: SetupMetrics.windowSize.height)
        .background(SetupMetrics.background(colorScheme).opacity(0.85))
        .animation(.smooth(duration: 0.35), value: model.step)
        .animation(.smooth(duration: 0.35), value: model.permissions)
    }

    @ViewBuilder private var page: some View {
        switch model.step {
        case .welcome:
            SetupPage(
                title: "Welcome to LiteIsland",
                subtitle: "Monitor \(agentNames) from your notch.\nClick any card to jump straight back."
            ) {
                MiniatureNotch()
            } content: {
                EmptyView()
            }
        case .permissions:
            SetupPage(
                title: "LiteIsland works with macOS",
                subtitle: "Allow Automation in System Settings to jump to the exact terminal tab.",
                footnote: "LiteIsland never asks for Screen Recording. Without these permissions, "
                    + "a click still brings the right app to the front."
            ) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/System/Applications/System Settings.app"))
                    .resizable()
                    .frame(width: 66, height: 66)
                    .padding(.top, 46)
            } content: {
                ForEach(SetupPermission.allCases, id: \.self) { permission in
                    PermissionCard(
                        permission: permission,
                        name: model.name(of: permission),
                        state: model.state(of: permission)
                    ) { actions.allow(permission) }
                }
            }
        case .agents:
            SetupPage(
                title: "Connect your agents",
                subtitle: "LiteIsland only changes the file or folder shown for each agent."
            ) {
                Color.clear.frame(height: 46)
            } content: {
                ForEach(AgentKind.allCases, id: \.self) { agent in
                    AgentCard(agent: agent, connection: model.agents[agent] ?? .unavailable) {
                        actions.setConnected(agent, $0)
                    }
                }
                Button("Send Test Card", action: actions.sendTestCard)
                    .buttonStyle(SetupButtonStyle())
                    .padding(.top, 14)
            }
        }
    }

    private var agentNames: String {
        AgentKind.allCases.map(\.displayName).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }

    private var navigation: some View {
        HStack {
            if let previous = SetupStep(rawValue: model.step.rawValue - 1) {
                Button { model.step = previous } label: {
                    Image(systemName: "chevron.left").frame(width: 28, height: 28)
                }
                .buttonStyle(SetupButtonStyle(isCompact: true))
                .accessibilityLabel("Back")
            }
            Spacer()
            Button(continueLabel) {
                if let next = SetupStep(rawValue: model.step.rawValue + 1) {
                    model.step = next
                } else {
                    actions.finish()
                }
            }
            .buttonStyle(SetupButtonStyle(isProminent: true))
            .keyboardShortcut(.defaultAction)
        }
    }

    private var continueLabel: String {
        switch model.step {
        case .welcome: "Get Started"
        case .permissions: model.hasRequiredPermissions ? "Continue" : "Skip for Now"
        case .agents: "Done"
        }
    }
}

/// Layout shared by all steps: a centered header, the step's cards, and an optional footnote.
private struct SetupPage<Header: View, Content: View>: View {
    let title: String
    let subtitle: String
    var footnote: String?
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            header
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 12)
            Text(subtitle)
                .font(.system(size: 13))
                .lineSpacing(3)
                .padding(.top, 8)
            VStack(spacing: 14) { content }
                .frame(width: SetupMetrics.cardWidth)
                .padding(.top, 36)
            if let footnote {
                Text(footnote)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .frame(width: 400)
                    .padding(.top, 60)
            }
        }
        .multilineTextAlignment(.center)
    }
}

/// Raised row with an icon, a name, one line of detail, and a control.
struct SetupCard<Icon: View, Trailing: View>: View {
    let title: String
    /// Muted remark beside the title.
    var note: String?
    let detail: String
    var height: CGFloat = 80
    @ViewBuilder let icon: Icon
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 16) {
            icon.frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    if let note { Text(note).font(.system(size: 12)).foregroundStyle(.secondary) }
                }
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            trailing.font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 20)
        .frame(width: SetupMetrics.cardWidth, height: height)
        .background(SetupCardBackground())
    }
}

private struct SetupCardBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RoundedRectangle(cornerRadius: SetupMetrics.cardCornerRadius, style: .continuous)
            .fill(Color.white.opacity(colorScheme == .dark ? 0.09 : 0.45))
            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.6), lineWidth: 0.5)
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.14), radius: 10, y: 3)
    }
}

/// Gray capsule, or a circle around a bare icon.
struct SetupButtonStyle: ButtonStyle {
    var isProminent = false
    var isCompact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: isProminent ? 13 : 12, weight: .medium))
            .padding(.horizontal, isCompact ? 0 : isProminent ? 14 : 12)
            .frame(minHeight: isCompact || isProminent ? 28 : 24)
            .foregroundStyle(isEnabled ? .primary : .tertiary)
            .background(.primary.opacity(configuration.isPressed ? 0.24 : 0.13), in: .capsule)
            .contentShape(.capsule)
    }
}

private struct PermissionCard: View {
    let permission: SetupPermission
    let name: String
    let state: PermissionState
    let allow: () -> Void

    var body: some View {
        if state == .inProgress {
            // The card has moved over to System Settings. Clicking its place opens them again.
            Button(action: allow) {
                Text("COMPLETE IN SYSTEM SETTINGS")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .frame(width: SetupMetrics.cardWidth, height: 80)
                    .background {
                        RoundedRectangle(cornerRadius: SetupMetrics.cardCornerRadius, style: .continuous)
                            .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            SetupCard(title: name, note: permission.isOptional ? "Optional" : nil, detail: detail) {
                Image(systemName: permission == .automation ? "gearshape.2.fill" : "cursorarrow.rays")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(
                        (permission == .automation ? Color.gray : .blue).gradient,
                        in: .rect(cornerRadius: 10, style: .continuous)
                    )
            } trailing: {
                if state == .granted {
                    Label("Done", systemImage: "checkmark").labelStyle(TrailingIconLabelStyle())
                } else {
                    Button("Allow", action: allow)
                        .buttonStyle(SetupButtonStyle())
                        .disabled(state != .needed)
                }
            }
        }
    }

    private var detail: String {
        if case let .blocked(reason) = state { return reason }
        return switch permission {
        case .automation: "Lets LiteIsland select the exact terminal tab."
        case .systemControl: "Picks an app's window. No agent needs it yet."
        }
    }
}

private struct AgentCard: View {
    let agent: AgentKind
    let connection: AgentConnection
    let setConnected: (Bool) -> Void

    var body: some View {
        SetupCard(title: agent.displayName, detail: detail, height: 60) {
            AgentIcon(agent: agent, size: 21)
        } trailing: {
            switch connection {
            case .unavailable, .notDetected:
                EmptyView()
            case .ready, .failed(_, isConnected: false):
                Button("Connect") { setConnected(true) }.buttonStyle(SetupButtonStyle())
            case .connected, .failed(_, isConnected: true):
                Image(systemName: "checkmark").accessibilityLabel("Connected")
                Button("Disconnect") { setConnected(false) }.buttonStyle(SetupButtonStyle())
            }
        }
        .opacity(isPresent ? 1 : 0.55)
    }

    private var isPresent: Bool {
        switch connection {
        case .unavailable, .notDetected: false
        case .ready, .connected, .failed: true
        }
    }

    private var detail: String {
        switch connection {
        case .unavailable: "Not supported yet"
        case .notDetected: "Not detected on this Mac"
        case let .ready(path): path
        case let .connected(path, notice): notice ?? path
        case let .failed(path, _): "Could not change \(path)"
        }
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

/// The top of a display with an open island. Fills the top of the setup window.
private struct MiniatureNotch: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.09, blue: 0.24),
                    Color(red: 0.36, green: 0.36, blue: 0.62),
                    Color(red: 0.86, green: 0.70, blue: 0.68),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .mask(LinearGradient(
                stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom
            ))
            VStack(spacing: 4) {
                row(1)
                row(0.5)
                row(0.4)
            }
            .padding(8)
            .padding(.top, 20)
            .frame(width: 300)
            .background(
                .black,
                in: UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22, style: .continuous)
            )
        }
        .frame(width: SetupMetrics.windowSize.width, height: 340)
        .accessibilityHidden(true)
    }

    private func row(_ prominence: Double) -> some View {
        HStack(spacing: 10) {
            Circle().frame(width: 10, height: 10)
            Capsule().frame(width: 60 + 50 * prominence, height: 7)
            Spacer()
            Capsule().frame(width: 34, height: 7)
        }
        .foregroundStyle(.white.opacity(prominence))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(.white.opacity(prominence == 1 ? 0.16 : 0), in: .rect(cornerRadius: 14, style: .continuous))
    }
}
