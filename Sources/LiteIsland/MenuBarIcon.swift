import AppKit

extension NSImage {
    /// The petals of the app icon in a single color. What overlaps there is cut out here.
    ///
    /// A template, so that macOS picks the color that suits the menu bar.
    static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let petals = CGMutablePath()
            for quarter in 0..<4 {
                let turn = CGAffineTransform(translationX: bounds.midX, y: bounds.midY)
                    .rotated(by: .pi / 4 + CGFloat(quarter) * .pi / 2)
                petals.addEllipse(in: CGRect(x: -3.8, y: 0.2, width: 7.6, height: 9.2), transform: turn)
            }
            context.addPath(petals)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "LiteIsland"
        return image
    }()
}
