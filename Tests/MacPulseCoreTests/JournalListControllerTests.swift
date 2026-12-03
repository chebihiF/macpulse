import Foundation
import Testing

@testable import MacPulseCore

@MainActor
@Suite struct JournalListControllerTests {
    private func entry(_ day: Double, _ id: String, _ result: String) -> JournalEntry {
        JournalEntry(
            date: Date(timeIntervalSince1970: 1_700_000_000 + day * 86_400), ruleID: id,
            path: "/fake/\(id)", size: 1_000, action: "trash", result: result)
    }

    @Test func listsTwoActionsNewestFirst() async throws {
        let fixture = try Fixture()
        let journal = CleanupJournal(url: fixture.url("j/journal.jsonl"))
        try journal.prepare()
        try journal.append(entry(0, "old", "done"))
        try journal.append(entry(2, "new", "skipped: motif"))
        let controller = JournalListController(journal: journal)
        controller.load()
        #expect(controller.state == .loading)
        await controller.waitForLoad()
        #expect(controller.state == .loaded([entry(2, "new", "skipped: motif"), entry(0, "old", "done")]))
    }

    @Test func skipsCorruptedLineAndCountsIt() async throws {
        let fixture = try Fixture()
        let journal = CleanupJournal(url: fixture.url("journal.jsonl"))
        try journal.prepare()
        try journal.append(entry(0, "a", "done"))
        let handle = try FileHandle(forWritingTo: journal.url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{pas du json\n".utf8))
        try handle.close()
        try journal.append(entry(1, "b", "done"))
        let controller = JournalListController(journal: journal)
        controller.load()
        await controller.waitForLoad()
        #expect(controller.state == .loaded([entry(1, "b", "done"), entry(0, "a", "done")]))
        #expect(controller.skippedLines == 1)
    }

    @Test func hidesIntentionOnceResultKnown() async throws {
        let fixture = try Fixture()
        let journal = CleanupJournal(url: fixture.url("journal.jsonl"))
        try journal.prepare()
        try journal.append(entry(0, "a", "intention"))
        try journal.append(entry(0, "a", "done"))
        try journal.append(entry(1, "b", "intention"))
        let controller = JournalListController(journal: journal)
        controller.load()
        await controller.waitForLoad()
        #expect(controller.state == .loaded([entry(1, "b", "intention"), entry(0, "a", "done")]))
    }

    @Test func keepsInterruptedIntentionAfterOlderDone() async throws {
        let fixture = try Fixture()
        let journal = CleanupJournal(url: fixture.url("journal.jsonl"))
        try journal.prepare()
        try journal.append(entry(0, "a", "done"))
        try journal.append(entry(1, "a", "intention"))
        let controller = JournalListController(journal: journal)
        controller.load()
        await controller.waitForLoad()
        #expect(controller.state == .loaded([entry(1, "a", "intention"), entry(0, "a", "done")]))
    }

    @Test func missingJournalIsEmptyAndNotCreated() async throws {
        let fixture = try Fixture()
        let url = fixture.url("none/journal.jsonl")
        let controller = JournalListController(journal: CleanupJournal(url: url))
        controller.load()
        await controller.waitForLoad()
        #expect(controller.state == .loaded([]))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func fullyCorruptedJournalIsEmptyReportedAndUntouched() async throws {
        let fixture = try Fixture()
        let url = fixture.url("journal.jsonl")
        let bytes = Data("{pas du json\n\u{0}\u{1}".utf8)
        try bytes.write(to: url)
        let controller = JournalListController(journal: CleanupJournal(url: url))
        controller.load()
        await controller.waitForLoad()
        #expect(controller.state == .loaded([]))
        #expect(controller.skippedLines == 2)
        #expect(try Data(contentsOf: url) == bytes)
    }
}
