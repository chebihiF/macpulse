import Foundation
import Testing

@testable import MacPulseCore

private struct Probe: ProcessProbe {
    func runningProcesses() -> Set<String>? { [] }
}

private struct Bin: Trasher {
    let bin: URL
    func trash(_ url: URL) throws {
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: bin.appending(path: UUID().uuidString))
    }
}

private let derived = "Library/Developer/Xcode/DerivedData"
private let gradle = ".gradle/caches"

private func setup() throws -> (Fixture, CleanupCandidate) {
    let fixture = try Fixture()
    try fixture.file("\(derived)/a")
    try fixture.file("\(gradle)/b")
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    let planner = CleanupPlanner(configuration: configuration, home: fixture.root, probe: Probe())
    let chosen = try #require(planner.plan().candidates.first { $0.rule.id == "xcode-derived-data" })
    return (fixture, chosen)
}

private func make(_ fixture: Fixture, journal: URL) -> CleanupExecutor {
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    return CleanupExecutor(
        configuration: configuration, home: fixture.root, probe: Probe(), journal: CleanupJournal(url: journal))
}

private func present(_ fixture: Fixture, _ path: String) -> Bool {
    FileManager.default.fileExists(atPath: fixture.url(path).path(percentEncoded: false))
}

@Test func qaJournalThroughSymlinkIntoCatalogIsRefused() throws {
    let (fixture, chosen) = try setup()
    try FileManager.default.createDirectory(at: fixture.url("liens"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: fixture.url("liens/g"), withDestinationURL: fixture.url(gradle))
    let results = make(fixture, journal: fixture.url("liens/g/j.jsonl"))
        .execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(present(fixture, "\(derived)/a"))
    #expect(!present(fixture, "bin"))
}

@Test func qaJournalWithDotDotIntoCatalogIsRefused() throws {
    let (fixture, chosen) = try setup()
    try FileManager.default.createDirectory(at: fixture.url("x"), withIntermediateDirectories: true)
    let sneaky = URL(filePath: fixture.root.path(percentEncoded: false) + "/x/../\(gradle)/j.jsonl")
    let results = make(fixture, journal: sneaky)
        .execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(present(fixture, "\(derived)/a"))
}

@Test func qaJournalIsTheCatalogLocationItselfIsRefused() throws {
    let (fixture, chosen) = try setup()
    let results = make(fixture, journal: fixture.url(derived))
        .execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(present(fixture, "\(derived)/a"))
}

@Test func qaJournalInSiblingOfCatalogLocationIsAllowed() throws {
    let (fixture, chosen) = try setup()
    let results = make(fixture, journal: fixture.url("\(gradle)-autre/j.jsonl"))
        .execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results.map(\.outcome) == [.done])
}

@Test func qaLocationAlreadyASymlinkIsSkipped() throws {
    let (fixture, chosen) = try setup()
    try fixture.file("ailleurs/precieux")
    try FileManager.default.moveItem(at: fixture.url(derived), to: fixture.url("ancien"))
    try FileManager.default.createSymbolicLink(at: fixture.url(derived), withDestinationURL: fixture.url("ailleurs"))
    let results = make(fixture, journal: fixture.url("journal/j.jsonl"))
        .execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results.count == 1)
    #expect(results[0].outcome != .done)
    #expect(present(fixture, "ailleurs/precieux"))
    #expect(!present(fixture, "bin"))
}

@Test func qaParentComponentSwappedForSymlinkBeforeTrashIsSkipped() throws {
    let (fixture, chosen) = try setup()
    try fixture.file("ailleurs/Developer/Xcode/DerivedData/precieux")
    let lib = fixture.url("Library")
    let target = fixture.url("ailleurs")
    let old = fixture.url("ancienne-lib")
    var run = make(fixture, journal: fixture.url("journal/j.jsonl"))
    run.beforeTrash = { _ in
        try? FileManager.default.moveItem(at: lib, to: old)
        try? FileManager.default.createSymbolicLink(at: lib, withDestinationURL: target)
    }
    let results = run.execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results[0].outcome != .done)
    #expect(present(fixture, "ailleurs/Developer/Xcode/DerivedData/precieux"))
    #expect(!present(fixture, "bin"))
}

@Test func qaLocationReplacedByFileBeforeTrashIsSkipped() throws {
    let (fixture, chosen) = try setup()
    let original = fixture.url(derived)
    let old = fixture.url("ancien")
    var run = make(fixture, journal: fixture.url("journal/j.jsonl"))
    run.beforeTrash = { _ in
        try? FileManager.default.moveItem(at: original, to: old)
        try? Data("x".utf8).write(to: original)
    }
    let results = run.execute(selection: [chosen], trasher: Bin(bin: fixture.url("bin")))
    #expect(results[0].outcome != .done)
    #expect(!present(fixture, "bin"))
}

@Test func qaPathOutsideCatalogIsSkipped() throws {
    let (fixture, chosen) = try setup()
    try fixture.file("Documents/perso")
    let forged = CleanupCandidate(
        rule: chosen.rule, location: fixture.url("Documents"), size: 1, creationDate: nil, modificationDate: nil,
        lastUsedDate: nil, blockedReason: nil)
    let results = make(fixture, journal: fixture.url("journal/j.jsonl"))
        .execute(selection: [forged], trasher: Bin(bin: fixture.url("bin")))
    #expect(results.map { $0.outcome } == [CleanupResult.Outcome.skipped("hors du catalogue")])
    #expect(present(fixture, "Documents/perso"))
    #expect(!present(fixture, "bin"))
}
