import SwiftUI

/// Rounded at the bottom, and flaring outward at the top so it blends into the screen edge.
/// The flares extend beyond the shape's rect by the shoulder radii.
struct NotchShape: Shape {
    var leadingShoulder: CGFloat
    var trailingShoulder: CGFloat
    var cornerRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(leadingShoulder, trailingShoulder), cornerRadius) }
        set {
            (leadingShoulder, trailingShoulder) = (newValue.first.first, newValue.first.second)
            cornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // The system's own continuous corners, so nested continuous corners stay concentric.
        let body = UnevenRoundedRectangle(
            bottomLeadingRadius: cornerRadius,
            bottomTrailingRadius: cornerRadius,
            style: .continuous
        ).path(in: rect)
        let limit = rect.height - cornerRadius
        return body
            .union(flare(from: rect.minX, direction: -1, top: rect.minY, radius: min(leadingShoulder, limit)))
            .union(flare(from: rect.maxX, direction: 1, top: rect.minY, radius: min(trailingShoulder, limit)))
    }

    private func flare(from edge: CGFloat, direction: CGFloat, top: CGFloat, radius: CGFloat) -> Path {
        guard radius > 0 else { return Path() }
        // Overlaps the body slightly to avoid an antialiasing seam.
        let inner = edge - direction
        return Path { path in
            path.move(to: CGPoint(x: inner, y: top))
            path.addLine(to: CGPoint(x: edge + direction * radius, y: top))
            path.addArc(
                tangent1End: CGPoint(x: edge, y: top),
                tangent2End: CGPoint(x: edge, y: top + radius),
                radius: radius
            )
            path.addLine(to: CGPoint(x: inner, y: top + radius))
            path.closeSubpath()
        }
    }
}
