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

    @Test func settingTheSameWrittenFolderAgainReplacesItsZone() {
        let zones = configuration([("docs", .normal), ("docs", .excluded)])
        #expect(zones.folders.count == 1)
        #expect(zones.folders.first?.zone == .excluded)
    }

    @Test func sameIdentityDifferentCaseReplaces() {
        var zones = ZoneConfiguration()
        let same: (URL) -> ZoneConfiguration.FileKey? = { _ in .init(device: 1, inode: 7) }
        zones.set(base.appending(path: "docs"), zone: .normal, identity: same)
        zones.set(base.appending(path: "DOCS"), zone: .excluded, identity: same)
        #expect(zones.folders.count == 1)
        #expect(zones.folders.first?.zone == .excluded)
    }

    @Test func differentIdentityKeepsBothRulesAndStrictestWins() {
        var zones = ZoneConfiguration()
        let byName: (URL) -> ZoneConfiguration.FileKey? = {
            .init(device: 1, inode: $0.lastPathComponent == "docs" ? 1 : 2)
        }
        zones.set(base.appending(path: "docs"), zone: .excluded, identity: byName)
        zones.set(base.appending(path: "Docs"), zone: .normal, identity: byName)
        #expect(zones.folders.count == 2)
        #expect(zones.zone(for: base.appending(path: "Docs/a")) == .excluded)
    }

    @Test func unreadableIdentityFailsClosed() {
        var zones = ZoneConfiguration()
        zones.set(base.appending(path: "docs"), zone: .excluded, identity: { _ in nil })
        zones.set(base.appending(path: "Docs"), zone: .normal, identity: { _ in nil })
        #expect(zones.folders.count == 2)
        #expect(zones.zone(for: base.appending(path: "docs")) == .excluded)
    }

    @Test func aLinkReplacingAnExcludedFolderDoesNotEraseItsRule() throws {
        let fixture = try Fixture()
        let docs = fixture.url("a/docs")
        let target = fixture.url("b/x")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        var zones = ZoneConfiguration()
        zones.set(docs, zone: .excluded)
        try FileManager.default.removeItem(at: docs)
        try FileManager.default.createSymbolicLink(at: docs, withDestinationURL: target)
        zones.set(target, zone: .normal)
        #expect(zones.folders.count == 2)
        #expect(zones.zone(for: target.appending(path: "f")) == .excluded)
    }

    @Test func realDiskCaseVariantNeverLoosensARule() throws {
        let fixture = try Fixture()
        let docs = fixture.url("docs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        var zones = ZoneConfiguration()
        zones.set(docs, zone: .excluded)
        zones.add(.success(fixture.url("DOCS")), zone: .normal)
        let sameFolder = ZoneConfiguration.identity(docs) == ZoneConfiguration.identity(fixture.url("DOCS"))
        if sameFolder {
            #expect(zones.folders.count == 1)
            #expect(zones.zone(for: fixture.url("Docs/a")) == .normal)
        } else {
            #expect(zones.folders.count == 2)
            #expect(zones.zone(for: fixture.url("Docs/a")) == .excluded)
            #expect(zones.zone(for: docs.appending(path: "a")) == .excluded)
        }
    }

    @Test func realIdentityDistinguishesFiles() throws {
        let fixture = try Fixture()
        let a = fixture.url("a")
        let b = fixture.url("b")
        try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
        #expect(ZoneConfiguration.identity(a) != nil)
        #expect(ZoneConfiguration.identity(a) == ZoneConfiguration.identity(a))
        #expect(ZoneConfiguration.identity(a) != ZoneConfiguration.identity(b))
        #expect(ZoneConfiguration.identity(fixture.url("none")) == nil)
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

@Suite struct ZoneSelectionTests {
    @Test func aPackageCanBeExcluded() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")
        let package = dir.appending(path: "Demo.photoslibrary")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var zones = ZoneConfiguration()
        let added = zones.add(.success(package), zone: .excluded)
        #expect(added)
        #expect(zones.zone(for: package.appending(path: "originals/a.jpg")) == .excluded)
    }

    @Test func theZoneBeingAddedIsNeverLost() {
        var zones = ZoneConfiguration()
        let url = URL(filePath: "/demo/home/work")
        let added = zones.add(.success(url), zone: .excluded)
        #expect(added)
        #expect(zones.zone(for: url) == .excluded)
    }

    @Test func withoutAPendingZoneNothingIsAddedAndItIsReported() {
        var zones = ZoneConfiguration()
        let added = zones.add(.success(URL(filePath: "/demo/home")), zone: nil)
        #expect(!added)
        #expect(zones.folders.isEmpty)
    }

    @Test func aCancelledChoiceAddsNothing() {
        var zones = ZoneConfiguration()
        let added = zones.add(.failure(CocoaError(.userCancelled)), zone: .excluded)
        #expect(!added)
        #expect(zones.folders.isEmpty)
    }
}
