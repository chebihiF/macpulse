import Foundation

/// Un cache que l'application sait nettoyer. Description seule : aucune action sur le disque.
public struct CleanupRule: Identifiable, Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case trash
        /// Identifiant d'une commande officielle de l'outil, et non une ligne de commande à exécuter.
        case command(String)
    }

    public enum Risk: Equatable, Sendable {
        case green
        case orange
    }

    public enum Reversibility: Equatable, Sendable {
        case trash
        case recreatable
        case permanent
    }

    public let id: String
    public let name: String
    public let action: Action
    public let risk: Risk
    public let consequence: String
    public let reversibility: Reversibility
    public let blockingProcesses: [String]
    /// Emplacements par défaut, relatifs au dossier personnel.
    private let relativePaths: [String]

    // Non public : seul le catalogue crée des règles, la liste blanche reste fermée.
    init(
        id: String, name: String, relativePaths: [String], action: Action, risk: Risk,
        consequence: String, reversibility: Reversibility, blockingProcesses: [String]
    ) {
        self.id = id
        self.name = name
        self.relativePaths = relativePaths
        self.action = action
        self.risk = risk
        self.consequence = consequence
        self.reversibility = reversibility
        self.blockingProcesses = blockingProcesses
    }

    public func locations(home: URL) -> [URL] {
        relativePaths.map { home.appending(path: $0, directoryHint: .isDirectory) }
    }
}
