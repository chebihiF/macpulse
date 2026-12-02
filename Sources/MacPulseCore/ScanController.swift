import Foundation
import Observation

/// État de l'analyse : scan en cours, annulation, règles introuvables à confirmer, zones modifiées pendant l'analyse.
/// Les dépendances (fichier de zones, exécution du scan) sont injectables pour les tests.
@MainActor
@Observable
public final class ScanController {
    public enum Scan: Equatable, Sendable {
        case idle
        case running
        case done(ScanReport)
        case failed
    }

    public typealias Runner = @Sendable (ZoneConfiguration, Set<String>) throws -> ScanReport

    public private(set) var configuration = ZoneConfiguration()
    public private(set) var configurationUnreadable = false
    public private(set) var saveFailed = false
    public private(set) var scan: Scan = .idle

    /// Règles introuvables non confirmées, calculées à chaque lecture de la configuration (jamais au rendu).
    public private(set) var pendingUnresolved: [ZoneFolder] = []

    /// Confirmation valable pour la prochaine analyse seulement.
    private var confirmedUnresolved: Set<String> = []
    private let store: ZoneStore
    private let runner: Runner
    private var scanTask: Task<Void, Never>?

    public init(
        store: ZoneStore,
        runner: @escaping Runner = { configuration, confirmed in
            try StorageScanner(configuration: configuration).scanAll(confirmedUnresolved: confirmed)
        }
    ) {
        self.store = store
        self.runner = runner
        reload()
    }

    /// Attend la fin de la tâche d'analyse courante (tests).
    public func waitForScan() async {
        await scanTask?.value
    }

    /// Relit le fichier : une exclusion ajoutée ailleurs doit s'appliquer avant d'analyser ou d'écrire.
    @discardableResult
    private func reload() -> Bool {
        do {
            configuration = try store.load()
            pendingUnresolved = configuration.unresolvedRules
            confirmedUnresolved = []
            configurationUnreadable = false
        } catch {
            configurationUnreadable = true
            pendingUnresolved = []
            confirmedUnresolved = []
            cancel()
            scan = .idle
        }
        return !configurationUnreadable
    }

    public func set(_ url: URL, zone: Zone) {
        update { $0.set(url, zone: zone) }
    }

    public func remove(_ folder: ZoneFolder) {
        update { $0.remove(folder) }
    }

    /// Une configuration illisible n'est jamais écrasée. Tout changement annule l'analyse et son résultat.
    private func update(_ change: (inout ZoneConfiguration) -> Void) {
        guard !configurationUnreadable, reload() else { return }
        var updated = configuration
        change(&updated)
        cancel()
        scan = .idle
        confirmedUnresolved = []
        do {
            try store.save(updated)
            configuration = updated
            pendingUnresolved = updated.unresolvedRules
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    /// Pas d'analyse tant qu'un changement n'est pas enregistré : il pouvait ajouter une exclusion.
    public func start() {
        let confirmed = confirmedUnresolved
        confirmedUnresolved = []
        guard !configurationUnreadable, !saveFailed, reload() else { return }
        pendingUnresolved = pendingUnresolved.filter { !confirmed.contains($0.path) }
        // Échec fermé : tant qu'une règle introuvable n'est pas confirmée, rien ne démarre.
        guard pendingUnresolved.isEmpty else {
            cancel()
            scan = .idle
            return
        }
        cancel()
        scan = .running
        let snapshot = configuration
        let runner = runner
        scanTask = Task {
            let work = Task.detached(priority: .userInitiated) { try runner(snapshot, confirmed) }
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

    /// Confirme exactement les règles affichées (leurs chemins), puis lance l'analyse.
    public func confirmUnresolved(_ paths: [String]) {
        confirmedUnresolved = Set(paths)
        start()
    }

    public func cancel() {
        scanTask?.cancel()
        scanTask = nil
        if scan == .running { scan = .idle }
    }
}
