import Foundation
import Testing

@testable import MacPulseCore

@Suite struct ZoneTests {
    private let base = URL(filePath: "/demo/home")

    private func configuration(_ entries: [(String, Zone)]) -> ZoneConfiguration {
        var configuration = ZoneConfiguration()
        for (path, zone) in entries {
            configuration.set(base.appending(path: path), zone: zone)
        }
        return configuration
    }

    @Test func nothingIsAllowedWithoutAChoice() {
        #expect(ZoneConfiguration().zone(for: base) == nil)
        #expect(ZoneConfiguration().scanRoots.isEmpty)
    }

    @Test func theStrictestRuleWinsWhateverTheDepth() {
        let zones = configuration([("work", .excluded), ("work/open", .normal), ("code", .buildOnly)])
        #expect(zones.zone(for: base.appending(path: "work/open/file")) == .excluded)
        #expect(zones.zone(for: base.appending(path: "code/app")) == .buildOnly)
        #expect(zones.scanRoots.isEmpty)
    }

    @Test func caseAndDotSegmentsDoNotBypassARule() {
        let zones = configuration([("", .normal), ("Secret", .excluded)])
        #expect(zones.zone(for: base.appending(path: "SECRET/a")) == .excluded)
        #expect(zones.zone(for: base.appending(path: "other/../secret")) == .excluded)
        #expect(zones.zone(for: base.appending(path: "secret-notes")) == .normal)
    }

    /// Une exclusion écrite en NFD couvre le même nom écrit en NFC.
    @Test func composedAndDecomposedAccentsMatch() {
        let zones = configuration([("", .normal), ("priv\u{65}\u{301}", .excluded)])
        #expect(zones.zone(for: base.appending(path: "priv\u{E9}/a")) == .excluded)
    }

    @Test func nestedRootsAreScannedOnce() {
        let zones = configuration([("docs/a", .normal), ("docs", .normal)])
        #expect(zones.scanRoots.map(\.lastPathComponent) == ["docs"])
    }

    @Test func settingAFolderAgainReplacesItsZone() {
        let zones = configuration([("docs", .normal), ("DOCS", .excluded)])
        #expect(zones.folders.count == 1)
        #expect(zones.folders.first?.zone == .excluded)
    }
}

@Suite struct ZoneStoreTests {
    @Test func aMissingFileMeansNoZone() throws {
        let fixture = try Fixture()
        #expect(try ZoneStore(file: fixture.url("none.json")).load() == ZoneConfiguration())
    }

    @Test func savesAndLoads() throws {
        let fixture = try Fixture()
        let store = ZoneStore(file: fixture.url("config/zones.json"))
        var zones = ZoneConfiguration()
        zones.set(fixture.url("docs"), zone: .excluded)
        try store.save(zones)
        #expect(try store.load() == zones)
    }

    @Test func aCorruptedFileIsAnError() throws {
        let fixture = try Fixture()
        try fixture.file("zones.json", bytes: 20)
        #expect(throws: (any Error).self) { try ZoneStore(file: fixture.url("zones.json")).load() }
    }
}
