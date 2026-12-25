import AppKit

/// What the island needs to know about one display. Rects use AppKit's global coordinates.
struct DisplayGeometry: Equatable, Sendable {
    var frame: CGRect
    /// Height of the menu bar, or of the notch where there is one.
    var barHeight: CGFloat
    /// Horizontal extent of the physical notch, or nil on a display without one.
    var notch: ClosedRange<CGFloat>?
}

extension DisplayGeometry {
    @MainActor
    init(screen: NSScreen) {
        frame = screen.frame
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           left.maxX < right.minX {
            notch = left.maxX...right.minX
            barHeight = screen.safeAreaInsets.top
        } else {
            notch = nil
            // Zero while the menu bar auto-hides.
            barHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        }
    }
}

/// The island's shape on one display, derived purely from measurements.
struct NotchLayout: Equatable, Sendable {
    static let expandedCornerRadius: CGFloat = 22
    static let collapsedCornerRadius: CGFloat = 12
    /// Bar padding that lines the collapsed content up with the row content below it.
    static let expandedBarPadding: CGFloat = 18
    private static let collapsedBarPadding: CGFloat = 14
    private static let expandedWidth: CGFloat = 580
    private static let expandedShoulder: CGFloat = 14
    private static let collapsedShoulder: CGFloat = 4
    /// What stays visible on a display without a notch when there is no collapsed content.
    private static let restingLip = CGSize(width: 100, height: 4)
    /// Clearance kept from menu bar icons.
    private static let iconMargin: CGFloat = 4

    /// Global x coordinate the island is centered on when expanded.
    var anchorX: CGFloat
    var size: CGSize
    /// Distance from `anchorX` to the island's center. Beside a notch the collapsed island
    /// extends to the left only, away from the menu bar icons.
    var offsetX: CGFloat = 0
    /// Radii of the concave corners that blend the island into the top screen edge.
    var leadingShoulder: CGFloat
    var trailingShoulder: CGFloat
    var cornerRadius: CGFloat
    /// Space between the island's left edge and the collapsed content.
    var barPadding: CGFloat

    /// The island's visible extent in global x coordinates, without the shoulders.
    var horizontalRange: ClosedRange<CGFloat> {
        let center = anchorX + offsetX
        return (center - size.width / 2)...(center + size.width / 2)
    }

    var shape: NotchShape {
        NotchShape(
            leadingShoulder: leadingShoulder, trailingShoulder: trailingShoulder, cornerRadius: cornerRadius
        )
    }

    /// - Parameters:
    ///   - contentWidth: Measured width of the collapsed content; zero when it is empty.
    ///   - icons: Horizontal extents of the menu bar icons on this display.
    static func collapsed(
        on display: DisplayGeometry,
        contentWidth: CGFloat,
        icons: [ClosedRange<CGFloat>] = []
    ) -> NotchLayout {
        let isEmpty = contentWidth == 0
        // Even widths keep the edges on whole pixels, and therefore sharp, on every display.
        let width = isEmpty ? 0 : ((contentWidth + 2 * collapsedBarPadding) / 2).rounded(.up) * 2
        let shoulder = isEmpty ? 0 : collapsedShoulder

        guard let notch = display.notch else {
            let size = isEmpty ? restingLip : CGSize(width: width, height: display.barHeight)
            return NotchLayout(
                anchorX: clearCenter(width: size.width, on: display, icons: icons),
                size: size,
                leadingShoulder: shoulder,
                trailingShoulder: shoulder,
                cornerRadius: isEmpty ? size.height / 2 : collapsedCornerRadius,
                barPadding: collapsedBarPadding
            )
        }
        return NotchLayout(
            anchorX: (notch.lowerBound + notch.upperBound) / 2,
            size: CGSize(width: notch.upperBound - notch.lowerBound + width, height: display.barHeight),
            offsetX: -width / 2,
            leadingShoulder: shoulder,
            // The hardware provides this edge.
            trailingShoulder: 0,
            cornerRadius: collapsedCornerRadius,
            barPadding: collapsedBarPadding
        )
    }

    static func expanded(on display: DisplayGeometry, anchorX: CGFloat, contentHeight: CGFloat) -> NotchLayout {
        let limit = maximumSize(on: display)
        return NotchLayout(
            anchorX: anchorX,
            size: CGSize(width: limit.width, height: min(display.barHeight + contentHeight, limit.height)),
            leadingShoulder: expandedShoulder,
            trailingShoulder: expandedShoulder,
            cornerRadius: expandedCornerRadius,
            barPadding: expandedBarPadding
        )
    }

    static func maximumSize(on display: DisplayGeometry) -> CGSize {
        CGSize(
            width: min(expandedWidth, display.frame.width - 40),
            height: min(560, display.frame.height * 0.6)
        )
    }

    /// The panel never resizes with the island: it is always large enough for the expanded
    /// state, and its transparent pixels let clicks through to whatever is below.
    static func panelFrame(on display: DisplayGeometry, anchorX: CGFloat) -> CGRect {
        let size = maximumSize(on: display)
        let width = size.width + 2 * expandedShoulder
        return CGRect(
            x: anchorX - width / 2,
            y: display.frame.maxY - size.height,
            width: width,
            height: size.height
        )
    }

    /// The center closest to the middle of the menu bar where `width` clears every icon.
    /// Stays in the middle if there is no such place nearby.
    private static func clearCenter(
        width: CGFloat,
        on display: DisplayGeometry,
        icons: [ClosedRange<CGFloat>]
    ) -> CGFloat {
        let middle = display.frame.midX
        let reach = width / 2 + iconMargin
        func isClear(_ center: CGFloat) -> Bool {
            !icons.contains { $0.lowerBound < center + reach && $0.upperBound > center - reach }
        }
        // Keeps the expanded panel on the display as well.
        let maximumShift = min(
            display.frame.width / 4,
            (display.frame.width - panelFrame(on: display, anchorX: middle).width) / 2
        )
        var candidates = [middle]
        for icon in icons {
            candidates += [icon.lowerBound - reach, icon.upperBound + reach]
        }
        let reachable = candidates.filter { abs($0 - middle) <= maximumShift && isClear($0) }
        return reachable.min { abs($0 - middle) < abs($1 - middle) } ?? middle
    }
}
