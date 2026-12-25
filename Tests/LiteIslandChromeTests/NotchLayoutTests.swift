import CoreGraphics
import Testing
@testable import LiteIslandChrome

private let notched = DisplayGeometry(
    frame: CGRect(x: 0, y: 0, width: 1512, height: 982), barHeight: 32, notch: 663.5...848.5
)
private let plain = DisplayGeometry(
    frame: CGRect(x: 1512, y: -200, width: 1920, height: 1080), barHeight: 24, notch: nil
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

    @Test("extends to the left of the notch only, away from menu bar icons")
    func contentBesideNotch() {
        let layout = NotchLayout.collapsed(on: notched, contentWidth: 35.3)
        #expect(layout.size.width == 185 + CGFloat(56))
        #expect(layout.anchorX + layout.offsetX + layout.size.width / 2 == 848.5)
        #expect(layout.trailingShoulder == 0)
    }

    @Test("leaves only a thin lip on a display without a notch or collapsed content")
    func emptyWithoutNotch() {
        let layout = NotchLayout.collapsed(on: plain, contentWidth: 0)
        #expect(layout.size.height == 4)
        #expect(layout.anchorX == plain.frame.midX)
    }

    @Test("slides to the nearest gap between icons on a display without a notch")
    func slidesClearOfIcons() {
        let middle = plain.frame.midX
        let icons = [(middle - 10)...(middle + 60), (middle + 70)...(middle + 100)]
        let layout = NotchLayout.collapsed(on: plain, contentWidth: 35, icons: icons)
        #expect(layout.anchorX < middle)
        #expect(layout.anchorX + layout.size.width / 2 <= middle - 10)
    }

    @Test("stays in the middle when no gap is close enough")
    func packedMenuBar() {
        let layout = NotchLayout.collapsed(
            on: plain, contentWidth: 35, icons: [plain.frame.minX...plain.frame.maxX]
        )
        #expect(layout.anchorX == plain.frame.midX)
    }

    @Test("grows with its content up to a limit, always inside the panel and the display")
    func expandedSize() {
        for display in [notched, plain] {
            let short = NotchLayout.expanded(on: display, anchorX: display.frame.midX, contentHeight: 100)
            #expect(short.size.height == display.barHeight + 100)
            let tall = NotchLayout.expanded(on: display, anchorX: display.frame.midX, contentHeight: 9_000)
            let panel = NotchLayout.panelFrame(on: display, anchorX: display.frame.midX)
            #expect(tall.size.height == panel.height)
            #expect(tall.size.width + tall.leadingShoulder + tall.trailingShoulder <= panel.width)
            #expect(panel.maxY == display.frame.maxY)
            #expect(display.frame.contains(panel))
        }
    }

    @Test("keeps only the icons in the display's own menu bar")
    func iconRanges() {
        let frames = [
            CGRect(x: 898, y: 4, width: 49, height: 24),
            CGRect(x: 1000, y: 500, width: 20, height: 20),
            CGRect(x: 0, y: 0, width: 0, height: 0),
            CGRect(x: 2000, y: 104, width: 20, height: 20),
        ]
        #expect(MenuBarIcons.ranges(of: frames, on: notched, primaryDisplayHeight: 982) == [898...947])
        // The second display's top edge lies 102 points below the primary one's.
        #expect(MenuBarIcons.ranges(of: frames, on: plain, primaryDisplayHeight: 982) == [2000...2020])
    }
}
