import Foundation
import MacPulseCore
import Observation

@MainActor
@Observable
final class StorageModel {
    enum Scan: Equatable {
        case idle
        case running
        case done(ScanReport)
        case failed
    }

    private(set) var configuration = ZoneConfiguration()
    private(set) var configurationUnreadable = false
    private(set) var saveFailed = false
    private(set) var scan: Scan = .idle

    private let store: ZoneStore
    private var scanTask: Task<Void, Never>?

    init(store: ZoneStore = .standard) {
        self.store = store
        reload()
    }

    /// Relit le fichier : une exclusion ajoutée ailleurs doit s'appliquer avant d'analyser ou d'écrire.
    @discardableResult
    private func reload() -> Bool {
        do {
            configuration = try store.load()
            configurationUnreadable = false
        } catch {
            configurationUnreadable = true
            cancel()
            scan = .idle
        }
        return !configurationUnreadable
    }

    func set(_ url: URL, zone: Zone) {
        update { $0.set(url, zone: zone) }
    }

    func remove(_ folder: ZoneFolder) {
        update { $0.remove(folder) }
    }

    /// Une configuration illisible n'est jamais écrasée. Tout changement annule l'analyse et son résultat.
    private func update(_ change: (inout ZoneConfiguration) -> Void) {
        guard !configurationUnreadable, reload() else { return }
        var updated = configuration
        change(&updated)
        cancel()
        scan = .idle
        do {
            try store.save(updated)
            configuration = updated
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    /// Pas d'analyse tant qu'un changement n'est pas enregistré : il pouvait ajouter une exclusion.
    func start() {
        guard !configurationUnreadable, !saveFailed, reload() else { return }
        cancel()
        scan = .running
        let scanner = StorageScanner(configuration: configuration)
        scanTask = Task {
            let work = Task.detached(priority: .userInitiated) { try scanner.scanAll() }
            do {
                let report = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                if !Task.isCancelled { scan = .done(report) }
            } catch {
                if !Task.isCancelled { scan = .failed }
            }
        }
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        if scan == .running { scan = .idle }
    }
}
