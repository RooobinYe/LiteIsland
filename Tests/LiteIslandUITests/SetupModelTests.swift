@testable import LiteIslandUI
import Testing

@MainActor
@Suite("Setup model")
struct SetupModelTests {
    private func model(_ automation: PermissionState, _ systemControl: PermissionState = .needed) -> SetupModel {
        SetupModel(names: [:], permissions: [.automation: automation, .systemControl: systemControl])
    }

    @Test("a permission in progress stays with System Settings until it is granted")
    func staysInProgress() {
        let model = model(.inProgress)
        #expect(!model.update(.automation, to: .needed))
        #expect(model.permissionInProgress == .automation)

        #expect(model.update(.automation, to: .granted))
        #expect(model.permissionInProgress == nil)
    }

    @Test("only Automation is required")
    func requiredPermissions() {
        #expect(model(.granted).hasRequiredPermissions)
        #expect(!model(.needed, .granted).hasRequiredPermissions)
    }

    @Test("a terminal that quits ends the request, and it can be requested again once it is back")
    func blockedInProgress() {
        let model = model(.inProgress)
        #expect(model.update(.automation, to: .blocked("Not running")))
        #expect(model.state(of: .automation) == .blocked("Not running"))
        #expect(model.permissionInProgress == nil)

        #expect(!model.update(.automation, to: .needed))
        #expect(model.state(of: .automation) == .needed)
    }

    @Test("a change of the other permission does not end the one in progress")
    func otherPermission() {
        let model = model(.granted, .inProgress)
        // Revoked in System Settings, which is open anyway.
        #expect(!model.update(.automation, to: .needed))
        #expect(model.state(of: .automation) == .needed)
        #expect(model.permissionInProgress == .systemControl)

        #expect(!model.update(.automation, to: .granted))
        #expect(model.update(.systemControl, to: .granted))
        #expect(model.state(of: .systemControl) == .granted)
    }
}
