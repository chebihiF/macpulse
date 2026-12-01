import Foundation
import Testing

@testable import MacPulseCore

@Suite struct StorageScannerTests {
    private func scan(_ fixture: Fixture, restricting entries: [(String, Zone)] = []) throws -> ScanReport {
        var zones = ZoneConfiguration()
        zones.set(fixture.root, zone: .normal)
        for (path, zone) in entries {
            zones.set(fixture.url(path), zone: zone)
        }
        return try StorageScanner(configuration: zones).scanAll()
    }

    @Test func scansNothingWithoutAChosenFolder() throws {
        let report = try StorageScanner(configuration: ZoneConfiguration()).scanAll()
        #expect(report == ScanReport())
    }

    @Test func measuresItemsByCategoryLargestFirst() throws {
        let fixture = try Fixture()
        try fixture.file("project/node_modules/lib.js", bytes: 200_000)
        try fixture.file("letter.pdf", bytes: 50_000)
        let report = try scan(fixture)

        #expect(report.items.map(\.name) == ["project", "letter.pdf"])
        #expect((report.sizeByCategory[.development] ?? 0) >= 200_000)
        #expect((report.sizeByCategory[.documents] ?? 0) >= 50_000)
        #expect(report.totalSize == report.items.map(\.size).reduce(0, +))
    }

    @Test func skipsExcludedAndBuildOnlyFolders() throws {
        let fixture = try Fixture()
        try fixture.file("private/big.bin", bytes: 500_000)
        try fixture.file("work/app/big.bin", bytes: 500_000)
        try fixture.file("kept.txt")
        let report = try scan(fixture, restricting: [("private", .excluded), ("work", .buildOnly)])

        #expect(report.items.map(\.name) == ["kept.txt"])
        #expect(report.excludedCount == 1)
        #expect(report.buildOnlyCount == 1)
        #expect(report.totalSize < 500_000)
    }

    @Test func doesNotFollowSymbolicLinks() throws {
        let outside = try Fixture()
        try outside.file("secret.bin", bytes: 500_000)
        let fixture = try Fixture()
        try FileManager.default.createSymbolicLink(at: fixture.url("link"), withDestinationURL: outside.root)
        let report = try scan(fixture)

        #expect(report.items.isEmpty)
        #expect(report.totalSize == 0)
    }

    @Test func countsUnreadableFolders() throws {
        let fixture = try Fixture()
        try fixture.file("locked/a.txt")
        let locked = fixture.url("locked").path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked) }

        #expect(try scan(fixture).unreadableCount == 1)
    }

    @Test func leavesTheFilesUntouched() throws {
        let fixture = try Fixture()
        try fixture.file("a/b.txt", bytes: 1234)
        _ = try scan(fixture)
        #expect(try Data(contentsOf: fixture.url("a/b.txt")).count == 1234)
    }

    @Test func canBeCancelled() async throws {
        let fixture = try Fixture()
        try fixture.file("a.txt")
        var zones = ZoneConfiguration()
        zones.set(fixture.root, zone: .normal)
        let scanner = StorageScanner(configuration: zones)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try scanner.scanAll()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
