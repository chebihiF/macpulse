import Foundation
import Testing

@testable import MacPulseCore

@MainActor
@Suite struct MissingRuleKeptTests {
    @Test func missingRuleSurvivesRestartConfirmationAndOtherEdits() async throws {
        let fixture = try Fixture()
        try fixture.file("other/a.txt")
        let store = ZoneStore(file: fixture.url("config/zones.json"))
        var zones = ZoneConfiguration()
        zones.set(fixture.url("secret"), zone: .excluded)
        try store.save(zones)
        let expected = zones.folders

        let controller = ScanController(store: store, runner: { _, _ in ScanReport() })
        #expect(controller.pendingUnresolved.count == 1)
        controller.confirmUnresolved(controller.pendingUnresolved.map(\.path))
        await controller.waitForScan()
        controller.set(fixture.url("other"), zone: .normal)

        let restarted = try store.load()
        #expect(expected.allSatisfy { restarted.folders.contains($0) })
        #expect(ScanController(store: store).configuration.folders.count == 2)
    }
}
