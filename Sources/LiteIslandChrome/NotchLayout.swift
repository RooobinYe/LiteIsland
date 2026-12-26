import AppKit

/// What the island needs to know about the display with the notch. Rects use AppKit's global coordinates.
struct DisplayGeometry: Equatable, Sendable {
    var frame: CGRect
    /// Height of the notch, and of the menu bar beside it.
    var barHeight: CGFloat
    /// Horizontal extent of the physical notch.
    var notch: ClosedRange<CGFloat>

    var notchCenter: CGFloat { (notch.lowerBound + notch.upperBound) / 2 }
}

extension DisplayGeometry {
    /// Nil for a display without a notch.
    @MainActor
    init?(screen: NSScreen) {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
              left.maxX < right.minX
        else { return nil }
        frame = screen.frame
        barHeight = screen.safeAreaInsets.top
        notch = left.maxX...right.minX
    }
}

/// The island's shape, derived purely from measurements.
struct NotchLayout: Equatable, Sendable {
    static let expandedCornerRadius: CGFloat = 22
    static let collapsedCornerRadius: CGFloat = 12
    /// Bar padding that lines the collapsed content up with the row content below it.
    static let expandedBarPadding: CGFloat = 18
    private static let collapsedBarPadding: CGFloat = 14
    private static let expandedWidth: CGFloat = 580
    private static let expandedShoulder: CGFloat = 14
    private static let collapsedShoulder: CGFloat = 4

    /// Global x coordinate the island is centered on when expanded.
    var anchorX: CGFloat
    var size: CGSize
    /// Distance from `anchorX` to the island's center. The collapsed island
    /// extends to the left of the notch only.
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

    /// - Parameter contentWidth: Measured width of the collapsed content; zero when it is empty.
    static func collapsed(on display: DisplayGeometry, contentWidth: CGFloat) -> NotchLayout {
        let isEmpty = contentWidth == 0
        // Even widths keep the edges on whole pixels, and therefore sharp.
        let width = isEmpty ? 0 : ((contentWidth + 2 * collapsedBarPadding) / 2).rounded(.up) * 2
        return NotchLayout(
            anchorX: display.notchCenter,
            size: CGSize(width: display.notch.upperBound - display.notch.lowerBound + width, height: display.barHeight),
            offsetX: -width / 2,
            leadingShoulder: isEmpty ? 0 : collapsedShoulder,
            // The hardware provides this edge.
            trailingShoulder: 0,
            cornerRadius: collapsedCornerRadius,
            barPadding: collapsedBarPadding
        )
    }

    static func expanded(on display: DisplayGeometry, contentHeight: CGFloat) -> NotchLayout {
        let limit = maximumSize(on: display)
        return NotchLayout(
            anchorX: display.notchCenter,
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
    static func panelFrame(on display: DisplayGeometry) -> CGRect {
        let size = maximumSize(on: display)
        let width = size.width + 2 * expandedShoulder
        return CGRect(
            x: display.notchCenter - width / 2,
            y: display.frame.maxY - size.height,
            width: width,
            height: size.height
        )
    }
}
