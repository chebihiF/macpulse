import Foundation
import Testing

@testable import MacPulseCore

private struct FakeProbe: ProcessProbe {
    func runningProcesses() -> Set<String>? { [] }
}

private struct FailingTrasher: Trasher {
    func trash(_ url: URL) throws { throw CocoaError(.fileWriteUnknown) }
}

/// Lanceur factice : répond selon un script et note chaque commande. Aucun programme n'est lancé.
private final class FakeRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    /// Réponse à chaque commande, par texte de commande ; absente = `.notFound`.
    var replies: [String: CommandOutcome]

    init(_ replies: [String: CommandOutcome]) { self.replies = replies }

    var commands: [String] { lock.withLock { log } }

    func run(_ command: ToolCommand) -> CommandOutcome {
        lock.withLock { log.append(command.display) }
        return replies[command.display] ?? .notFound
    }
}

private func ok(_ output: String = "") -> CommandOutcome { .finished(status: 0, output: output) }

private func executor(_ fixture: Fixture) -> CleanupExecutor {
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    return CleanupExecutor(
        configuration: configuration, home: fixture.root, probe: FakeProbe(),
        journal: CleanupJournal(url: fixture.url("journal/journal.jsonl")))
}

private func candidate(_ fixture: Fixture, _ id: String) throws -> CleanupCandidate {
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    let plan = CleanupPlanner(configuration: configuration, home: fixture.root, probe: FakeProbe()).plan()
    return try #require(plan.candidates.first { $0.rule.id == id })
}

private func path(_ fixture: Fixture, _ relative: String) -> String {
    fixture.url(relative).path(percentEncoded: false)
}

private func pipFixture() throws -> (Fixture, FakeRunner) {
    let fixture = try Fixture()
    try fixture.file("Library/Caches/pip/http/a")
    let runner = FakeRunner([
        "pip cache dir": ok(path(fixture, "Library/Caches/pip") + "\n"),
        "pip cache purge": ok(),
    ])
    return (fixture, runner)
}

@Test func onlyTheExactCommandIsRun() throws {
    let (fixture, runner) = try pipFixture()
    let chosen = try candidate(fixture, "pip")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.done])
    #expect(results.first?.permanent == true)
    #expect(runner.commands == ["pip cache dir", "pip cache purge"])
    let entries = try CleanupJournal(url: fixture.url("journal/journal.jsonl")).entries()
    #expect(entries.map(\.result) == ["intention", "done"])
    #expect(entries.allSatisfy { $0.action == "command: pip cache purge" })
}

@Test func nothingChosenRunsNothing() throws {
    let (fixture, runner) = try pipFixture()
    let results = executor(fixture).execute(selection: [], trasher: FailingTrasher(), runner: runner)
    #expect(results.isEmpty)
    #expect(runner.commands.isEmpty)
}

@Test func withoutRunnerCommandsAreSkipped() throws {
    let (fixture, _) = try pipFixture()
    let chosen = try candidate(fixture, "pip")
    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher())
    #expect(results.map(\.outcome) == [.skipped("nettoyage par commande, non géré ici")])
}

@Test func differentCacheIsSkippedWithoutCleaning() throws {
    let (fixture, runner) = try pipFixture()
    runner.replies["pip cache dir"] = ok("/elsewhere/pip\n")
    let chosen = try candidate(fixture, "pip")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.skipped("cache déclaré par l'outil différent de celui simulé")])
    #expect(runner.commands == ["pip cache dir"])
}

@Test func unreadableAnswerIsSkipped() throws {
    for answer in ["", "relatif/pip", "/a\n/b\n"] {
        let (fixture, runner) = try pipFixture()
        runner.replies["pip cache dir"] = ok(answer)
        let chosen = try candidate(fixture, "pip")

        let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

        #expect(results.map(\.outcome) == [.skipped("réponse de l'outil illisible")])
        #expect(runner.commands == ["pip cache dir"])
    }
}

@Test func missingToolFailsAndNothingIsMoved() throws {
    let (fixture, runner) = try pipFixture()
    runner.replies = [:]
    let chosen = try candidate(fixture, "pip")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.failed("outil introuvable")])
    #expect(FileManager.default.fileExists(atPath: path(fixture, "Library/Caches/pip/http/a")))
    let entries = try CleanupJournal(url: fixture.url("journal/journal.jsonl")).entries()
    #expect(entries.map(\.result) == ["intention", "failed: outil introuvable"])
}

@Test func failingCleanCommandIsJournaledAsFailure() throws {
    let (fixture, runner) = try pipFixture()
    runner.replies["pip cache purge"] = .finished(status: 1, output: "")
    let chosen = try candidate(fixture, "pip")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.failed("commande en échec")])
    #expect(results.first?.permanent == false)
    #expect(FileManager.default.fileExists(atPath: path(fixture, "Library/Caches/pip/http/a")))
}

@Test func timedOutCleanCommandIsJournaledAsFailure() throws {
    let (fixture, runner) = try pipFixture()
    runner.replies["pip cache purge"] = .timedOut
    let chosen = try candidate(fixture, "pip")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.failed("délai dépassé")])
    #expect(FileManager.default.fileExists(atPath: path(fixture, "Library/Caches/pip/http/a")))
}

@Test func timedOutQueryCommandIsJournaledAsFailure() throws {
    let (fixture, runner) = try pipFixture()
    runner.replies["pip cache dir"] = .timedOut
    let chosen = try candidate(fixture, "pip")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.failed("délai dépassé")])
    #expect(FileManager.default.fileExists(atPath: path(fixture, "Library/Caches/pip/http/a")))
}

@Test func eachToolUsesItsOwnFixedCommand() throws {
    // (règle, dossier, réponse de l'outil, commandes attendues)
    let cases: [(String, String, String, [String])] = [
        ("uv", ".cache/uv", ".cache/uv", ["uv cache dir", "uv cache prune"]),
        ("npm", ".npm/_cacache", ".npm", ["npm config get cache", "npm cache clean --force"]),
        ("pnpm", "Library/pnpm/store", "Library/pnpm/store/v10", ["pnpm store path", "pnpm store prune"]),
    ]
    for (id, folder, declared, expected) in cases {
        let fixture = try Fixture()
        try fixture.file("\(folder)/a")
        let runner = FakeRunner([
            expected[0]: ok(path(fixture, declared)),
            expected[1]: ok(),
        ])
        let chosen = try candidate(fixture, id)

        let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

        #expect(results.map(\.outcome) == [.done], "\(id)")
        #expect(runner.commands == expected, "\(id)")
    }
}

@Test func cacheOutsideTheSimulatedFolderIsRefusedEvenForPnpm() throws {
    let fixture = try Fixture()
    try fixture.file("Library/pnpm/store/a")
    let runner = FakeRunner(["pnpm store path": ok(path(fixture, "Library/pnpm-other/store"))])
    let chosen = try candidate(fixture, "pnpm")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.skipped("cache déclaré par l'outil différent de celui simulé")])
    #expect(runner.commands == ["pnpm store path"])
}

@Test func commandsHaveNoShellAndFixedArguments() {
    for id in ["uv-cache-prune", "pip-cache-purge", "npm-cache-clean", "pnpm-store-prune"] {
        let official = OfficialCleanup.forAction(id)
        #expect(official != nil, "\(id)")
        for command in [official?.query, official?.clean].compactMap({ $0 }) {
            #expect(!command.tool.contains("/") && !command.tool.contains(" "))
            #expect(command.arguments.allSatisfy { !$0.contains(" ") && !$0.contains(";") })
        }
    }
    #expect(OfficialCleanup.forAction("rm-rf") == nil)
    #expect(OfficialCleanup.forAction("brew-cleanup") == nil)
}

@Test func runningToolBlocksTheCommand() throws {
    struct Busy: ProcessProbe { func runningProcesses() -> Set<String>? { ["pip"] } }
    let (fixture, runner) = try pipFixture()
    let chosen = try candidate(fixture, "pip")
    var configuration = ZoneConfiguration()
    configuration.set(fixture.root, zone: .normal)
    let busy = CleanupExecutor(
        configuration: configuration, home: fixture.root, probe: Busy(),
        journal: CleanupJournal(url: fixture.url("journal/journal.jsonl")))

    let results = busy.execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    guard case .skipped = results.first?.outcome else {
        Issue.record("attendu : ignoré")
        return
    }
    #expect(runner.commands.isEmpty)
}

@Test func brewCleanupIsDisabled() throws {
    let fixture = try Fixture()
    try fixture.file("Library/Caches/Homebrew/a")
    let runner = FakeRunner(["brew --cache": ok(path(fixture, "Library/Caches/Homebrew"))])
    let chosen = try candidate(fixture, "homebrew")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.skipped("brew cleanup désactivé : agit hors du dossier personnel")])
    #expect(runner.commands.isEmpty)
}

@Test func declaredPathWithDotDotIsRefused() throws {
    let fixture = try Fixture()
    try fixture.file("Library/pnpm/store/a")
    try fixture.file("Library/other/b")
    let sneaky = path(fixture, "Library/pnpm/store/../../other")
    let runner = FakeRunner(["pnpm store path": ok(sneaky)])
    let chosen = try candidate(fixture, "pnpm")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.skipped("réponse de l'outil illisible")])
    #expect(runner.commands == ["pnpm store path"])
}

@Test func declaredLinkLeavingTheCacheIsRefused() throws {
    let fixture = try Fixture()
    try fixture.file("Library/pnpm/store/a")
    try fixture.file("Library/other/b")
    try FileManager.default.createSymbolicLink(
        at: fixture.url("Library/pnpm/store/v10"), withDestinationURL: fixture.url("Library/other"))
    let runner = FakeRunner(["pnpm store path": ok(path(fixture, "Library/pnpm/store/v10"))])
    let chosen = try candidate(fixture, "pnpm")

    let results = executor(fixture).execute(selection: [chosen], trasher: FailingTrasher(), runner: runner)

    #expect(results.map(\.outcome) == [.skipped("cache déclaré par l'outil différent de celui simulé")])
    #expect(runner.commands == ["pnpm store path"])
}
