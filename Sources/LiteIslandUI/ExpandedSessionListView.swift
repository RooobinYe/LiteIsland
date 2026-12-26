import LiteIslandCore
import SwiftUI

/// Spacing of the expanded list. The island's shell has 22 pt corners, so rows inset by 8 pt
/// need 14 pt corners to stay concentric with it.
enum IslandMetrics {
    static let listInset: CGFloat = 8
    static let rowCornerRadius: CGFloat = 14
    static let rowPadding: CGFloat = 10
    /// The only text size in the island. Weight and brightness alone set its parts apart.
    static let textSize: CGFloat = 13
}

/// Keeps the rows of an open list in place, so that none moves away from under the pointer.
///
/// Sessions that have ended drop out, and new ones join at the end.
struct RowOrder {
    private var ids: [SessionCard.ID] = []

    mutating func update(with cards: [SessionCard]) {
        ids = apply(to: cards).map(\.id)
    }

    func apply(to cards: [SessionCard]) -> [SessionCard] {
        let known = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { known[$0] } + cards.filter { !ids.contains($0.id) }
    }
}

/// Flat inset list of all sessions. Unbounded in height: scrolling is up to the container.
///
/// Takes over the current order when it appears, and keeps it for as long as it is open.
public struct ExpandedSessionListView: View {
    private let viewModel: IslandViewModel
    private let onSelect: (SessionCard) -> Void
    @State private var order = RowOrder()

    public init(viewModel: IslandViewModel, onSelect: @escaping (SessionCard) -> Void) {
        self.viewModel = viewModel
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(spacing: 2) {
            ForEach(order.apply(to: viewModel.cards)) { card in
                SessionRowView(card: card) { onSelect(card) }
            }
        }
        .padding([.horizontal, .bottom], IslandMetrics.listInset)
        .onChange(of: viewModel.cards.map(\.id), initial: true) { order.update(with: viewModel.cards) }
    }
}

/// The session that has just finished, with more of its reply than the list shows.
public struct FinishedSessionView: View {
    private let viewModel: IslandViewModel
    private let onSelect: (SessionCard) -> Void

    public init(viewModel: IslandViewModel, onSelect: @escaping (SessionCard) -> Void) {
        self.viewModel = viewModel
        self.onSelect = onSelect
    }

    public var body: some View {
        if let card = viewModel.notice {
            SessionRowView(card: card, showsFullReply: true) { onSelect(card) }
                .padding([.horizontal, .bottom], IslandMetrics.listInset)
        }
    }
}
