import Foundation
import Observation

/// État de l'écran Nettoyage (lecture seule) : lance la simulation et garde son résultat.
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

    private let store: ZoneStore
    private let runner: Runner
    private var task: Task<Void, Never>?

    public init(
        store: ZoneStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        runner: Runner? = nil
    ) {
        self.store = store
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

    /// Relit les zones, puis simule. Une configuration illisible bloque tout (échec fermé).
    public func start() {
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
