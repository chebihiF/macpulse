import Foundation
import Testing

@testable import MacPulseCore

@Suite struct HardLinkSizeTests {
    private func scan(_ fixture: Fixture) throws -> ScanReport {
        var zones = ZoneConfiguration()
        zones.set(fixture.root, zone: .normal)
        return try StorageScanner(configuration: zones).scanAll()
    }

    @Test func countsAHardLinkedFileOnlyOnce() throws {
        let fixture = try Fixture()
        try fixture.file("docs/original.pdf", bytes: 200_000)
        try FileManager.default.createDirectory(at: fixture.url("copy"), withIntermediateDirectories: true)
        #expect(link(fixture.url("docs/original.pdf").path, fixture.url("copy/alias.pdf").path) == 0)
        let single = try Fixture()
        try single.file("docs/original.pdf", bytes: 200_000)

        let linked = try scan(fixture)
        let alone = try scan(single)
        #expect(linked.totalSize == alone.totalSize)
        #expect(linked.totalSize == linked.items.map(\.size).reduce(0, +))
        #expect(linked.sizeByCategory.values.reduce(0, +) == alone.sizeByCategory.values.reduce(0, +))
    }

    @Test func stillCountsDistinctFilesOfEqualContent() throws {
        let fixture = try Fixture()
        try fixture.file("a.bin", bytes: 100_000)
        try fixture.file("b.bin", bytes: 100_000)
        let report = try scan(fixture)
        #expect(report.items.count == 2)
        #expect(report.items.allSatisfy { $0.size >= 100_000 })
    }
}
