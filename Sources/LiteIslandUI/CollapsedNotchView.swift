import LiteIslandCore
import SwiftUI

/// "active / total" session count, or just a muted total while every session rests. Empty without sessions.
///
/// The active count turns yellow while any session waits for the user, like the phase on its card.
public struct CollapsedNotchView: View {
    private let viewModel: IslandViewModel

    public init(viewModel: IslandViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let active = viewModel.activeCount
        let waiting = viewModel.waitingCount
        let total = viewModel.cards.count
        if active > 0 {
            // Set tight, the slash runs into the digits at this size.
            HStack(spacing: 2.5) {
                Text("\(active)")
                    .fontWeight(.semibold)
                    .foregroundStyle(waiting > 0 ? Color.yellow : Color.white)
                Text("/")
                Text("\(total)")
                    .fontWeight(.medium)
            }
            .font(.system(size: IslandMetrics.textSize))
            .monospacedDigit()
            .foregroundStyle(Color.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(active) of \(total) sessions active" + (waiting > 0 ? ", \(waiting) waiting for you" : "")
            )
        } else if total > 0 {
            Text("\(total)")
                .font(.system(size: IslandMetrics.textSize, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .accessibilityLabel("No session active, \(total) resting")
        }
    }
}
