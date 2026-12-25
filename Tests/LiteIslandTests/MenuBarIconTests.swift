import AppKit
import Testing
@testable import LiteIsland

@Suite("Menu bar icon")
struct MenuBarIconTests {
    @Test("a template that fits the menu bar, with the overlaps cut out")
    func template() throws {
        let icon = NSImage.menuBarIcon
        #expect(icon.isTemplate)
        #expect(icon.size.height <= 18)
        #expect(icon.accessibilityDescription == "LiteIsland")

        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: 36, height: 36))

        func alpha(_ x: Int, _ y: Int) -> CGFloat { bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
        #expect(alpha(9, 9) == 1, "petal")
        #expect(alpha(18, 11) < 0.1, "overlap")
        // Nothing is clipped at the edges.
        #expect((0..<36).allSatisfy { alpha($0, 0) == 0 && alpha($0, 35) == 0 && alpha(0, $0) == 0 && alpha(35, $0) == 0 })

        if let folder = ProcessInfo.processInfo.environment["LITEISLAND_SNAPSHOT_DIR"] {
            let file = URL(filePath: folder).appending(path: "menu-bar-icon.png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: file)
        }
    }
}
