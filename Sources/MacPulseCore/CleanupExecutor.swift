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
}

/// Exécute uniquement les éléments explicitement choisis, par la corbeille, avec journal.
///
/// Limites connues :
/// - la détection de processus est fragile : le système tronque les noms à 16 caractères ;
/// - `CleanupPlanner.plan()` n'est pas annulable ;
/// - les règles à commande officielle ne sont pas exécutées ici et sont ignorées (`brew cleanup`
///   agit hors du dossier personnel ; les tailles de pnpm et uv sont possiblement surestimées).
public struct CleanupExecutor: Sendable {
    private let planner: CleanupPlanner
    private let home: URL
    private let journal: CleanupJournal

    public init(configuration: ZoneConfiguration, home: URL, probe: any ProcessProbe, journal: CleanupJournal) {
        planner = CleanupPlanner(configuration: configuration, home: home, probe: probe)
        self.home = home
        self.journal = journal
    }

    /// Pas de variante « tout nettoyer » : seule la sélection est traitée.
    public func execute(selection: [CleanupCandidate], trasher: any Trasher) -> [CleanupResult] {
        // Journal non inscriptible : aucune action.
        do {
            try journal.prepare()
        } catch {
            return selection.map { CleanupResult(location: $0.location, outcome: .failed("journal inaccessible")) }
        }
        var seen: Set<URL> = []
        return selection.map { chosen in
            guard seen.insert(chosen.location).inserted else {
                return CleanupResult(location: chosen.location, outcome: .skipped("choisi deux fois"))
            }
            return run(chosen, trasher: trasher)
        }
    }

    private func run(_ chosen: CleanupCandidate, trasher: any Trasher) -> CleanupResult {
        func finish(_ outcome: CleanupResult.Outcome, size: Int64? = nil) -> CleanupResult {
            let text: String =
                switch outcome {
                case .done: "done"
                case .skipped(let reason): "skipped: \(reason)"
                case .failed(let reason): "failed: \(reason)"
                }
            // Un échec d'écriture ici ne peut rien défaire : l'intention a déjà été journalisée.
            try? journal.append(entry(chosen, size: size, result: text))
            return CleanupResult(location: chosen.location, outcome: outcome)
        }

        // Règle du catalogue et emplacement par défaut de cette règle.
        guard let rule = CleanupCatalog.rules.first(where: { $0 == chosen.rule }),
            rule.locations(home: home).contains(where: { PathKey($0) == PathKey(chosen.location) })
        else { return finish(.skipped("hors du catalogue")) }
        guard rule.action == .trash else { return finish(.skipped("nettoyage par commande, non géré ici")) }

        // Revérification juste avant d'agir : zone, lien, volume, zone protégée, processus.
        let fresh: CleanupCandidate
        switch planner.reinspect(rule, at: chosen.location) {
        case .failure(let rejection): return finish(.skipped(rejection.reason))
        case .success(let candidate): fresh = candidate
        }
        if let reason = fresh.blockedReason { return finish(.skipped(reason), size: fresh.size) }

        // L'intention est écrite avant l'action ; sans elle, rien n'est déplacé.
        do {
            try journal.append(entry(chosen, size: fresh.size, result: "intention"))
        } catch {
            return CleanupResult(location: chosen.location, outcome: .failed("journal inaccessible"))
        }
        do {
            try trasher.trash(chosen.location)
        } catch {
            return finish(.failed("corbeille impossible"), size: fresh.size)
        }
        return finish(.done, size: fresh.size)
    }

    private func entry(_ chosen: CleanupCandidate, size: Int64?, result: String) -> JournalEntry {
        JournalEntry(
            date: Date(), ruleID: chosen.rule.id, path: chosen.location.path(percentEncoded: false),
            size: size ?? chosen.size, action: "trash", result: result)
    }
}
