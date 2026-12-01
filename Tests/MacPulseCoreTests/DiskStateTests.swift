import Testing

@testable import MacPulseCore

private struct FakeReader: DiskSpaceReading {
    var result: Result<DiskSpace, DiskSpaceUnavailable>

    func read() throws -> DiskSpace { try result.get() }
}

@Suite struct DiskStateTests {
    @Test func exposesTheSpaceThatWasRead() {
        let space = DiskSpace(total: 100, available: 40)
        #expect(DiskState(reading: FakeReader(result: .success(space))) == .loaded(space))
    }

    @Test func reportsAFailedReading() {
        let reader = FakeReader(result: .failure(DiskSpaceUnavailable()))
        #expect(DiskState(reading: reader) == .failed)
    }
}
