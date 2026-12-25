import AppKit
import SwiftUI

/// A dot that slowly dims and brightens while active.
///
/// The render server runs the animation. SwiftUI's own repeating animations and symbol effects
/// update every frame inside the app, which costs several percent of CPU for as long as an
/// agent is thinking.
struct PulsingDot: View {
    let isPulsing: Bool

    var body: some View {
        Circle()
            .fill(.primary)
            .overlay { if isPulsing { DimmingLayer() } }
            .frame(width: 7, height: 7)
    }
}

/// Covers the dot with the island's black at a varying opacity.
private struct DimmingLayer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DimmingView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class DimmingView: NSView {
        /// Separate from the backing layer, whose opacity AppKit controls.
        private let cover = CALayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            cover.backgroundColor = .black
            cover.opacity = 0
            layer?.addSublayer(cover)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layout() {
            super.layout()
            cover.frame = bounds
        }

        /// Layers lose their animations when they leave the window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0
            pulse.toValue = 0.65
            pulse.duration = 0.9
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // A slow fade does not need the display's full refresh rate.
            pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
            cover.add(pulse, forKey: "pulse")
        }
    }
}
