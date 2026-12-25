import AppKit
import LiteIslandCore
import SwiftUI
import Testing
@testable import LiteIslandChrome
@testable import LiteIslandUI

/// Renders the island offscreen to PNG files for visual inspection:
///
///     LITEISLAND_SNAPSHOT_DIR=/some/folder swift test --filter VisualSnapshotTests
///
/// The images are for looking at; the tests only check that rendering succeeds.
@MainActor
@Suite("Visual snapshots")
struct VisualSnapshotTests {
    private static let directory = ProcessInfo.processInfo.environment["LITEISLAND_SNAPSHOT_DIR"]
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
        ?? FileManager.default.temporaryDirectory.appending(path: "liteisland-snapshots")

    private static let notched = DisplayGeometry(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), barHeight: 32, notch: 663.5...848.5
    )
    private static let plain = DisplayGeometry(
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), barHeight: 24, notch: nil
    )

    enum Scene: CaseIterable {
        case idle, thinking, mixed, longMarkdown, error

        var cards: [SessionCard] {
            switch self {
            case .idle: PreviewFixtures.idle
            case .thinking: PreviewFixtures.thinking
            case .mixed: PreviewFixtures.mixed
            case .longMarkdown: PreviewFixtures.longMarkdown
            case .error: PreviewFixtures.error
            }
        }
    }

    @Test("collapsed", arguments: Scene.allCases)
    func collapsed(scene: Scene) throws {
        for (name, display) in [("notch", Self.notched), ("plain", Self.plain)] {
            try save(collapsedIsland(scene.cards, on: display), as: "collapsed-\(name)-\(scene)")
        }
    }

    @Test("collapsed next to menu bar icons")
    func collapsedBlocked() throws {
        try save(
            collapsedIsland(PreviewFixtures.mixed, on: Self.notched, icons: [860...880]),
            as: "collapsed-notch-blocked"
        )
    }

    @Test("expanded", arguments: Scene.allCases)
    func expanded(scene: Scene) throws {
        let viewModel = IslandViewModel(cards: scene.cards)
        let list = ExpandedSessionListView(viewModel: viewModel, onSelect: { _ in })
        try save(expandedIsland(viewModel, content: list), as: "expanded-\(scene)")
    }

    @Test("hovered rows")
    func hovered() throws {
        let cards = [PreviewFixtures.mixed[2], PreviewFixtures.longMarkdown[1], PreviewFixtures.error[0]]
        for isHovered in [false, true] {
            let rows = VStack(spacing: 2) {
                ForEach(cards) { SessionRowContent(card: $0, isHovered: isHovered) }
            }
            .padding([.horizontal, .bottom], IslandMetrics.listInset)
            try save(
                expandedIsland(IslandViewModel(cards: cards), content: rows),
                as: isHovered ? "rows-hovered" : "rows-resting"
            )
        }
    }

    /// The real panel, including its measuring and scrolling, without showing its window.
    @Test("panel", arguments: Scene.allCases)
    func panel(scene: Scene) async throws {
        let viewModel = IslandViewModel(cards: scene.cards + (scene == .longMarkdown ? PreviewFixtures.mixed : []))
        let panel = NotchPanel(
            display: Self.notched,
            pointerLocation: { CGPoint(x: 756, y: 982) },
            collapsedContent: { self.wing($0, viewModel) },
            expandedContent: { ExpandedSessionListView(viewModel: viewModel, onSelect: { _ in }) }
        )
        defer { panel.close() }
        // Lets the island measure its content and finish animating.
        try await Task.sleep(for: .seconds(1))
        try save(panel.renderContent(), as: "panel-\(scene)-collapsed")
        panel.expand()
        try await Task.sleep(for: .seconds(1))
        try save(panel.renderContent(), as: "panel-\(scene)-expanded")
        panel.collapse()
        try await Task.sleep(for: .seconds(1))
        try save(panel.renderContent(), as: "panel-\(scene)-closed")
    }

    @Test("row corners are concentric with the shell")
    func concentricCorners() {
        #expect(NotchLayout.expandedCornerRadius - IslandMetrics.listInset == IslandMetrics.rowCornerRadius)
        #expect(IslandMetrics.listInset + IslandMetrics.rowPadding == NotchLayout.expandedBarPadding)
    }

    // MARK: - Rendering

    private func wing(_ side: NotchWing, _ viewModel: IslandViewModel) -> CollapsedNotchView {
        CollapsedNotchView(viewModel: viewModel, part: side == .leading ? .activity : .count)
    }

    private func collapsedIsland(
        _ cards: [SessionCard],
        on display: DisplayGeometry,
        icons: [ClosedRange<CGFloat>] = []
    ) -> some View {
        let viewModel = IslandViewModel(cards: cards)
        let state = NotchState(display: display)
        state.icons = icons
        // The renderer never delivers geometry changes, so the wings are measured up front.
        state.leadingWidth = NSHostingController(rootView: wing(.leading, viewModel)).view.fittingSize.width
        state.trailingWidth = NSHostingController(rootView: wing(.trailing, viewModel)).view.fittingSize.width
        return shell(state) { wing($0, viewModel) } content: { EmptyView() }
            .frame(width: 400, height: 48)
            .overlay(alignment: .top) {
                // Marks where the hardware hides the island.
                if let notch = display.notch {
                    NotchShape(shoulder: 0, cornerRadius: 10)
                        .stroke(.red, lineWidth: 0.5)
                        .frame(width: notch.upperBound - notch.lowerBound, height: display.barHeight)
                }
            }
    }

    /// Composed from the shell's parts, because `ImageRenderer` cannot draw a scroll view.
    private func expandedIsland(_ viewModel: IslandViewModel, content: some View) -> some View {
        let layout = NotchLayout.expanded(on: Self.notched, anchorX: 756, contentHeight: 0)
        let shape = NotchShape(shoulder: layout.shoulder, cornerRadius: layout.cornerRadius)
        return VStack(spacing: 0) {
            HStack {
                wing(.leading, viewModel)
                Spacer()
                wing(.trailing, viewModel)
            }
            .padding(.horizontal, NotchLayout.expandedBarPadding)
            .frame(height: Self.notched.barHeight)
            content
        }
        .frame(width: layout.size.width)
        .background(shape.fill(.black))
        .environment(\.colorScheme, .dark)
        .padding([.horizontal, .bottom], 24)
    }

    private func shell<Wing: View, Content: View>(
        _ state: NotchState,
        wing: @escaping (NotchWing) -> Wing,
        content: @escaping () -> Content
    ) -> some View {
        NotchShellView(state: state, collapsedContent: wing, expandedContent: content, onLayoutChange: { _ in })
    }

    private func save(_ view: some View, as name: String) throws {
        // A mid-gray desktop shows both the black shell and its rounded corners.
        let renderer = ImageRenderer(content: view.background(Color(white: 0.55)))
        renderer.scale = 2
        try save(NSBitmapImageRep(cgImage: #require(renderer.cgImage)), as: name)
    }

    private func save(_ image: NSBitmapImageRep?, as name: String) throws {
        let png = try #require(image?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try png.write(to: Self.directory.appending(path: "\(name).png"))
    }
}
