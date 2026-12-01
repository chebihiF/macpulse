import Foundation
import Testing

@testable import MacPulseCore

private let gigabyte: Int64 = 1_000_000_000

@Suite struct DiskSpaceTests {
    @Test func computesUsedSpaceAndFraction() {
        let space = DiskSpace(total: 100, available: 25)
        #expect(space.used == 75)
        #expect(space.usedFraction == 0.75)
    }

    @Test func clampsInconsistentValues() {
        #expect(DiskSpace(total: 10, available: 20).available == 10)
        #expect(DiskSpace(total: 10, available: -5).available == 0)
        #expect(DiskSpace(total: 0, available: 0).usedFraction == 0)
    }

    @Test func readsTheVolumeOfATemporaryDirectory() throws {
        let space = try VolumeDiskSpaceReader(url: FileManager.default.temporaryDirectory).read()
        #expect(space.total > 0)
        #expect(space.available <= space.total)
    }

    @Test func failsForAMissingPath() {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(throws: (any Error).self) { try VolumeDiskSpaceReader(url: missing).read() }
    }
}

@Suite struct DiskStatusTests {
    @Test(arguments: [
        (Int64(0), DiskStatus.critical),
        (15 * gigabyte - 1, .critical),
        (15 * gigabyte, .warning),
        (30 * gigabyte - 1, .warning),
        (30 * gigabyte, .healthy),
    ])
    func appliesThresholds(available: Int64, expected: DiskStatus) {
        #expect(DiskStatus(available: available) == expected)
    }
}
