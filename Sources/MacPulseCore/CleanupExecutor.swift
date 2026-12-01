import Foundation

/// Met un dossier à la corbeille. Injectable : les tests n'utilisent jamais la vraie corbeille.
public protocol Trasher: Sendable {
    func trash(_ url: URL) throws
}

/// Corbeille du système. Ne supprime jamais directement : une erreur laisse l'élément en place.
public struct SystemTrasher: Trasher {
    public init() {}

    public func trash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

public struct CleanupResult: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case done
        case skipped(String)
        case failed(String)
    }

    public let location: URL
    public let outcome: Outcome
    /// Vrai si l'élément a été effacé pour de bon par la commande de l'outil (recréable par retéléchargement).
    public let permanent: Bool

    init(location: URL, outcome: Outcome, permanent: Bool = false) {
        self.location = location
        self.outcome = outcome
        self.permanent = permanent
    }
}

/// Exécute uniquement les éléments explicitement choisis, par la corbeille, avec journal.
///
/// Limites connues :
/// - la détection de processus est fragile : le système tronque les noms à 16 caractères ;
/// - `CleanupPlanner.plan()` n'est pas annulable ;
/// - les règles à commande officielle ne sont exécutées que si un `CommandRunner` est fourni, et
///   seulement si l'outil déclare le cache simulé ; sinon ignorées, sans repli sur la corbeille ;
/// - `brew cleanup` est désactivé : il agit hors du dossier personnel (Cellar) ;
/// - les tailles de pnpm et uv sont possiblement surestimées (journal et rapport).
public struct CleanupExecutor: Sendable {
    private let planner: CleanupPlanner
    private let home: URL
    private let journal: CleanupJournal
    /// Appelé juste avant le contrôle final et la corbeille ; sert aux tests pour simuler une course.
    var beforeTrash: @Sendable (URL) -> Void = { _ in }

    public init(configuration: ZoneConfiguration, home: URL, probe: any ProcessProbe, journal: CleanupJournal) {
        planner = CleanupPlanner(configuration: configuration, home: home, probe: probe)
        self.home = home
        self.journal = journal
    }

    /// Pas de variante « tout nettoyer » : seule la sélection est traitée.
    public func execute(selection: [CleanupCandidate], trasher: any Trasher, runner: (any CommandRunner)? = nil)
        -> [CleanupResult]
    {
        // Journal non inscriptible : aucune action.
        do {
            try journal.prepare(refusingInside: CleanupCatalog.rules.flatMap { $0.locations(home: home) })
        } catch {
            return selection.map { CleanupResult(location: $0.location, outcome: .failed("journal inaccessible")) }
        }
        var seen: Set<URL> = []
        return selection.map { chosen in
            guard seen.insert(chosen.location).inserted else {
                return CleanupResult(location: chosen.location, outcome: .skipped("choisi deux fois"))
            }
            return run(chosen, trasher: trasher, runner: runner)
        }
    }

    private func run(_ chosen: CleanupCandidate, trasher: any Trasher, runner: (any CommandRunner)?)
        -> CleanupResult
    {
        var action = "trash"
        func finish(_ outcome: CleanupResult.Outcome, size: Int64? = nil) -> CleanupResult {
            let text: String =
                switch outcome {
                case .done: "done"
                case .skipped(let reason): "skipped: \(reason)"
                case .failed(let reason): "failed: \(reason)"
                }
            // Un échec d'écriture ici ne peut rien défaire : l'intention a déjà été journalisée.
            try? journal.append(entry(chosen, size: size, action: action, result: text))
            let permanent = action != "trash" && outcome == .done
            return CleanupResult(location: chosen.location, outcome: outcome, permanent: permanent)
        }

        // Règle du catalogue et emplacement par défaut de cette règle.
        guard let rule = CleanupCatalog.rules.first(where: { $0 == chosen.rule }),
            rule.locations(home: home).contains(where: { PathKey($0) == PathKey(chosen.location) })
        else { return finish(.skipped("hors du catalogue")) }
        let official: OfficialCleanup?
        switch rule.action {
        case .trash:
            official = nil
        case .command(let id):
            if id == "brew-cleanup" {
                return finish(.skipped("brew cleanup désactivé : agit hors du dossier personnel"))
            }
            guard let runner, let found = OfficialCleanup.forAction(id) else {
                return finish(.skipped("nettoyage par commande, non géré ici"))
            }
            official = found
            action = "command: \(found.clean.display)"
        }

        // Revérification juste avant d'agir : zone, lien, volume, zone protégée, processus.
        let fresh: CleanupCandidate
        switch planner.reinspect(rule, at: chosen.location) {
        case .failure(let rejection): return finish(.skipped(rejection.reason))
        case .success(let candidate): fresh = candidate
        }
        if let reason = fresh.blockedReason { return finish(.skipped(reason), size: fresh.size) }

        // L'intention est écrite avant l'action ; sans elle, rien n'est déplacé ni lancé.
        do {
            try journal.append(entry(chosen, size: fresh.size, action: action, result: "intention"))
        } catch {
            return CleanupResult(location: chosen.location, outcome: .failed("journal inaccessible"))
        }
        if let official, let runner {
            return clean(chosen, official, runner: runner, size: fresh.size, finish: finish)
        }
        // Le parcours complet a pu durer : dernier contrôle rapide (chemin, lien) juste avant d'agir.
        beforeTrash(chosen.location)
        guard PathKey(chosen.location) == PathKey.literal(chosen.location.path(percentEncoded: false)) else {
            return finish(.skipped("lien symbolique"), size: fresh.size)
        }
        // URL neuf : aucune valeur en cache.
        let current = URL(filePath: chosen.location.path(percentEncoded: false))
        guard let values = try? current.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else {
            return finish(.skipped("introuvable"), size: fresh.size)
        }
        guard values.isSymbolicLink != true else { return finish(.skipped("lien symbolique"), size: fresh.size) }
        guard values.isDirectory == true else { return finish(.skipped("n'est plus un dossier"), size: fresh.size) }
        do {
            try trasher.trash(chosen.location)
        } catch {
            return finish(.failed("corbeille impossible"), size: fresh.size)
        }
        return finish(.done, size: fresh.size)
    }

    /// Aucune corbeille ici : en cas de doute, d'outil absent ou d'erreur, rien n'est supprimé.
    private func clean(
        _ chosen: CleanupCandidate, _ official: OfficialCleanup, runner: any CommandRunner, size: Int64,
        finish: (CleanupResult.Outcome, Int64?) -> CleanupResult
    ) -> CleanupResult {
        switch runner.run(official.query) {
        case .notFound:
            return finish(.failed("outil introuvable"), size)
        case .timedOut:
            return finish(.failed("délai dépassé"), size)
        case .finished(let status, _) where status != 0:
            return finish(.failed("l'outil n'a pas répondu"), size)
        case .finished(_, let output):
            guard let declared = official.declaredCache(from: output) else {
                return finish(.skipped("réponse de l'outil illisible"), size)
            }
            guard official.matches(declared, simulated: chosen.location) else {
                return finish(.skipped("cache déclaré par l'outil différent de celui simulé"), size)
            }
        }
        switch runner.run(official.clean) {
        case .notFound: return finish(.failed("outil introuvable"), size)
        case .timedOut: return finish(.failed("délai dépassé"), size)
        case .finished(let status, _) where status != 0: return finish(.failed("commande en échec"), size)
        case .finished: return finish(.done, size)
        }
    }

    private func entry(_ chosen: CleanupCandidate, size: Int64?, action: String, result: String) -> JournalEntry {
        JournalEntry(
            date: Date(), ruleID: chosen.rule.id, path: chosen.location.path(percentEncoded: false),
            size: size ?? chosen.size, action: action, result: result)
    }
}
