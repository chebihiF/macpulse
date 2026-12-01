import Foundation
import Testing

@testable import MacPulseCore

/// Une zone exclue ne doit jamais être lue, listée ni comptée dans les tailles, même via un lien.
@Suite struct ZoneBypassTests {
    private let manager = FileManager.default

    private func link(_ from: URL, to destination: URL) throws {
        try manager.createSymbolicLink(at: from, withDestinationURL: destination)
    }

    private func scan(_ entries: [(URL, Zone)]) throws -> ScanReport {
        var zones = ZoneConfiguration()
        for (url, zone) in entries {
            zones.set(url, zone: zone)
        }
        return try StorageScanner(configuration: zones).scanAll()
    }

    @Test func anExclusionChosenThroughALinkProtectsTheTarget() throws {
        let fixture = try Fixture()
        try fixture.file("root/secret/private.pdf")
        try link(fixture.url("alias"), to: fixture.url("root/secret"))

        let report = try scan([(fixture.url("root"), .normal), (fixture.url("alias"), .excluded)])

        #expect(report.totalSize == 0)
        #expect(report.excludedCount == 1)
    }

    @Test func aLinkToAnExcludedFolderIsIgnoredAndNotCounted() throws {
        let fixture = try Fixture()
        try fixture.file("root/secret/private.pdf")
        try link(fixture.url("root/shortcut"), to: fixture.url("root/secret"))

        let report = try scan([(fixture.url("root"), .normal), (fixture.url("root/secret"), .excluded)])

        #expect(report.totalSize == 0)
        #expect(report.excludedCount == 1)
        #expect(report.items.isEmpty)
    }

    @Test(arguments: ["chosen", "parent"])
    func aChosenFolderLaterRedirectedByALinkIsNotRead(replaced: String) throws {
        let fixture = try Fixture()
        try fixture.file("parent/chosen/a.txt")
        try fixture.file("never/chosen/private.pdf")
        var zones = ZoneConfiguration()
        zones.set(fixture.url("parent/chosen"), zone: .normal)

        let old = replaced == "parent" ? "parent" : "parent/chosen"
        let new = replaced == "parent" ? "never" : "never/chosen"
        try manager.removeItem(at: fixture.url(old))
        try link(fixture.url(old), to: fixture.url(new))
        let report = try StorageScanner(configuration: zones).scanAll()

        #expect(report.totalSize == 0)
        #expect(report.items.isEmpty)
        #expect(report.unreadableCount == 1)
    }

    @Test(arguments: ["", "relative/dir", "~/x"])
    func aStoredPathThatIsNotAbsoluteMakesTheFileUnreadable(path: String) throws {
        let fixture = try Fixture()
        let json = #"{"folders":[{"path":"\#(path)","zone":"normal"}]}"#
        try Data(json.utf8).write(to: fixture.url("zones.json"))

        #expect(throws: (any Error).self) { try ZoneStore(file: fixture.url("zones.json")).load() }
    }
}
