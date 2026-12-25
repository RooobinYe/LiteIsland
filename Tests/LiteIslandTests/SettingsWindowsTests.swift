import AppKit
import LiteIslandUI
import Testing
@testable import LiteIsland

/// Window frames as recorded on macOS 27.3 while granting the permission.
@Suite("System Settings guide")
struct SettingsWindowsTests {
    private static let main = CGRect(x: 369, y: 168, width: 740, height: 625)
    private static let fileChooser = CGRect(x: 300, y: 139, width: 912, height: 448)
    private static let accessChoice = CGRect(x: 469, y: 329, width: 540, height: 302)
    private static let warnings = CGRect(x: 469, y: 220, width: 540, height: 617)
    private static let authentication = CGRect(x: 609, y: 335, width: 260, height: 290)
    private static let display = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private static func dialog(_ dialogs: CGRect...) -> SettingsWindows.Dialog? {
        SettingsWindows(frames: dialogs + [main]).dialog
    }

    @Test("finds the modal file dialog, but no menus or windows of other apps")
    func windowList() {
        func window(_ frame: CGRect, layer: Int, app: pid_t = 1) -> [CFString: Any] {
            [kCGWindowOwnerPID: app, kCGWindowLayer: layer, kCGWindowBounds: frame.dictionaryRepresentation]
        }
        let menu = window(CGRect(x: 0, y: 0, width: 200, height: 90), layer: 101)
        let main = window(Self.main, layer: 0)
        let other = window(Self.warnings, layer: 0, app: 2)
        let fileDialog = window(Self.fileChooser, layer: 8)
        #expect(SettingsWindows([menu, main, other], of: 1)?.dialog == nil)
        #expect(SettingsWindows([fileDialog, main, other], of: 1)?.dialog == .fileChooser)
        #expect(SettingsWindows([menu, other], of: 1) == nil)
    }

    @Test("follows a choice from Recently Requested")
    func recentlyRequested() {
        var guide = SystemControlPermission.Guide()
        let steps = [
            Self.dialog(), Self.dialog(Self.accessChoice), Self.dialog(Self.warnings),
            Self.dialog(Self.authentication, Self.warnings),
        ].map { guide.advance(to: $0) }
        #expect(steps.map(\.current) == [0, 2, 3, 4])
        #expect(steps.allSatisfy { $0.steps.count == 5 && !$0.steps.contains(where: \.offersApp) })
    }

    @Test("offers the app only while the file dialog is open")
    func fileChooser() {
        var guide = SystemControlPermission.Guide()
        let dragging = guide.advance(to: Self.dialog(Self.fileChooser))
        #expect(dragging.steps.count == 6 && dragging.current == 1 && dragging.steps[1].offersApp)
        guide.hasDropped = true
        #expect(guide.advance(to: Self.dialog(Self.fileChooser)).current == 2)
        let added = guide.advance(to: Self.dialog(Self.accessChoice))
        #expect(added.steps.count == 6 && added.current == 3 && !added.steps.contains(where: \.offersApp))
        #expect(guide.advance(to: nil).steps.count == 5)
    }

    @Test("springs to its target and comes to rest there")
    func spring() {
        var spring = Spring2D()
        spring.target = CGPoint(x: 100, y: 0)
        var path: [CGFloat] = []
        for _ in 0..<120 {
            spring.advance(by: 1.0 / 120)
            path.append(spring.position.x)
        }
        #expect(path.max()! > 100 && path.max()! < 103)
        #expect(spring.position == spring.target)
    }

    @Test("stays beside all windows and on the display")
    @MainActor func placement() {
        let size = CGSize(width: PermissionGuideView.width, height: 387)
        func origin(_ frames: [CGRect]) -> CGPoint {
            SettingsWindows(frames: frames).guideOrigin(size: size, display: Self.display)
        }
        #expect(origin([Self.main]) == CGPoint(x: 1117, y: 287))
        #expect(origin([Self.fileChooser, Self.main]).x == 1212)
        #expect(origin([Self.main.offsetBy(dx: 300, dy: 0)]).x == 361)
        // Neither side has room for these, so the guide goes where it covers less of the dialog.
        let main = CGRect(x: 582, y: 137, width: 740, height: 604)
        #expect(origin([CGRect(x: 141, y: 153, width: 1089, height: 496), main]).x == 1212)
        #expect(origin([CGRect(x: 289, y: 172, width: 1089, height: 496), main]).x == 0)
    }
}
