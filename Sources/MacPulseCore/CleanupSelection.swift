import Foundation

/// Choix de l'utilisateur, élément par élément. Vide au départ : rien n'est jamais pré-coché,
/// et il n'existe aucune opération « tout sélectionner ».
public struct CleanupSelection: Equatable, Sendable {
    public private(set) var chosen: Set<URL> = []

    public init() {}

    /// Un élément bloqué, ou dont la règle est désactivée (`brew cleanup`), ne se coche pas.
    public static func isSelectable(_ candidate: CleanupCandidate) -> Bool {
        candidate.blockedReason == nil && candidate.rule.action != .command("brew-cleanup")
    }

    public func contains(_ candidate: CleanupCandidate) -> Bool { chosen.contains(candidate.location) }
    public var isEmpty: Bool { chosen.isEmpty }

    public mutating func toggle(_ candidate: CleanupCandidate) {
        guard Self.isSelectable(candidate) else { return }
        if !chosen.insert(candidate.location).inserted { chosen.remove(candidate.location) }
    }

    /// Les éléments cochés, dans l'ordre du plan, sans doublon, jamais un élément non sélectionnable.
    public func items(in plan: CleanupPlan) -> [CleanupCandidate] {
        var seen: Set<URL> = []
        return plan.candidates.filter {
            chosen.contains($0.location) && Self.isSelectable($0) && seen.insert($0.location).inserted
        }
    }
}

/// Récapitulatif avant confirmation : ce qui part à la corbeille, et ce qui est effacé pour de bon.
public struct CleanupSummary: Equatable, Sendable {
    public let trashed: [CleanupCandidate]
    public let permanent: [CleanupCandidate]

    public init(items: [CleanupCandidate]) {
        trashed = items.filter { $0.rule.action == .trash }
        permanent = items.filter { $0.rule.action != .trash }
    }

    public var count: Int { trashed.count + permanent.count }
    public var estimatedSize: Int64 { (trashed + permanent).reduce(0) { $0 + $1.size } }
    /// Seul ce qui va à la corbeille n'est pas libéré avant qu'elle soit vidée.
    public var needsEmptyingTrash: Bool { !trashed.isEmpty }
    public var items: [CleanupCandidate] { trashed + permanent }
}
