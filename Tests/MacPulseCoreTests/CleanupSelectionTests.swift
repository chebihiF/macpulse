import Foundation
import Testing

@testable import MacPulseCore

private struct Probe: ProcessProbe {
    var running: Set<String> = []
    func runningProcesses() -> Set<String>? { running }
}

/// Corbeille factice : déplace dans un dossier du test. La vraie corbeille n'est jamais utilisée.
private struct FakeTrasher: Trasher {
    let bin: URL
    func trash(_ url: URL) throws {
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: bin.appending(path: UUID().uuidString))
    }
}

private func exists(_ fixture: Fixture, _ path: String) -> Bool {
    FileManager.default.fileExists(atPath: fixture.url(path).path(percentEncoded: false))
}

private let derived = "Library/Developer/Xcode/DerivedData/a"
private let gradle = ".gradle/caches/b"

final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func record() { lock.withLock { value += 1 } }
}

@MainActor
@Suite struct CleanupSelectionTests {
    private func makeController(_ fixture: Fixture, running: Set<String> = [], calls: Calls = Calls())
        throws -> CleanupListController
    {
        let store = ZoneStore(file: fixture.url("config/zones.json"))
        var configuration = ZoneConfiguration()
        configuration.set(fixture.root, zone: .normal)
        try store.save(configuration)
        let home = fixture.root
        let journal = CleanupJournal(url: fixture.url("journal/journal.jsonl"))
        let bin = fixture.url("fake-bin")
        return CleanupListController(
            store: store, home: home,
            runner: { CleanupPlanner(configuration: $0, home: home, probe: Probe(running: running)).plan() },
            executor: { configuration, items in
                calls.record()
                return CleanupExecutor(
                    configuration: configuration, home: home, probe: Probe(running: running), journal: journal
                ).execute(selection: items, trasher: FakeTrasher(bin: bin))
            })
    }

    private func loaded(_ fixture: Fixture, running: Set<String> = [], calls: Calls = Calls()) async throws
        -> CleanupListController
    {
        try fixture.file(derived)
        try fixture.file(gradle)
        let controller = try makeController(fixture, running: running, calls: calls)
        controller.start()
        await controller.waitForRun()
        return controller
    }

    private func candidate(_ controller: CleanupListController, _ id: String) throws -> CleanupCandidate {
        try #require(controller.plan?.candidates.first { $0.rule.id == id })
    }

    @Test func nothingIsCheckedByDefaultAndCleanIsDisabled() async throws {
        let controller = try await loaded(try Fixture())
        #expect(controller.selection.isEmpty)
        #expect(!controller.canClean)
        controller.requestConfirmation()
        #expect(controller.confirmation == nil)
    }

    @Test func blockedItemCannotBeChecked() async throws {
        let controller = try await loaded(try Fixture(), running: ["Xcode"])
        let blocked = try candidate(controller, "xcode-derived-data")
        #expect(blocked.blockedReason != nil)
        controller.toggle(blocked)
        #expect(controller.selection.isEmpty)
        #expect(!controller.canClean)
    }

    @Test func disabledBrewRuleCannotBeChecked() throws {
        let rule = try #require(CleanupCatalog.rules.first { $0.action == .command("brew-cleanup") })
        let item = CleanupCandidate(
            rule: rule, location: URL(filePath: "/x/brew"), size: 1, creationDate: nil, modificationDate: nil,
            lastUsedDate: nil, blockedReason: nil)
        var selection = CleanupSelection()
        selection.toggle(item)
        #expect(selection.isEmpty)
        #expect(selection.items(in: CleanupPlan(candidates: [item])).isEmpty)
    }

    @Test func toggleChecksThenUnchecks() async throws {
        let controller = try await loaded(try Fixture())
        let item = try candidate(controller, "gradle")
        controller.toggle(item)
        #expect(controller.selection.contains(item) && controller.canClean)
        controller.toggle(item)
        #expect(controller.selection.isEmpty)
    }

    @Test func summaryDistinguishesTrashFromPermanent() async throws {
        let controller = try await loaded(try Fixture())
        let trashed = try candidate(controller, "xcode-derived-data")
        controller.toggle(trashed)
        controller.requestConfirmation()
        var summary = try #require(controller.confirmation)
        #expect(summary.count == 1 && summary.needsEmptyingTrash)
        #expect(summary.trashed.count == 1 && summary.permanent.isEmpty)
        #expect(summary.estimatedSize == trashed.size)

        let rule = try #require(CleanupCatalog.rules.first { if case .command = $0.action { true } else { false } })
        let permanent = CleanupCandidate(
            rule: rule, location: URL(filePath: "/x/p"), size: 5, creationDate: nil, modificationDate: nil,
            lastUsedDate: nil, blockedReason: nil)
        summary = CleanupSummary(items: [trashed, permanent])
        #expect(summary.trashed == [trashed] && summary.permanent == [permanent])
        #expect(summary.count == 2 && summary.estimatedSize == trashed.size + 5)
    }

    @Test func cancelingChangesNothing() async throws {
        let fixture = try Fixture()
        let calls = Calls()
        let controller = try await loaded(fixture, calls: calls)
        controller.toggle(try candidate(controller, "xcode-derived-data"))
        controller.requestConfirmation()
        controller.cancelConfirmation()
        #expect(controller.confirmation == nil && controller.results == nil)
        #expect(calls.count == 0)
        #expect(exists(fixture, derived))
        #expect(!exists(fixture, "journal/journal.jsonl"))
    }

    @Test func confirmingRunsOnlyCheckedItems() async throws {
        let fixture = try Fixture()
        let calls = Calls()
        let controller = try await loaded(fixture, calls: calls)
        controller.toggle(try candidate(controller, "xcode-derived-data"))
        controller.requestConfirmation()
        controller.confirm()
        await controller.waitForClean()
        #expect(calls.count == 1)
        #expect(controller.results?.map(\.outcome) == [.done])
        #expect(!exists(fixture, derived))
        #expect(exists(fixture, gradle))
        #expect(controller.confirmation == nil && !controller.isCleaning)
        let journal = try CleanupJournal(url: fixture.url("journal/journal.jsonl")).entries()
        #expect(journal.map(\.result) == ["intention", "done"])
    }

    @Test func confirmWithoutRequestDoesNothing() async throws {
        let fixture = try Fixture()
        let calls = Calls()
        let controller = try await loaded(fixture, calls: calls)
        controller.toggle(try candidate(controller, "gradle"))
        controller.confirm()
        await controller.waitForClean()
        #expect(calls.count == 0 && controller.results == nil)
        #expect(exists(fixture, gradle))
    }

    @Test func skippedItemKeepsItsReason() async throws {
        let fixture = try Fixture()
        let controller = try await loaded(fixture)
        controller.toggle(try candidate(controller, "gradle"))
        controller.requestConfirmation()
        // Élément devenu un lien entre le récapitulatif et la confirmation : l'exécuteur le refuse.
        let target = fixture.url(".gradle/caches")
        try FileManager.default.moveItem(at: target, to: fixture.url("moved"))
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: fixture.url("Documents"))
        controller.confirm()
        await controller.waitForClean()
        guard case .skipped(let reason)? = controller.results?.first?.outcome else {
            Issue.record("attendu : ignoré")
            return
        }
        #expect(!reason.isEmpty)
        #expect(exists(fixture, "moved/b"))
    }

    @Test func exclusionAddedAfterSearchIsHonoredAtConfirmation() async throws {
        let fixture = try Fixture()
        let calls = Calls()
        let controller = try await loaded(fixture, calls: calls)
        controller.toggle(try candidate(controller, "gradle"))
        controller.requestConfirmation()
        let store = ZoneStore(file: fixture.url("config/zones.json"))
        var configuration = try store.load()
        configuration.set(fixture.url(".gradle"), zone: .excluded)
        try store.save(configuration)
        controller.confirm()
        await controller.waitForClean()
        guard case .skipped(let reason)? = controller.results?.first?.outcome else {
            Issue.record("attendu : ignoré")
            return
        }
        #expect(!reason.isEmpty)
        #expect(exists(fixture, gradle))
    }

    @Test func unreadableConfigurationAtConfirmationRunsNothing() async throws {
        let fixture = try Fixture()
        let calls = Calls()
        let controller = try await loaded(fixture, calls: calls)
        controller.toggle(try candidate(controller, "gradle"))
        controller.requestConfirmation()
        try Data("pas du json".utf8).write(to: fixture.url("config/zones.json"))
        controller.confirm()
        await controller.waitForClean()
        #expect(controller.configurationUnreadable)
        #expect(calls.count == 0 && controller.results == nil && !controller.isCleaning)
        #expect(exists(fixture, gradle))
    }

    @Test func dismissingResultsClearsSelectionAndSearchesAgain() async throws {
        let fixture = try Fixture()
        let controller = try await loaded(fixture)
        controller.toggle(try candidate(controller, "gradle"))
        controller.requestConfirmation()
        controller.confirm()
        await controller.waitForClean()
        controller.dismissResults()
        await controller.waitForRun()
        #expect(controller.results == nil && controller.selection.isEmpty)
        #expect(controller.plan?.candidates.contains { $0.rule.id == "gradle" } == false)
    }

    @Test func unreadableFlagComesFromThePlan() {
        #expect(!CleanupPlan(candidates: []).hasUnreadableContent)
    }
}
