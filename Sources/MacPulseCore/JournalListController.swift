import Foundation
import Observation

/// État de l'écran Journal : lecture seule de `CleanupJournal`, plus récent en premier.
/// Le fichier n'est jamais créé, ni modifié, même s'il est illisible.
@MainActor
@Observable
public final class JournalListController {
    public enum State: Equatable, Sendable {
        case idle
        case loading
        case loaded([JournalEntry])
        case failed
    }

    public private(set) var state: State = .idle

    private let journal: CleanupJournal
    private var task: Task<Void, Never>?

    public init(
        journal: CleanupJournal = CleanupJournal(
            url: URL.applicationSupportDirectory.appending(path: "MacPulse/journal.jsonl"))
    ) {
        self.journal = journal
    }

    public func waitForLoad() async {
        await task?.value
    }

    public func load() {
        task?.cancel()
        state = .loading
        let journal = journal
        task = Task {
            let outcome = await Task.detached(priority: .userInitiated) { Self.read(journal) }.value
            if !Task.isCancelled { state = outcome }
        }
    }

    nonisolated static func read(_ journal: CleanupJournal) -> State {
        guard FileManager.default.fileExists(atPath: journal.url.path(percentEncoded: false)) else {
            return .loaded([])
        }
        guard let all = try? journal.entries() else { return .failed }
        func key(_ entry: JournalEntry) -> String { "\(entry.ruleID)\u{0}\(entry.path)" }
        // Une « intention » suivie, plus tard, de son résultat n'est qu'une étape : on ne garde que le résultat.
        var lastFinished: [String: Int] = [:]
        for (index, entry) in all.enumerated() where entry.result != "intention" { lastFinished[key(entry)] = index }
        let shown = all.enumerated().filter { index, entry in
            entry.result != "intention" || (lastFinished[key(entry)] ?? -1) < index
        }.map(\.element)
        return .loaded(
            shown.enumerated().sorted { ($0.element.date, $0.offset) > ($1.element.date, $1.offset) }.map(\.element))
    }
}
