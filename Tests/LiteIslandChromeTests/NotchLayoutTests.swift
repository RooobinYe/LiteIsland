import CoreGraphics
import Testing
@testable import LiteIslandChrome

private let notched = DisplayGeometry(
    frame: CGRect(x: 0, y: 0, width: 1512, height: 982), barHeight: 32, notch: 663.5...848.5
)

@Suite("NotchLayout")
struct NotchLayoutTests {
    @Test("covers exactly the physical notch without collapsed content")
    func emptyOnNotch() {
        let layout = NotchLayout.collapsed(on: notched, contentWidth: 0)
        #expect(layout.size == CGSize(width: 185, height: 32))
        #expect(layout.anchorX == 756)
        #expect(layout.offsetX == 0)
        #expect(layout.leadingShoulder == 0)
    }

    @Test("extends to the left of the notch only")
    func contentBesideNotch() {
        let layout = NotchLayout.collapsed(on: notched, contentWidth: 35.3)
        #expect(layout.size.width == 185 + CGFloat(64))
        #expect(layout.anchorX + layout.offsetX + layout.size.width / 2 == 848.5)
        #expect(layout.trailingShoulder == 0)
    }

    @Test("grows with its content up to a limit, always inside the panel and the display")
    func expandedSize() {
        let short = NotchLayout.expanded(on: notched, contentHeight: 100)
        #expect(short.size.height == notched.barHeight + 100)
        let tall = NotchLayout.expanded(on: notched, contentHeight: 9_000)
        let panel = NotchLayout.panelFrame(on: notched)
        #expect(tall.size.height == panel.height)
        #expect(tall.size.width + tall.leadingShoulder + tall.trailingShoulder <= panel.width)
        #expect(panel.midX == 756)
        #expect(panel.maxY == notched.frame.maxY)
        #expect(notched.frame.contains(panel))
    }
}
