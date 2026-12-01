import Foundation
import Testing

@testable import MacPulseCore

private struct FakeProbe: ProcessProbe {
    var running: Set<String>? = []

    func runningProcesses() -> Set<String>? { running }
}

/// Dossier personnel factice : le vrai n'est jamais lu.
private func plan(
    _ fixture: Fixture, zones: [(String, Zone)] = [("", .normal)], running: Set<String>? = []
) -> CleanupPlan {
    var configuration = ZoneConfiguration()
    for (path, zone) in zones {
        configuration.set(path.isEmpty ? fixture.root : fixture.url(path), zone: zone)
    }
    return CleanupPlanner(configuration: configuration, home: fixture.root, probe: FakeProbe(running: running))
        .plan()
}

/// État complet de l'arborescence : chemins, tailles et dates de modification.
private func snapshot(_ root: URL) throws -> [String] {
    let manager = FileManager.default
    return try manager.subpathsOfDirectory(atPath: root.path(percentEncoded: false)).sorted().map { path in
        let attributes = try manager.attributesOfItem(atPath: root.appending(path: path).path(percentEncoded: false))
        let date = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        return "\(path) \(attributes[.size] ?? 0) \(date)"
    }
}

private func link(_ fixture: Fixture, _ path: String, to destination: String) throws {
    let source = fixture.url(path)
    try FileManager.default.createDirectory(
        at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: source, withDestinationURL: fixture.url(destination))
}

@Test func simulationListsTheCacheWithoutChangingAnything() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a")
    try fixture.file(".cache/uv/b/c")
    try fixture.file(".cache/uv/b/d")
    try fixture.file("Documents/hors-catalogue")
    let before = try snapshot(fixture.root)

    let candidates = plan(fixture).candidates

    #expect(candidates.map(\.rule.id) == ["uv"])
    let uv = try #require(candidates.first)
    #expect(uv.location.path(percentEncoded: false).hasSuffix(".cache/uv/"))
    #expect(uv.size >= 30_000 && uv.size < 40_000)
    #expect(!uv.rule.consequence.isEmpty)
    #expect(uv.creationDate != nil)
    #expect(uv.modificationDate != nil)
    #expect(uv.lastUsedDate == nil)
    #expect(uv.blockedReason == nil)
    #expect(try snapshot(fixture.root) == before)
}

@Test func candidatesAreSortedByDecreasingSize() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a", bytes: 10_000)
    try fixture.file(".npm/_cacache/a", bytes: 90_000)
    try fixture.file(".m2/repository/a", bytes: 50_000)

    #expect(plan(fixture).candidates.map(\.rule.id) == ["npm", "maven", "uv"])
}

@Test func modificationDateIsTheMostRecentOfTheContent() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/b/c")
    let recent = Date(timeIntervalSinceNow: 3_600)
    try FileManager.default.setAttributes(
        [.modificationDate: recent], ofItemAtPath: fixture.url(".cache/uv/b/c").path(percentEncoded: false))

    let uv = try #require(plan(fixture).candidates.first)

    let modification = try #require(uv.modificationDate)
    #expect(abs(modification.timeIntervalSince(recent)) < 1)
}

@Test(arguments: [Zone.excluded, .buildOnly])
func cacheInARestrictedZoneIsNotListed(zone: Zone) throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a")

    #expect(plan(fixture, zones: [("", .normal), (".cache", zone)]).candidates.isEmpty)
    #expect(plan(fixture, zones: [("", .normal), (".cache/uv", zone)]).candidates.isEmpty)
    #expect(plan(fixture, zones: [("", zone), (".cache/uv", .normal)]).candidates.isEmpty)
}

@Test func nothingIsListedOutsideChosenFolders() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a")
    try fixture.file("Documents/a")

    #expect(plan(fixture, zones: []).candidates.isEmpty)
    #expect(plan(fixture, zones: [("Documents", .normal)]).candidates.isEmpty)
}

@Test(arguments: [Zone.excluded, .buildOnly])
func protectedSubfolderIsNotReadAndBlocksTheCache(zone: Zone) throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a", bytes: 10_000)
    try fixture.file(".cache/uv/prive/secret", bytes: 500_000)

    let uv = try #require(plan(fixture, zones: [("", .normal), (".cache/uv/prive", zone)]).candidates.first)

    #expect(uv.size < 20_000)
    #expect(uv.blockedReason == "contient une zone protégée")
}

@Test func unreadableContentBlocksTheCache() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/ferme/a")
    let closed = fixture.url(".cache/uv/ferme").path(percentEncoded: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed) }

    let uv = try #require(plan(fixture).candidates.first)

    #expect(uv.blockedReason == "contient des éléments illisibles")
}

@Test func runningToolBlocksItsCache() throws {
    let fixture = try Fixture()
    try fixture.file("Library/Developer/Xcode/DerivedData/a")
    try fixture.file(".cache/uv/a")

    let candidates = plan(fixture, running: ["Xcode", "Finder"]).candidates

    #expect(candidates.first { $0.rule.id == "xcode-derived-data" }?.blockedReason == "Xcode est ouvert")
    #expect(candidates.first { $0.rule.id == "uv" }?.blockedReason == nil)
}

@Test func unknownProcessStateBlocksEveryCache() throws {
    let fixture = try Fixture()
    try fixture.file("Library/Developer/Xcode/DerivedData/a")

    let candidate = try #require(plan(fixture, running: nil).candidates.first)

    #expect(candidate.blockedReason == "impossible de vérifier si Xcode est ouvert")
}

@Test func linkedLocationIsIgnored() throws {
    let fixture = try Fixture()
    try fixture.file("ailleurs/a")
    try link(fixture, ".cache/uv", to: "ailleurs")

    #expect(plan(fixture).candidates.isEmpty)
}

@Test func locationBehindALinkedParentIsIgnored() throws {
    let fixture = try Fixture()
    try fixture.file("ailleurs/uv/a")
    try link(fixture, ".cache", to: "ailleurs")

    #expect(plan(fixture).candidates.isEmpty)
}

@Test func internalLinksAreNotFollowed() throws {
    let fixture = try Fixture()
    try fixture.file(".cache/uv/a", bytes: 10_000)
    try fixture.file("ailleurs/gros", bytes: 500_000)
    try link(fixture, ".cache/uv/lien", to: "ailleurs")

    let uv = try #require(plan(fixture).candidates.first)

    #expect(uv.size < 20_000)
}

@Test func systemProbeSeesTheCurrentProcess() throws {
    let running = try #require(SystemProcessProbe().runningProcesses())

    let current = ProcessInfo.processInfo.processName
    #expect(running.contains(current))
}

@Test func argumentsRevealAScriptRunByAnInterpreter() {
    func buffer(_ arguments: [String]) -> [UInt8] {
        var bytes = withUnsafeBytes(of: Int32(arguments.count)) { Array($0) }
        bytes += Array("/usr/bin/python3".utf8) + [0, 0, 0]
        for argument in arguments { bytes += Array(argument.utf8) + [0] }
        return bytes + Array("HOME=/x".utf8) + [0]
    }

    #expect(SystemProcessProbe.names(inArguments: buffer(["python3", "/x/bin/pip3"])).contains("pip3"))
    #expect(SystemProcessProbe.names(inArguments: buffer(["python3", "-m", "pip"])).contains("pip"))
    #expect(SystemProcessProbe.names(inArguments: buffer(["npm install"])).contains("npm"))
    #expect(!SystemProcessProbe.names(inArguments: buffer(["ls"])).contains("HOME=/x"))
    #expect(SystemProcessProbe.names(inArguments: []).isEmpty)
}
