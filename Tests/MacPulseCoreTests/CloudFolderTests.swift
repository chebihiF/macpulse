import Darwin
import Foundation
import Synchronization
import Testing

@testable import MacPulseCore

/// `SF_DATALESS` est réservé au système : le détecteur est donc remplacé dans ces tests.
@Suite struct CloudFolderTests {
    private func zones(_ root: URL) -> ZoneConfiguration {
        var zones = ZoneConfiguration()
        zones.set(root, zone: .normal)
        return zones
    }

    private func currentPolicy() -> Int32 {
        getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
    }

    @Test func neverListsADatalessFolderAndCountsIt() throws {
        let fixture = try Fixture()
        try fixture.file("cloud/big.bin", bytes: 500_000)
        try fixture.file("kept.txt")
        let seen = Mutex<[String]>([])
        let scanner = StorageScanner(
            configuration: zones(fixture.root),
            isDataless: { url in
                seen.withLock { $0.append(url.lastPathComponent) }
                return url.lastPathComponent == "cloud"
            })
        let report = try scanner.scanAll()

        #expect(report.items.map(\.name) == ["kept.txt"])
        #expect(report.cloudCount == 1)
        #expect(report.unreadableCount == 0)
        #expect(report.totalSize < 500_000)
        #expect(!seen.withLock { $0 }.contains("big.bin"))
    }

    @Test func neverListsADatalessRoot() throws {
        let fixture = try Fixture()
        try fixture.file("a.txt")
        let name = fixture.root.lastPathComponent
        let scanner = StorageScanner(
            configuration: zones(fixture.root), isDataless: { $0.lastPathComponent == name })
        let report = try scanner.scanAll()

        #expect(report.items.isEmpty)
        #expect(report.totalSize == 0)
        #expect(report.cloudCount == 1)
    }

    @Test func ordinaryFilesAreNotDataless() throws {
        let fixture = try Fixture()
        try fixture.file("a/b.txt")

        #expect(!StorageScanner.hasDatalessFlag(fixture.url("a")))
        #expect(!StorageScanner.hasDatalessFlag(fixture.url("a/b.txt")))
        #expect(try StorageScanner(configuration: zones(fixture.root)).scanAll().cloudCount == 0)
    }

    @Test func forbidsDownloadsDuringTheScanThenRestoresThePolicy() throws {
        let fixture = try Fixture()
        try fixture.file("a.txt")
        let before = currentPolicy()
        let during = Mutex<Set<Int32>>([])
        let scanner = StorageScanner(
            configuration: zones(fixture.root),
            isDataless: { _ in
                let policy = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
                during.withLock { _ = $0.insert(policy) }
                return false
            })
        _ = try scanner.scanAll()

        #expect(during.withLock { $0 } == [IOPOL_MATERIALIZE_DATALESS_FILES_OFF])
        #expect(currentPolicy() == before)
    }

    @Test func readsNothingWhenThePolicyCannotBeSet() throws {
        let fixture = try Fixture()
        try fixture.file("a.txt")
        let asked = Mutex(false)
        let scanner = StorageScanner(
            configuration: zones(fixture.root),
            isDataless: { _ in
                asked.withLock { $0 = true }
                return false
            },
            setMaterializationPolicy: { _ in -1 })

        #expect(throws: CloudPolicyUnavailable.self) { try scanner.scanAll() }
        #expect(!asked.withLock { $0 })
    }
}
