import Foundation
import Testing

@testable import MacPulseCore

/// Essais QA sur données factices uniquement.
@Suite struct QAZoneTests {
    private let fm = FileManager.default

    private func run(_ entries: [(URL, Zone)]) throws -> ScanReport {
        var zones = ZoneConfiguration()
        for (url, zone) in entries { zones.set(url, zone: zone) }
        return try StorageScanner(configuration: zones).scanAll()
    }

    private func link(_ at: URL, to: URL) throws {
        try fm.createSymbolicLink(at: at, withDestinationURL: to)
    }

    private func lock(_ url: URL, _ mode: Int) throws {
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    /// Un dossier exclu en 000 : toute tentative de lecture gonflerait unreadableCount.
    @Test func excludedIsNeverListed() throws {
        let f = try Fixture()
        try f.file("r/secret/a.pdf", bytes: 100_000)
        try lock(f.url("r/secret"), 0o000)
        defer { try? lock(f.url("r/secret"), 0o755) }
        let r = try run([(f.url("r"), .normal), (f.url("r/secret"), .excluded)])
        #expect(r.unreadableCount == 0)
        #expect(r.excludedCount == 1)
        #expect(r.totalSize == 0)
        #expect(r.items.isEmpty)
    }

    @Test func symlinksToAndFromExcluded() throws {
        let f = try Fixture()
        try f.file("r/secret/a.pdf", bytes: 100_000)
        try f.file("r/open/b.pdf")
        try link(f.url("r/toSecret"), to: f.url("r/secret"))
        try link(f.url("r/open/deep"), to: f.url("r/secret/a.pdf"))
        try link(f.url("r/secret/out"), to: f.url("r/open"))
        let r = try run([(f.url("r"), .normal), (f.url("r/secret"), .excluded)])
        #expect(r.items.map(\.name) == ["open"])
        #expect(r.totalSize < 100_000)
        // règle posée via un lien, et dossier choisi via un lien vers une zone exclue
        try link(f.url("alias"), to: f.url("r/secret"))
        let viaRule = try run([(f.url("r"), .normal), (f.url("alias"), .excluded)])
        #expect(viaRule.totalSize < 100_000)
        let viaRoot = try run([(f.url("alias"), .normal), (f.url("r/secret"), .excluded)])
        #expect(viaRoot == ScanReport())
    }

    @Test(arguments: [
        ("Élève", "élève"), ("Élève", "ÉLÈVE"),
        ("\u{00E9}t\u{00E9}", "e\u{0301}te\u{0301}"), ("Secret", "sEcReT"),
        ("straße", "STRASSE"), ("ΟΔΟΣ", "οδοσ"), ("ﬁches", "fiches"),
    ])
    func caseAndAccents(disk: String, rule: String) throws {
        let f = try Fixture()
        try f.file("r/\(disk)/a.pdf", bytes: 100_000)
        let sameOnDisk = fm.fileExists(atPath: f.url("r/\(rule)/a.pdf").path)
        let r = try run([(f.url("r"), .normal), (f.url("r/\(rule)"), .excluded)])
        if sameOnDisk { #expect(r.totalSize == 0, "contournement \(disk) / \(rule)") }
    }

    @Test func nestedAndRootExcluded() throws {
        let f = try Fixture()
        try f.file("r/x/y/a.pdf", bytes: 100_000)
        #expect(try run([(f.url("r"), .excluded)]) == ScanReport())
        #expect(try run([(f.url("r"), .excluded), (f.url("r/x"), .normal)]) == ScanReport())
        #expect(try run([(f.url("r/x"), .excluded), (f.url("r/x/y"), .normal)]) == ScanReport())
        let mixed = try run([(f.url("r"), .normal), (f.url("r/x"), .buildOnly), (f.url("r/x/y"), .excluded)])
        #expect(mixed.totalSize == 0 && mixed.buildOnlyCount == 1)
        #expect(try run([(f.url("r"), .buildOnly)]) == ScanReport())
    }

    /// Alias firmlink du volume de données : même dossier, autre chemin, sans lien symbolique.
    @Test func firmlinkAliasDoesNotBypass() throws {
        let f = try Fixture()
        try f.file("r/secret/a.pdf", bytes: 100_000)
        let real = f.url("r/secret").resolvingSymlinksInPath().path
        let full = real.hasPrefix("/private") ? real : "/private" + real
        let alias = URL(filePath: "/System/Volumes/Data" + full)
        try #require(fm.fileExists(atPath: alias.path))
        let r = try run([(f.url("r"), .normal), (alias, .excluded)])
        #expect(r.totalSize == 0, "exclusion via \(alias.path) ignorée")
    }

    @Test func chosenRootLaterReplacedByALinkIsNotFollowed() throws {
        let f = try Fixture()
        try f.file("chosen/a.txt")
        try f.file("never/private.pdf", bytes: 100_000)
        var zones = ZoneConfiguration()
        zones.set(f.url("chosen"), zone: .normal)
        try fm.removeItem(at: f.url("chosen"))
        try link(f.url("chosen"), to: f.url("never"))
        let r = try StorageScanner(configuration: zones).scanAll()
        #expect(r.totalSize == 0, "lien suivi : \(r.items.map(\.name))")
    }

    @Test(arguments: [
        "", "{", "{}", "[]", #"{"folders":[{"path":"/a","zone":"secret"}]}"#, #"{"folders":[{"path":"/a"}]}"#,
    ])
    func corruptedStoreThrows(text: String) throws {
        let f = try Fixture()
        try Data(text.utf8).write(to: f.url("z.json"))
        #expect(throws: (any Error).self) { try ZoneStore(file: f.url("z.json")).load() }
    }

    @Test func unreadableStoreThrows() throws {
        let f = try Fixture()
        try f.file("z.json")
        try lock(f.url("z.json"), 0o000)
        defer { try? lock(f.url("z.json"), 0o644) }
        #expect(throws: (any Error).self) { try ZoneStore(file: f.url("z.json")).load() }
    }

    /// Aucune analyse n'est lancée : on regarde seulement ce que les règles autoriseraient.
    @Test(arguments: ["", "relative/dir", "~/x"])
    func invalidStoredPathIsRejected(path: String) throws {
        let f = try Fixture()
        try Data(#"{"folders":[{"path":"\#(path)","zone":"normal"}]}"#.utf8).write(to: f.url("z.json"))
        let loaded = try? ZoneStore(file: f.url("z.json")).load()
        #expect(loaded?.scanRoots.isEmpty ?? true, "accepté : \(loaded?.scanRoots.map(\.path) ?? [])")
    }

    @Test func scanWritesNothingAndCountsUnreadable() throws {
        let f = try Fixture()
        try f.file("r/a/b.zip")
        try f.file("r/locked/c")
        try lock(f.url("r/locked"), 0o000)
        defer { try? lock(f.url("r/locked"), 0o755) }
        func snapshot() -> [String] {
            let e = fm.enumerator(at: f.root, includingPropertiesForKeys: nil)
            return (e?.allObjects as? [URL] ?? []).map {
                let a = try? fm.attributesOfItem(atPath: $0.path)
                return "\($0.path) \(String(describing: a?[.modificationDate])) \(String(describing: a?[.size]))"
            }.sorted()
        }
        let before = snapshot()
        let r = try run([(f.url("r"), .normal)])
        #expect(snapshot() == before)
        #expect(r.unreadableCount == 1)
    }

    @Test func cancellationThrows() async throws {
        let f = try Fixture()
        try f.file("r/a")
        var zones = ZoneConfiguration()
        zones.set(f.url("r"), zone: .normal)
        let scanner = StorageScanner(configuration: zones)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try scanner.scanAll()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
