import Foundation
import Observation

/// État de l'écran Nettoyage : simulation, sélection, confirmation et exécution des seuls éléments choisis.
/// Les dépendances (fichier de zones, simulation) sont injectables pour les tests.
@MainActor
@Observable
public final class CleanupListController {
    public enum State: Equatable, Sendable {
        case idle
        case running
        case done(CleanupPlan)
        case failed
    }

    public typealias Runner = @Sendable (ZoneConfiguration) -> CleanupPlan

    public private(set) var state: State = .idle
    public private(set) var configuration = ZoneConfiguration()
    public private(set) var configurationUnreadable = false

    /// Exécute les éléments choisis (jamais d'autres) et rend un résultat par élément.
    public typealias Executor = @Sendable (ZoneConfiguration, [CleanupCandidate]) -> [CleanupResult]

    public private(set) var selection = CleanupSelection()
    /// Récapitulatif affiché avant l'action ; `nil` hors confirmation.
    public private(set) var confirmation: CleanupSummary?
    public private(set) var isCleaning = false
    /// Résultat du dernier nettoyage, jusqu'à ce que l'utilisateur le ferme.
    public private(set) var results: [CleanupResult]?

    private let store: ZoneStore
    private let runner: Runner
    private let executor: Executor
    private var task: Task<Void, Never>?
    private var cleanTask: Task<Void, Never>?

    public init(
        store: ZoneStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        runner: Runner? = nil,
        journal: CleanupJournal = CleanupJournal(
            url: URL.applicationSupportDirectory.appending(path: "MacPulse/journal.jsonl")),
        executor: Executor? = nil
    ) {
        self.store = store
        self.executor =
            executor ?? { configuration, items in
                CleanupExecutor(
                    configuration: configuration, home: home, probe: SystemProcessProbe(), journal: journal
                ).execute(selection: items, trasher: SystemTrasher(), runner: SystemCommandRunner(home: home))
            }
        self.runner =
            runner ?? { configuration in
                CleanupPlanner(configuration: configuration, home: home, probe: SystemProcessProbe()).plan()
            }
    }

    /// Aucun dossier « à analyser » : la simulation n'a rien à lire.
    public var hasNoAllowedFolder: Bool { configuration.scanRoots.isEmpty }

    public func waitForRun() async {
        await task?.value
    }

    public func waitForClean() async {
        await cleanTask?.value
    }

    public var plan: CleanupPlan? {
        if case .done(let plan) = state { plan } else { nil }
    }

    /// « Nettoyer » n'est actif qu'avec au moins un élément coché.
    public var canClean: Bool { !selection.isEmpty && !isCleaning && plan != nil }

    public func toggle(_ candidate: CleanupCandidate) {
        guard !isCleaning, confirmation == nil else { return }
        selection.toggle(candidate)
    }

    public func requestConfirmation() {
        guard canClean, confirmation == nil, let plan else { return }
        let items = selection.items(in: plan)
        guard !items.isEmpty else { return }
        confirmation = CleanupSummary(items: items)
    }

    /// Annuler ne touche à rien : ni disque, ni journal.
    public func cancelConfirmation() {
        confirmation = nil
    }

    /// Sans récapitulatif affiché, ne fait rien. N'exécute que les éléments du récapitulatif.
    public func confirm() {
        guard let summary = confirmation, !isCleaning else { return }
        let items = summary.items.filter(CleanupSelection.isSelectable)
        confirmation = nil
        guard !items.isEmpty else { return }
        // Zones relues à l'instant de agir : une exclusion posée depuis la recherche compte. Échec fermé.
        let snapshot: ZoneConfiguration
        do {
            snapshot = try store.load()
        } catch {
            configurationUnreadable = true
            return
        }
        configuration = snapshot
        let executor = executor
        isCleaning = true
        cleanTask = Task {
            let outcome = await Task.detached(priority: .userInitiated) { executor(snapshot, items) }.value
            results = outcome
            selection = CleanupSelection()
            isCleaning = false
        }
    }

    /// Ferme le résultat et relance la recherche : la liste reflète le disque.
    public func dismissResults() {
        guard !isCleaning else { return }
        results = nil
        start()
    }

    /// Relit les zones, puis simule. Une configuration illisible bloque tout (échec fermé).
    public func start() {
        guard !isCleaning else { return }
        selection = CleanupSelection()
        confirmation = nil
        task?.cancel()
        task = nil
        do {
            configuration = try store.load()
            configurationUnreadable = false
        } catch {
            configurationUnreadable = true
            state = .idle
            return
        }
        guard !configuration.scanRoots.isEmpty else {
            state = .idle
            return
        }
        state = .running
        let snapshot = configuration
        let runner = runner
        task = Task {
            let plan = await Task.detached(priority: .userInitiated) { runner(snapshot) }.value
            if !Task.isCancelled { state = .done(plan) }
        }
    }

    public func cancel() {
        task?.cancel()
        task = nil
        if state == .running { state = .idle }
    }
}
