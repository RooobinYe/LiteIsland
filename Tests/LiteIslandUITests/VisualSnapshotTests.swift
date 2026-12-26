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
        case idle, thinking, mixed, longMarkdown, headers, error

        var cards: [SessionCard] {
            switch self {
            case .idle: PreviewFixtures.idle
            case .thinking: PreviewFixtures.thinking
            case .mixed: PreviewFixtures.mixed
            case .longMarkdown: PreviewFixtures.longMarkdown
            case .headers: PreviewFixtures.headers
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

    @Test("expanded", arguments: Scene.allCases)
    func expanded(scene: Scene) throws {
        let viewModel = IslandViewModel(cards: scene.cards)
        let list = ExpandedSessionListView(viewModel: viewModel, onSelect: { _ in })
        try save(expandedIsland(viewModel, content: list), as: "expanded-\(scene)")
    }

    @Test("notice", arguments: [Scene.mixed, .longMarkdown, .error])
    func notice(scene: Scene) throws {
        for card in scene.cards where !card.phase.isActive {
            let viewModel = IslandViewModel(cards: scene.cards)
            viewModel.notice = card
            let content = FinishedSessionView(viewModel: viewModel, onSelect: { _ in })
            try save(expandedIsland(viewModel, content: content), as: "notice-\(scene)-\(card.title.prefix(12))")
        }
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
        let cards = scene.cards + (scene == .longMarkdown ? PreviewFixtures.mixed : [])
        let viewModel = IslandViewModel(cards: await sorted(cards))
        let panel = panel(showing: viewModel)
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

    /// While the list is open, "dotfiles" starts to wait and "website" ends. Only once the list
    /// opens again does the waiting session come first.
    @Test("rows stay in place while the list is open")
    func reordered() async throws {
        let (snapshots, continuation) = AsyncStream.makeStream(of: [SessionCard].self)
        let viewModel = IslandViewModel(cards: PreviewFixtures.mixed)
        let following = Task { await viewModel.follow(snapshots) }
        let panel = panel(showing: viewModel)
        defer {
            following.cancel()
            panel.close()
        }
        panel.expand()
        try await Task.sleep(for: .seconds(1))
        var dotfiles = PreviewFixtures.mixed[3]
        dotfiles.phase = .waiting
        continuation.yield([dotfiles] + PreviewFixtures.mixed[0...1])
        try await Task.sleep(for: .seconds(1))
        try save(panel.renderContent(), as: "panel-reordered-1-still-open")
        panel.collapse()
        try await Task.sleep(for: .seconds(1))
        panel.expand()
        try await Task.sleep(for: .seconds(1))
        try save(panel.renderContent(), as: "panel-reordered-2-opened-again")
    }

    @Test("snow", arguments: [true, false])
    func snow(isShown: Bool) throws {
        let backdrop = SnowBackdropContent(barHeight: Self.notched.barHeight, showsSnow: .constant(isShown))
            .frame(width: 580, height: 240)
            .background(.black)
            .environment(\.colorScheme, .dark)
        try save(backdrop, as: "snow-\(isShown ? "on" : "off")")
    }

    @Test("setup")
    func setup() throws {
        for (name, model) in PreviewFixtures.setups {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let view = SetupView(model: model, actions: .none)
                try save(view, as: "setup-\(name)-\(appearance == .aqua ? "light" : "dark")", appearance: appearance)
            }
        }
    }

    @Test("permission guide")
    func permissionGuide() throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let view = PermissionGuideView(
                guide: PreviewFixtures.guide, app: URL(filePath: "/System/Applications/Notes.app"),
                onDrop: {}, onBack: {}
            )
            try save(view, as: "guide-\(appearance == .aqua ? "light" : "dark")", appearance: appearance)
        }
    }

    @Test("row corners are concentric with the shell")
    func concentricCorners() {
        #expect(NotchLayout.expandedCornerRadius - IslandMetrics.listInset == IslandMetrics.rowCornerRadius)
        #expect(IslandMetrics.listInset + IslandMetrics.rowPadding == NotchLayout.expandedBarPadding)
    }

    @Test("draws the shell's edge only once, so its curves stay smooth")
    func smoothEdges() throws {
        let state = NotchState(display: Self.notched)
        state.collapsedWidth = 36
        let layout = state.layout
        let frame = CGSize(width: 640, height: 100)
        let shell = NotchShellView(
            state: state,
            collapsedContent: { Color.clear.frame(width: 36, height: 10) },
            expandedContent: { EmptyView() }, noticeContent: { EmptyView() }, backdrop: { _ in EmptyView() },
            onLayoutChange: { _ in }
        )
        let reference = layout.shape.fill(.black)
            .frame(width: layout.size.width, height: layout.size.height)
            .offset(x: layout.offsetX)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

        func pixels(_ view: some View) throws -> Data {
            let renderer = ImageRenderer(content: view.frame(width: frame.width, height: frame.height).background(.white))
            renderer.scale = 2
            return try #require(renderer.cgImage?.dataProvider?.data) as Data
        }
        let (actual, expected) = (try pixels(shell), try pixels(reference))
        #expect(actual.count == expected.count)
        #expect(zip(actual, expected).allSatisfy { abs(Int($0) - Int($1)) <= 2 })
    }

    // MARK: - Rendering

    /// In the order that the app shows them in.
    private func sorted(_ cards: [SessionCard]) async -> [SessionCard] {
        let hub = SessionHub()
        for (agent, cards) in Dictionary(grouping: cards, by: \.agent) { await hub.update(agent: agent, cards: cards) }
        return await hub.currentCards()
    }

    private func panel(
        showing viewModel: IslandViewModel
    ) -> NotchPanel<CollapsedNotchView, ExpandedSessionListView, FinishedSessionView, SnowBackdrop> {
        NotchPanel(
            display: Self.notched,
            pointerLocation: { CGPoint(x: 756, y: 982) },
            collapsedContent: { CollapsedNotchView(viewModel: viewModel) },
            expandedContent: { ExpandedSessionListView(viewModel: viewModel, onSelect: { _ in }) },
            noticeContent: { FinishedSessionView(viewModel: viewModel, onSelect: { _ in }) },
            backdrop: { SnowBackdrop(barHeight: $0) }
        )
    }

    private func collapsedIsland(_ cards: [SessionCard], on display: DisplayGeometry) -> some View {
        let content = CollapsedNotchView(viewModel: IslandViewModel(cards: cards))
        let state = NotchState(display: display)
        // The view is drawn before it could report any measurements.
        state.collapsedWidth = NSHostingController(rootView: content).view.fittingSize.width
        return NotchShellView(
            state: state, collapsedContent: { content }, expandedContent: { EmptyView() }, noticeContent: { EmptyView() },
            backdrop: { _ in EmptyView() }, onLayoutChange: { _ in }
        )
        .frame(width: 400, height: 48)
        .overlay(alignment: .top) {
            // Marks where the hardware hides the island.
            if let notch = display.notch {
                NotchShape(leadingShoulder: 0, trailingShoulder: 0, cornerRadius: 10)
                    .stroke(.red, lineWidth: 0.5)
                    .frame(width: notch.upperBound - notch.lowerBound, height: display.barHeight)
            }
        }
    }

    /// Composed from the shell's parts to show the whole list without scrolling.
    private func expandedIsland(_ viewModel: IslandViewModel, content: some View) -> some View {
        let layout = NotchLayout.expanded(on: Self.notched, anchorX: 756, contentHeight: 0)
        return VStack(spacing: 0) {
            HStack { CollapsedNotchView(viewModel: viewModel) }
                .padding(.leading, layout.barPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Self.notched.barHeight)
            content
        }
        .frame(width: layout.size.width)
        .background(layout.shape.fill(.black))
        .environment(\.colorScheme, .dark)
        .padding([.horizontal, .bottom], 24)
    }

    private func save(_ view: some View, as name: String, appearance: NSAppearance.Name? = nil) throws {
        // A mid-gray desktop shows both the black shell and its rounded corners.
        let view = NSHostingView(rootView: view.background(Color(white: 0.55)))
        view.appearance = appearance.flatMap(NSAppearance.init(named:))
        // Unlike `ImageRenderer`, a window that is never shown draws AppKit-backed views as well.
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try save(image, as: name)
    }

    private func save(_ image: NSBitmapImageRep?, as name: String) throws {
        let png = try #require(image?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try png.write(to: Self.directory.appending(path: "\(name).png"))
    }
}
