import Foundation
import Testing

@testable import MacPulseCore

private struct FakeProbe: ProcessProbe {
    var running: Set<String>? = []

    func runningProcesses() -> Set<String>? { running }
}

/// Corbeille factice : déplace dans un dossier du test, ou échoue. La vraie corbeille n'est jamais utilisée.
private struct FakeTrasher: Trasher {
    let bin: URL
    var fails = false

    func trash(_ url: URL) throws {
        if fails { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: bin.appending(path: UUID().uuidString))
    }
}

private let derived = "Library/Developer/Xcode/DerivedData"
private let gradle = ".gradle/caches"

private func configuration(_ fixture: Fixture, excluded: [String] = []) -> ZoneConfiguration {
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    for path in excluded { configuration.set(fixture.url(path), zone: .excluded) }
    return configuration
}

private func candidates(_ fixture: Fixture) -> [CleanupCandidate] {
    CleanupPlanner(configuration: configuration(fixture), home: fixture.root, probe: FakeProbe()).plan().candidates
}

private func executor(
    _ fixture: Fixture, excluded: [String] = [], running: Set<String>? = [], journal: URL? = nil
) -> CleanupExecutor {
    CleanupExecutor(
        configuration: configuration(fixture, excluded: excluded), home: fixture.root,
        probe: FakeProbe(running: running),
        journal: CleanupJournal(url: journal ?? fixture.url("journal/journal.jsonl")))
}

private func exists(_ fixture: Fixture, _ path: String) -> Bool {
    FileManager.default.fileExists(atPath: fixture.url(path).path(percentEncoded: false))
}

private func fixtureWithTwoCaches() throws -> Fixture {
    let fixture = try Fixture()
    try fixture.file("\(derived)/a")
    try fixture.file("\(gradle)/b")
    try fixture.file("Documents/perso")
    return fixture
}

@Test func onlyTheChosenItemIsTrashed() throws {
    let fixture = try fixtureWithTwoCaches()
    let all = candidates(fixture)
    let first = try #require(all.first { $0.rule.id == "xcode-derived-data" })
    let trasher = FakeTrasher(bin: fixture.url("fake-bin"))

    let results = executor(fixture).execute(selection: [first], trasher: trasher)

    #expect(results.map(\.outcome) == [.done])
    #expect(!exists(fixture, derived))
    #expect(exists(fixture, "fake-bin"))
    #expect(exists(fixture, "\(gradle)/b"))
    #expect(exists(fixture, "Documents/perso"))
}

@Test func emptySelectionDoesNothing() throws {
    let fixture = try fixtureWithTwoCaches()
    let results = executor(fixture).execute(selection: [], trasher: FakeTrasher(bin: fixture.url("fake-bin")))
    #expect(results.isEmpty)
    #expect(exists(fixture, "\(derived)/a") && exists(fixture, "\(gradle)/b"))
}

@Test func excludedSinceTheSimulationIsSkipped() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })

    let results = executor(fixture, excluded: [derived])
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.skipped("dossier hors zone autorisée")])
    #expect(exists(fixture, "\(derived)/a"))
}

@Test func replacedByALinkSinceTheSimulationIsSkipped() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })
    try fixture.file("ailleurs/precieux")
    let original = fixture.url(derived)
    try FileManager.default.moveItem(at: original, to: fixture.url("ancien"))
    try FileManager.default.createSymbolicLink(at: original, withDestinationURL: fixture.url("ailleurs"))

    let results = executor(fixture)
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    guard case .skipped(let reason) = results.first?.outcome else {
        Issue.record("attendu : ignoré")
        return
    }
    #expect(reason.contains("lien symbolique"))
    #expect(exists(fixture, "ailleurs/precieux"))
    #expect(!exists(fixture, "fake-bin"))
}

@Test func toolStartedSinceTheSimulationIsSkipped() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })

    let results = executor(fixture, running: ["xcode"])
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.skipped("Xcode est ouvert")])
    #expect(exists(fixture, "\(derived)/a"))
}

@Test func protectedFolderInsideIsSkipped() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })

    let results = executor(fixture, excluded: ["\(derived)/projet"])
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.skipped("contient une zone protégée")])
    #expect(exists(fixture, "\(derived)/a"))
}

@Test func failingTrashLeavesTheCacheInPlace() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })

    let results = executor(fixture)
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin"), fails: true))

    #expect(results.map(\.outcome) == [.failed("corbeille impossible")])
    #expect(exists(fixture, "\(derived)/a"))
}

@Test func commandRuleIsNotExecutedHere() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a")
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "uv" })

    let results = executor(fixture).execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.skipped("nettoyage par commande, non géré ici")])
    #expect(exists(fixture, ".cache/uv/a"))
}

@Test func forgedCandidateOutsideTheCatalogIsSkipped() throws {
    let fixture = try fixtureWithTwoCaches()
    let real = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })
    let forged = CleanupCandidate(
        rule: real.rule, location: fixture.url("Documents"), size: 1, creationDate: nil,
        modificationDate: nil, lastUsedDate: nil, blockedReason: nil)

    let results = executor(fixture).execute(selection: [forged], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.skipped("hors du catalogue")])
    #expect(exists(fixture, "Documents/perso"))
}

@Test func journalRecordsIntentionSuccessAndSkip() throws {
    let fixture = try fixtureWithTwoCaches()
    let all = candidates(fixture)
    let done = try #require(all.first { $0.rule.id == "xcode-derived-data" })
    let skipped = try #require(all.first { $0.rule.id == "gradle" })
    let journalURL = fixture.url("journal/journal.jsonl")

    // « java » est lancé : Gradle est ignoré, Xcode part.
    _ = executor(fixture, running: ["java"], journal: journalURL)
        .execute(selection: [done, skipped], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    let entries = try CleanupJournal(url: journalURL).entries()
    #expect(entries.map(\.result) == ["intention", "done", "skipped: java est ouvert"])
    #expect(entries.map(\.ruleID) == ["xcode-derived-data", "xcode-derived-data", "gradle"])
    #expect(entries.allSatisfy { $0.action == "trash" && $0.size > 0 && !$0.path.isEmpty })
    #expect(exists(fixture, "\(gradle)/b"))
}

@Test func journalInsideACatalogLocationMeansNoAction() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })

    let results = executor(fixture, journal: fixture.url("\(gradle)/journal.jsonl"))
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(exists(fixture, "\(derived)/a"))
    #expect(!exists(fixture, "fake-bin"))
}

@Test func existingJournalReachedByALinkIntoACatalogLocationMeansNoAction() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })
    try FileManager.default.createDirectory(at: fixture.url("liens"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: fixture.url("liens/g"), withDestinationURL: fixture.url(gradle))
    try Data().write(to: fixture.url("\(gradle)/j.jsonl"))

    let results = executor(fixture, journal: fixture.url("liens/g/j.jsonl"))
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(exists(fixture, "\(derived)/a"))
}

@Test func linkAppearingJustBeforeTrashIsSkipped() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })
    try fixture.file("ailleurs/precieux")
    let original = fixture.url(derived)
    let ancien = fixture.url("ancien")
    let target = fixture.url("ailleurs")
    var run = executor(fixture)
    run.beforeTrash = { _ in
        try? FileManager.default.moveItem(at: original, to: ancien)
        try? FileManager.default.createSymbolicLink(at: original, withDestinationURL: target)
    }

    let results = run.execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.skipped("lien symbolique")])
    #expect(exists(fixture, "ailleurs/precieux"))
    #expect(!exists(fixture, "fake-bin"))
}

@Test func systemTrasherFailsOnMissingItemWithoutTouchingOthers() throws {
    let fixture = try Fixture()
    try fixture.file("autre/garde")
    #expect(throws: (any Error).self) {
        try SystemTrasher().trash(fixture.url("inexistant"))
    }
    #expect(exists(fixture, "autre/garde"))
}

@Test func unwritableJournalMeansNoAction() throws {
    let fixture = try fixtureWithTwoCaches()
    let chosen = try #require(candidates(fixture).first { $0.rule.id == "xcode-derived-data" })
    let journalURL = fixture.url("journal/journal.jsonl")
    try FileManager.default.createDirectory(
        at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: journalURL)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o444], ofItemAtPath: journalURL.path(percentEncoded: false))

    let results = executor(fixture, journal: journalURL)
        .execute(selection: [chosen], trasher: FakeTrasher(bin: fixture.url("fake-bin")))

    #expect(results.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(exists(fixture, "\(derived)/a"))
    #expect(!exists(fixture, "fake-bin"))
}
