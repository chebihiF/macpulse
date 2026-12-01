import Foundation
import Testing

@testable import MacPulseCore

private struct NoProcesses: ProcessProbe {
    func runningProcesses() -> Set<String>? { [] }
}

/// Dossier personnel factice : le vrai n'est jamais lu.
private func candidates(_ fixture: Fixture) -> [CleanupCandidate] {
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    return CleanupPlanner(configuration: configuration, home: fixture.root, probe: NoProcesses())
        .plan().candidates
}

private func hardLink(_ fixture: Fixture, _ path: String, to destination: String) throws {
    let target = fixture.url(path)
    try FileManager.default.createDirectory(
        at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    #expect(link(fixture.url(destination).path, target.path) == 0)
}

@Suite struct CleanupHardLinkTests {
    @Test func hardLinkInsideTheLocationIsCountedOnce() throws {
        let fixture = try Fixture()
        try fixture.file(".cache/uv/a", bytes: 100_000)
        try hardLink(fixture, ".cache/uv/b", to: ".cache/uv/a")

        let uv = try #require(candidates(fixture).first)
        #expect(uv.size >= 100_000 && uv.size < 150_000)
    }

    @Test func hardLinkToOutsideTheLocationFreesNothing() throws {
        let fixture = try Fixture()
        try fixture.file(".cache/uv/keep", bytes: 10_000)
        try fixture.file("store/big", bytes: 100_000)
        try hardLink(fixture, ".cache/uv/big", to: "store/big")

        let uv = try #require(candidates(fixture).first)
        #expect(uv.size >= 10_000 && uv.size < 50_000)
    }

    @Test func hardLinkSharedBetweenTwoCandidatesIsNotAnnouncedAsFreed() throws {
        let fixture = try Fixture()
        try fixture.file(".cache/uv/shared", bytes: 100_000)
        try hardLink(fixture, ".npm/_cacache/shared", to: ".cache/uv/shared")

        let found = candidates(fixture)
        #expect(found.count == 2)
        #expect(found.reduce(0) { $0 + $1.size } < 50_000)
    }
}
