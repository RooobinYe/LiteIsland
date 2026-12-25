import LiteIslandCore
import SwiftUI

/// One of the two indicators flanking the notch. Empty while no session is active.
public struct CollapsedNotchView: View {
    public enum Part: Sendable {
        case activity
        case count
    }

    private let viewModel: IslandViewModel
    private let part: Part
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(viewModel: IslandViewModel, part: Part) {
        self.viewModel = viewModel
        self.part = part
    }

    public var body: some View {
        if viewModel.activeCount > 0 {
            switch part {
            case .activity:
                PulsingDot(isPulsing: viewModel.isThinking && !reduceMotion)
                    .accessibilityHidden(true)
            case .count:
                Text(viewModel.activeCount, format: .number)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .accessibilityLabel("\(viewModel.activeCount) active sessions")
            }
        }
    }
}
