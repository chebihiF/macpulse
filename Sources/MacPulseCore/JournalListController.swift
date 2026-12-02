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
        // Une « intention » suivie de son résultat n'est qu'une étape : on ne garde que le résultat.
        let finished = Set(all.filter { $0.result != "intention" }.map { "\($0.ruleID)\u{0}\($0.path)" })
        let shown = all.filter { $0.result != "intention" || !finished.contains("\($0.ruleID)\u{0}\($0.path)") }
        return .loaded(
            shown.enumerated().sorted { ($0.element.date, $0.offset) > ($1.element.date, $1.offset) }.map(\.element))
    }
}
