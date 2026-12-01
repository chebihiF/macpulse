import Foundation
import Testing

@testable import MacPulseCore

private struct P: ProcessProbe { func runningProcesses() -> Set<String>? { [] } }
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
    let f = try Fixture()
    try f.file("\(derived)/a")
    try f.file("\(gradle)/sub/b")
    var c = ZoneConfiguration()
    c.set(f.root, zone: .normal)
    let ch = try #require(
        CleanupPlanner(configuration: c, home: f.root, probe: P()).plan().candidates.first {
            $0.rule.id == "xcode-derived-data"
        })
    return (f, ch)
}
private func make(_ f: Fixture, _ j: URL) -> CleanupExecutor {
    var c = ZoneConfiguration()
    c.set(f.root, zone: .normal)
    return CleanupExecutor(configuration: c, home: f.root, probe: P(), journal: CleanupJournal(url: j))
}
private func has(_ f: Fixture, _ p: String) -> Bool { FileManager.default.fileExists(atPath: f.url(p).path) }

@Test func qa2DotDotAfterLink() throws {
    let (f, ch) = try setup()
    try FileManager.default.createDirectory(at: f.url("liens"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: f.url("liens/l"), withDestinationURL: f.url("\(gradle)/sub"))
    let j = URL(filePath: f.root.path + "/liens/l/../j.jsonl")
    let r = make(f, j).execute(selection: [ch], trasher: Bin(bin: f.url("bin")))
    #expect(r.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(!has(f, "\(gradle)/j.jsonl"))
    #expect(has(f, "\(derived)/a"))
}
@Test func qa2RelativePathViaLink() throws {
    let (f, ch) = try setup()
    try FileManager.default.createSymbolicLink(at: f.url("l"), withDestinationURL: f.url(gradle))
    let old = FileManager.default.currentDirectoryPath
    FileManager.default.changeCurrentDirectoryPath(f.root.path)
    defer { FileManager.default.changeCurrentDirectoryPath(old) }
    let r = make(f, URL(filePath: "l/j.jsonl")).execute(selection: [ch], trasher: Bin(bin: f.url("bin")))
    #expect(r.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(!has(f, "\(gradle)/j.jsonl"))
}
@Test func qa2Cascade() throws {
    let (f, ch) = try setup()
    try FileManager.default.createSymbolicLink(at: f.url("l1"), withDestinationURL: f.url(gradle))
    try FileManager.default.createSymbolicLink(at: f.url("l2"), withDestinationURL: f.url("l1"))
    try FileManager.default.createSymbolicLink(at: f.url("l3"), withDestinationURL: f.url("l2"))
    let r = make(f, f.url("l3/nouveau/j.jsonl")).execute(selection: [ch], trasher: Bin(bin: f.url("bin")))
    #expect(r.map(\.outcome) == [.failed("journal inaccessible")])
    #expect(!has(f, "\(gradle)/nouveau"))
    #expect(has(f, "\(derived)/a"))
}
@Test func qa2Vanished() throws {
    let (f, ch) = try setup()
    var run = make(f, f.url("journal/j.jsonl"))
    let o = f.url(derived)
    let gone = f.url("disparu")
    run.beforeTrash = { _ in try? FileManager.default.moveItem(at: o, to: gone) }
    let r = run.execute(selection: [ch], trasher: Bin(bin: f.url("bin")))
    #expect(r[0].outcome != .done)
    #expect(!has(f, "bin"))
    print("VANISHED", r[0].outcome)
}
