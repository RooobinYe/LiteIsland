import LiteIslandCore
import SwiftUI

/// Activity dot and "active/total" session count. Empty while no session is active.
public struct CollapsedNotchView: View {
    private let viewModel: IslandViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(viewModel: IslandViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let active = viewModel.activeCount
        let total = viewModel.cards.count
        if active > 0 {
            HStack(spacing: 6) {
                PulsingDot(isPulsing: viewModel.isThinking && !reduceMotion)
                Text("\(active)\(Text("/\(total)").foregroundStyle(.secondary))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(active) of \(total) sessions active")
        }
    }
}
