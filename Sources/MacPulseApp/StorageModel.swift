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

    /// Règles d'exclusion dont le dossier est introuvable et que l'utilisateur n'a pas confirmées.
    var pendingUnresolved: [ZoneFolder] {
        configuration.unresolvedRules.filter { !confirmedUnresolved.contains($0.path) }
    }

    private var confirmedUnresolved: Set<String> = []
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
        guard pendingUnresolved.isEmpty else { return }
        let scanner = StorageScanner(configuration: configuration)
        let confirmed = confirmedUnresolved
        scanTask = Task {
            let work = Task.detached(priority: .userInitiated) { try scanner.scanAll(confirmedUnresolved: confirmed) }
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

    /// Confirmation explicite : analyser malgré les règles introuvables actuelles.
    func confirmUnresolved() {
        confirmedUnresolved.formUnion(configuration.unresolvedRules.map(\.path))
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        if scan == .running { scan = .idle }
    }
}
