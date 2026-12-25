import LiteIslandCore
import SwiftUI

/// Spacing of the expanded list. The island's shell has 22 pt corners, so rows inset by 8 pt
/// need 14 pt corners to stay concentric with it.
enum IslandMetrics {
    static let listInset: CGFloat = 8
    static let rowCornerRadius: CGFloat = 14
    static let rowPadding: CGFloat = 10
}

/// Flat inset list of all sessions. Unbounded in height: scrolling is up to the container.
public struct ExpandedSessionListView: View {
    private let viewModel: IslandViewModel
    private let onSelect: (SessionCard) -> Void

    public init(viewModel: IslandViewModel, onSelect: @escaping (SessionCard) -> Void) {
        self.viewModel = viewModel
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(spacing: 2) {
            ForEach(viewModel.cards) { card in
                SessionRowView(card: card) { onSelect(card) }
            }
        }
        .padding([.horizontal, .bottom], IslandMetrics.listInset)
    }
}
