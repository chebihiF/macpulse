import Foundation
import Testing

@testable import MacPulseCore

private struct Probe: ProcessProbe {
    var running: Set<String> = []
    func runningProcesses() -> Set<String>? { running }
}

@MainActor
@Suite struct CleanupListControllerTests {
    private func makeController(
        _ fixture: Fixture, zones: [Zone?] = [.normal], running: Set<String> = []
    ) throws -> CleanupListController {
        let store = ZoneStore(file: fixture.url("config/zones.json"))
        var configuration = ZoneConfiguration()
        for zone in zones.compactMap({ $0 }) { configuration.set(fixture.root, zone: zone) }
        try store.save(configuration)
        let home = fixture.root
        return CleanupListController(
            store: store, home: home,
            runner: { CleanupPlanner(configuration: $0, home: home, probe: Probe(running: running)).plan() })
    }

    private func plan(_ controller: CleanupListController) -> CleanupPlan? {
        if case .done(let plan) = controller.state { plan } else { nil }
    }

    @Test func listsTwoCachesBiggestFirst() async throws {
        let fixture = try Fixture()
        try fixture.file(".cache/uv/a", bytes: 5_000)
        try fixture.file("Library/Caches/pip/b", bytes: 200_000)
        let controller = try makeController(fixture)
        controller.start()
        #expect(controller.state == .running)
        await controller.waitForRun()
        let candidates = try #require(plan(controller)).candidates
        #expect(candidates.map(\.rule.id) == ["pip", "uv"])
        #expect(candidates.allSatisfy { $0.blockedReason == nil && !$0.rule.consequence.isEmpty })
    }

    @Test func runningToolShowsReason() async throws {
        let fixture = try Fixture()
        try fixture.file(".npm/_cacache/a")
        let controller = try makeController(fixture, running: ["npm"])
        controller.start()
        await controller.waitForRun()
        #expect(try #require(plan(controller)).candidates.first?.blockedReason == "npm est ouvert")
    }

    @Test func noFolderMeansEmptyStateAndNoRun() throws {
        let fixture = try Fixture()
        let controller = try makeController(fixture, zones: [])
        controller.start()
        #expect(controller.state == .idle)
        #expect(controller.hasNoAllowedFolder)
    }

    @Test func noCacheGivesEmptyPlan() async throws {
        let fixture = try Fixture()
        let controller = try makeController(fixture)
        controller.start()
        await controller.waitForRun()
        #expect(try #require(plan(controller)).candidates.isEmpty)
    }

    @Test func unreadableConfigurationBlocks() throws {
        let fixture = try Fixture()
        let file = fixture.url("config/zones.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: file)
        let controller = CleanupListController(store: ZoneStore(file: file), home: fixture.root)
        controller.start()
        #expect(controller.configurationUnreadable)
        #expect(controller.state == .idle)
    }

    @Test func cacheOutsideAllowedZoneIsSkippedWithReason() async throws {
        let fixture = try Fixture()
        try fixture.file(".cache/uv/a")
        let store = ZoneStore(file: fixture.url("config/zones.json"))
        var configuration = ZoneConfiguration()
        configuration.set(fixture.url("Documents"), zone: .normal)
        try store.save(configuration)
        let home = fixture.root
        let controller = CleanupListController(
            store: store, home: home,
            runner: { CleanupPlanner(configuration: $0, home: home, probe: Probe()).plan() })
        controller.start()
        await controller.waitForRun()
        let result = try #require(plan(controller))
        #expect(result.candidates.isEmpty)
        #expect(result.skipped.contains { $0.rule.id == "uv" && $0.reason == "dossier hors zone autorisée" })
    }
}
