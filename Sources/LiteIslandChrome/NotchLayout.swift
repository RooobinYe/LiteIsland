import AppKit

/// The two sides of the notch that collapsed content can occupy.
public enum NotchWing: Sendable {
    case leading
    case trailing
}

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
    /// Bar padding that lines the wings up with the row content below them.
    static let expandedBarPadding: CGFloat = 18
    private static let expandedWidth: CGFloat = 580
    private static let expandedShoulder: CGFloat = 14
    private static let wingPadding: CGFloat = 10
    /// What stays visible on a display without a notch when the wings are empty.
    private static let restingLip = CGSize(width: 100, height: 4)
    /// Clearance kept from menu bar icons.
    private static let iconMargin: CGFloat = 4

    /// Global x coordinate the island is centered on when expanded.
    var anchorX: CGFloat
    var size: CGSize
    /// Distance from `anchorX` to the island's center, nonzero when only one wing is in use.
    var offsetX: CGFloat = 0
    /// Radius of the concave corners that blend the island into the top screen edge.
    var shoulder: CGFloat
    var cornerRadius: CGFloat
    /// Width of each collapsed wing, or nil when expanded and the wings sit at the edges.
    var wingWidths: (leading: CGFloat, trailing: CGFloat)?
    /// Menu bar icons reach the notch, so both wings are drawn on its leading side.
    var stacksWings = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.anchorX == rhs.anchorX && lhs.size == rhs.size && lhs.offsetX == rhs.offsetX
            && lhs.shoulder == rhs.shoulder && lhs.cornerRadius == rhs.cornerRadius
            && lhs.wingWidths?.leading == rhs.wingWidths?.leading
            && lhs.wingWidths?.trailing == rhs.wingWidths?.trailing
            && lhs.stacksWings == rhs.stacksWings
    }

    /// - Parameters:
    ///   - leading: Measured width of the leading wing's content; zero when it is empty.
    ///   - icons: Horizontal extents of the menu bar icons on this display.
    static func collapsed(
        on display: DisplayGeometry,
        leading: CGFloat,
        trailing: CGFloat,
        icons: [ClosedRange<CGFloat>] = []
    ) -> NotchLayout {
        let leadingWing = leading > 0 ? leading + 2 * wingPadding : 0
        let trailingWing = trailing > 0 ? trailing + 2 * wingPadding : 0
        let isEmpty = leadingWing + trailingWing == 0

        guard let notch = display.notch else {
            let size = isEmpty
                ? restingLip
                : CGSize(width: leadingWing + trailingWing, height: display.barHeight)
            return NotchLayout(
                anchorX: clearCenter(width: size.width, on: display, icons: icons),
                size: size,
                shoulder: isEmpty ? 0 : 4,
                cornerRadius: isEmpty ? size.height / 2 : collapsedCornerRadius,
                wingWidths: (leadingWing, trailingWing)
            )
        }

        // Equal wings keep the island centered on the notch.
        let wing = max(leadingWing, trailingWing)
        let trailingSpan = notch.upperBound...(notch.upperBound + wing + iconMargin)
        let isBlocked = !isEmpty && icons.contains { $0.overlaps(trailingSpan) }
        let widths = isBlocked ? (leading: leadingWing, trailing: trailingWing) : (leading: wing, trailing: wing)
        let notchWidth = notch.upperBound - notch.lowerBound
        return NotchLayout(
            anchorX: (notch.lowerBound + notch.upperBound) / 2,
            size: CGSize(width: notchWidth + widths.leading + widths.trailing, height: display.barHeight),
            offsetX: isBlocked ? -(widths.leading + widths.trailing) / 2 : 0,
            shoulder: isEmpty ? 0 : 4,
            cornerRadius: collapsedCornerRadius,
            wingWidths: widths,
            stacksWings: isBlocked
        )
    }

    static func expanded(on display: DisplayGeometry, anchorX: CGFloat, contentHeight: CGFloat) -> NotchLayout {
        let limit = maximumSize(on: display)
        return NotchLayout(
            anchorX: anchorX,
            size: CGSize(width: limit.width, height: min(display.barHeight + contentHeight, limit.height)),
            shoulder: expandedShoulder,
            cornerRadius: expandedCornerRadius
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
