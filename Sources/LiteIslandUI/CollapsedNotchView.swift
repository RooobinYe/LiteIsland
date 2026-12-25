import LiteIslandCore
import SwiftUI

/// "active / total" session count. Empty while no session is active.
public struct CollapsedNotchView: View {
    private let viewModel: IslandViewModel

    public init(viewModel: IslandViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let active = viewModel.activeCount
        let total = viewModel.cards.count
        if active > 0 {
            // Set tight, the slash runs into the digits at this size.
            HStack(spacing: 2.5) {
                Text("\(active)")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.white)
                Text("/")
                Text("\(total)")
                    .fontWeight(.medium)
            }
            .font(.system(size: 13))
            .monospacedDigit()
            .foregroundStyle(Color.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(active) of \(total) sessions active")
        }
    }
}
