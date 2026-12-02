import Foundation
import Testing

@testable import MacPulseCore

@Suite struct UnresolvedRuleTests {
    private func setUp(_ fixture: Fixture) throws -> ZoneConfiguration {
        try fixture.file("open/a.txt")
        try fixture.file("secret/b.txt")
        var zones = ZoneConfiguration()
        zones.set(fixture.url("open"), zone: .normal)
        zones.set(fixture.url("secret"), zone: .excluded)
        return zones
    }

    @Test func intactRulesAreResolved() throws {
        let fixture = try Fixture()
        #expect(try setUp(fixture).unresolvedRules.isEmpty)
    }

    @Test func renamedFolderIsReportedAndBlocksTheScan() throws {
        let fixture = try Fixture()
        let zones = try setUp(fixture)
        try FileManager.default.moveItem(at: fixture.url("secret"), to: fixture.url("open/renamed"))
        let missing = zones.unresolvedRules
        #expect(missing.map(\.zone) == [.excluded])
        #expect(throws: UnresolvedRules.self) { try StorageScanner(configuration: zones).scanAll() }
    }

    @Test func explicitConfirmationLetsTheScanRun() throws {
        let fixture = try Fixture()
        let zones = try setUp(fixture)
        try FileManager.default.removeItem(at: fixture.url("secret"))
        let path = try #require(zones.unresolvedRules.first?.path)
        let report = try StorageScanner(configuration: zones).scanAll(confirmedUnresolved: [path])
        #expect(report.totalSize > 0)
        // Une confirmation pour un autre chemin ne suffit pas.
        #expect(throws: UnresolvedRules.self) {
            try StorageScanner(configuration: zones).scanAll(confirmedUnresolved: ["/autre"])
        }
    }

    @Test func aMissingAllowedFolderIsNotARestrictionLoss() throws {
        let fixture = try Fixture()
        let zones = try setUp(fixture)
        try FileManager.default.removeItem(at: fixture.url("open"))
        #expect(zones.unresolvedRules.isEmpty)
    }

    @Test func redirectedFolderIsReported() throws {
        let fixture = try Fixture()
        let zones = try setUp(fixture)
        try FileManager.default.moveItem(at: fixture.url("secret"), to: fixture.url("elsewhere"))
        try FileManager.default.createSymbolicLink(
            at: fixture.url("secret"), withDestinationURL: fixture.url("elsewhere"))
        #expect(zones.unresolvedRules.count == 1)
    }

    @Test func aFileInPlaceOfTheFolderIsReported() throws {
        let fixture = try Fixture()
        let zones = try setUp(fixture)
        try FileManager.default.removeItem(at: fixture.url("secret"))
        try fixture.file("secret")
        #expect(zones.unresolvedRules.count == 1)
    }
}
