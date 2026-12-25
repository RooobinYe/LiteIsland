import CoreGraphics

/// Recognizes a deliberate push into the top screen edge, so that a pointer merely passing
/// over the island on its way to the menu bar never opens it.
struct EdgePushDetector {
    /// The pointer stops on the top pixel row, which can land at 0 or 1 depending on rounding.
    private static let edgeBand: CGFloat = 2
    /// Upward travel, in points, spent against the edge. A quick flick covers it on arrival;
    /// a slow approach has to keep pushing after the pointer has stopped.
    private static let requiredTravel: CGFloat = 8

    private var travel: CGFloat = 0

    /// - Parameter upwardDelta: Physical movement, which the mouse keeps reporting while the
    ///   pointer itself is pinned to the edge.
    /// - Returns: Whether this movement completes a push.
    mutating func pointerMoved(distanceFromEdge: CGFloat, upwardDelta: CGFloat) -> Bool {
        guard distanceFromEdge < Self.edgeBand else {
            travel = 0
            return false
        }
        travel = max(0, travel + upwardDelta)
        guard travel >= Self.requiredTravel else { return false }
        travel = 0
        return true
    }

    mutating func reset() {
        travel = 0
    }
}
