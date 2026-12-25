import AppKit
import LiteIslandUI
import SwiftUI

/// Hangs a guide on the System Settings window as if by a spring.
@MainActor
final class GuidePanel: NSObject {
    /// Leaves room for the shadow and for the tallest guide. The guide is centered inside, so that
    /// it can change its height without moving the window.
    private static let margin: CGFloat = 40
    private static let size = CGSize(width: PermissionGuideView.width + 2 * margin, height: 640)

    private let window = NSPanel(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
    )
    private let hostingView = NSHostingView(rootView: AnyView(EmptyView()))
    private var guide: PermissionGuide?
    private var spring = Spring2D()
    private var displayLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var frame = 0
    private let onFrame: () -> Void
    private let onDrop: () -> Void
    private let onBack: () -> Void

    /// - Parameters:
    ///   - onFrame: Called for every third frame while the guide is visible, to update or hide it.
    ///   - onDrop: The user has dragged the app into a file dialog.
    init(onFrame: @escaping () -> Void, onDrop: @escaping () -> Void, onBack: @escaping () -> Void) {
        self.onFrame = onFrame
        self.onDrop = onDrop
        self.onBack = onBack
        super.init()
        // Not hidden by the file dialog where the display is too narrow for both.
        window.level = .modalPanel
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
    }

    func show(_ guide: PermissionGuide, beside settings: SettingsWindows) {
        if guide != self.guide {
            self.guide = guide
            hostingView.rootView = AnyView(
                PermissionGuideView(guide: guide, app: Bundle.main.bundleURL, onDrop: onDrop, onBack: onBack)
                    // Otherwise every text casts its own shadow.
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.25), radius: 14, y: 5)
                    .frame(width: Self.size.width, height: Self.size.height)
            )
        }
        // The primary display defines both coordinate systems, whose y axes are opposed.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let main = settings.frames.last ?? .zero
        let display = NSScreen.screens
            .map { CGRect(x: $0.frame.minX, y: primaryHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
            .first { $0.contains(CGPoint(x: main.midX, y: main.midY)) } ?? .infinite
        let origin = settings.guideOrigin(
            size: CGSize(width: PermissionGuideView.width, height: Self.size.height), display: display
        )
        spring.target = CGPoint(x: origin.x - Self.margin, y: primaryHeight - origin.y - Self.size.height)

        guard displayLink == nil else { return }
        spring.settle()
        window.setFrameOrigin(spring.position)
        window.orderFrontRegardless()
        lastFrame = 0
        let displayLink = window.displayLink(target: self, selector: #selector(step))
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    func hide() {
        displayLink?.invalidate()
        displayLink = nil
        window.orderOut(nil)
    }

    @objc private func step(_ displayLink: CADisplayLink) {
        let elapsed = lastFrame == 0 ? 0 : displayLink.targetTimestamp - lastFrame
        lastFrame = displayLink.targetTimestamp
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            spring.settle()
        } else {
            spring.advance(by: elapsed)
        }
        if window.frame.origin != spring.position { window.setFrameOrigin(spring.position) }
        // Reading window positions takes a good part of a frame. The spring fills the gaps.
        frame += 1
        if frame.isMultiple(of: 3) { onFrame() }
    }
}

/// A point that is pulled to its target, slightly overshooting it.
struct Spring2D {
    var target = CGPoint.zero
    private(set) var position = CGPoint.zero
    private var velocity = CGVector.zero

    private static let stiffness: CGFloat = 420
    private static let damping: CGFloat = 33

    mutating func settle() {
        position = target
        velocity = .zero
    }

    mutating func advance(by elapsed: TimeInterval) {
        // Small steps stay stable, and a long pause must not fling the point away.
        var remaining = min(elapsed, 0.1)
        while remaining > 0 {
            let step = min(remaining, 1.0 / 240)
            velocity.dx += ((target.x - position.x) * Self.stiffness - velocity.dx * Self.damping) * step
            velocity.dy += ((target.y - position.y) * Self.stiffness - velocity.dy * Self.damping) * step
            position.x += velocity.dx * step
            position.y += velocity.dy * step
            remaining -= step
        }
        let isAtRest = hypot(velocity.dx, velocity.dy) < 1 && hypot(target.x - position.x, target.y - position.y) < 0.25
        if isAtRest { settle() }
    }
}
