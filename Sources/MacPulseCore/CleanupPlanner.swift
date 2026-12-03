import Foundation

/// Un cache trouvé par la simulation. Rien n'y indique un choix : la simulation ne coche rien.
public struct CleanupCandidate: Equatable, Sendable, Identifiable {
    public let rule: CleanupRule
    public let location: URL
    public let size: Int64
    public let creationDate: Date?
    /// La plus récente du dossier et de son contenu lu.
    public let modificationDate: Date?
    /// `nil` : inconnue. La date d'accès du système n'est pas fiable et n'est pas utilisée.
    public let lastUsedDate: Date?
    public let blockedReason: String?
    /// Vrai si le contenu n'a pas pu être lu entièrement (la vue n'a pas à lire le motif).
    public let hasUnreadableContent: Bool

    public var id: URL { location }

    public init(
        rule: CleanupRule, location: URL, size: Int64, creationDate: Date?, modificationDate: Date?,
        lastUsedDate: Date?, blockedReason: String?, hasUnreadableContent: Bool = false
    ) {
        self.rule = rule
        self.location = location
        self.size = size
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.lastUsedDate = lastUsedDate
        self.blockedReason = blockedReason
        self.hasUnreadableContent = hasUnreadableContent
    }
}

public struct CleanupPlan: Equatable, Sendable {
    /// Du plus gros au plus petit.
    public let candidates: [CleanupCandidate]
    /// Règles dont un emplacement a été écarté, avec le motif. Un emplacement simplement absent n'y figure pas.
    public let skipped: [CleanupSkip]

    public var hasUnreadableContent: Bool { candidates.contains { $0.hasUnreadableContent } }

    public init(candidates: [CleanupCandidate], skipped: [CleanupSkip] = []) {
        self.candidates = candidates
        self.skipped = skipped
    }
}

public struct CleanupSkip: Equatable, Sendable, Identifiable {
    public let rule: CleanupRule
    public let reason: SkipReason

    public var id: String { rule.id + reason.rawValue }
}

/// Motif pour lequel un emplacement est écarté ; le texte brut est celui affiché et journalisé.
public enum SkipReason: String, Equatable, Sendable {
    case outsideAllowedZone = "dossier hors zone autorisée"
    case symbolicLink = "lien symbolique"
    case otherVolume = "autre volume"
    case absentOrLink = "emplacement absent ou lien symbolique"
}

/// Simule le nettoyage des caches du catalogue. Lecture des métadonnées uniquement.
public struct CleanupPlanner: Sendable {
    private let configuration: ZoneConfiguration
    private let home: URL
    private let probe: any ProcessProbe

    public init(configuration: ZoneConfiguration, home: URL, probe: any ProcessProbe) {
        self.configuration = configuration
        self.home = home
        self.probe = probe
    }

    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey, .totalFileAllocatedSizeKey,
        .creationDateKey, .contentModificationDateKey,
    ]

    private struct Measure {
        /// Mesuré par emplacement : un fichier lié aussi hors de l'emplacement, ou entre deux
        /// emplacements, ne compte pas (sous-estimation voulue : jamais de libérable annoncé à tort).
        var releasable = ReleasableSize()
        var size: Int64 { releasable.total }
        var modificationDate: Date?
        var hasUnreadableContent = false
    }

    /// Non annulable. La détection de processus est fragile (noms tronqués à 16 caractères) ; les tailles
    /// de pnpm et uv sont possiblement surestimées ; `brew cleanup` agit hors du dossier personnel.
    public func plan() -> CleanupPlan {
        let running = probe.runningProcesses().map { Set($0.map { $0.lowercased() }) }
        var candidates: [CleanupCandidate] = []
        var skipped: [CleanupSkip] = []
        for rule in CleanupCatalog.rules {
            for location in rule.locations(home: home) {
                switch inspect(rule, at: location, running: running) {
                case .success(let candidate): candidates.append(candidate)
                case .failure(let rejection):
                    if rejection.skip != .absentOrLink {
                        skipped.append(CleanupSkip(rule: rule, reason: rejection.skip))
                    }
                }
            }
        }
        return CleanupPlan(
            candidates: candidates.sorted { ($0.size, $1.rule.id) > ($1.size, $0.rule.id) },
            skipped: skipped)
    }

    /// Motif pour lequel un emplacement n'est pas un candidat.
    struct Rejection: Error, Equatable {
        let skip: SkipReason
        var reason: String { skip.rawValue }
    }

    /// Réexamine un emplacement à l'instant présent (utilisé aussi juste avant une action).
    /// Les processus sont relus à chaque appel.
    func reinspect(_ rule: CleanupRule, at location: URL) -> Result<CleanupCandidate, Rejection> {
        let running = probe.runningProcesses().map { Set($0.map { $0.lowercased() }) }
        return inspect(rule, at: location, running: running)
    }

    /// Échec : emplacement absent, interdit, atteint par un lien ou sur un autre volume.
    private func inspect(_ rule: CleanupRule, at location: URL, running: Set<String>?) -> Result<
        CleanupCandidate, Rejection
    > {
        // Les zones sont vérifiées sur le chemin écrit, avant toute lecture de l'emplacement.
        let key = PathKey.literal(location.path(percentEncoded: false))
        let folders = configuration.folders.map {
            (zone: $0.zone, written: PathKey.literal($0.path), resolved: PathKey(URL(filePath: $0.path)))
        }
        let restricted = folders.filter { $0.zone != .normal }.flatMap { [$0.written, $0.resolved] }
        guard folders.contains(where: { $0.zone == .normal && key.isInside($0.written) }),
            !restricted.contains(where: { key.isInside($0) })
        else { return .failure(Rejection(skip: .outsideAllowedZone)) }

        // Un emplacement ou un parent devenu un lien mènerait ailleurs.
        guard PathKey(location) == key else { return .failure(Rejection(skip: .symbolicLink)) }
        guard !crossesVolume(location) else { return .failure(Rejection(skip: .otherVolume)) }
        guard let values = try? location.resourceValues(forKeys: Self.keys), values.isDirectory == true,
            values.isSymbolicLink != true
        else { return .failure(Rejection(skip: .absentOrLink)) }

        var measure = Measure(modificationDate: values.contentModificationDate)
        read(location, key: key, restricted: restricted, into: &measure)

        let isProtected = restricted.contains { $0.isInside(key) }
        let blockedReason: String? =
            if isProtected {
                "contient une zone protégée"
            } else if measure.hasUnreadableContent {
                "contient des éléments illisibles"
            } else {
                processReason(rule, running: running)
            }
        return .success(
            CleanupCandidate(
                rule: rule, location: location, size: measure.size, creationDate: values.creationDate,
                modificationDate: measure.modificationDate, lastUsedDate: nil, blockedReason: blockedReason,
                hasUnreadableContent: measure.hasUnreadableContent))
    }

    /// Vrai si un dossier entre le dossier personnel et l'emplacement est un point de montage.
    private func crossesVolume(_ location: URL) -> Bool {
        var current = location
        while current.pathComponents.count > home.pathComponents.count {
            if (try? current.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true { return true }
            current.deleteLastPathComponent()
        }
        return false
    }

    private func processReason(_ rule: CleanupRule, running: Set<String>?) -> String? {
        guard let running else {
            return rule.blockingProcesses.first.map { "impossible de vérifier si \($0) est ouvert" }
        }
        return rule.blockingProcesses
            .first { running.contains($0.lowercased()) }
            .map { "\($0) est ouvert" }
    }

    /// Les liens, les autres volumes et les zones protégées ne sont ni suivis ni lus.
    private func read(_ directory: URL, key: PathKey, restricted: [PathKey], into measure: inout Measure) {
        guard
            let children = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(Self.keys))
        else {
            measure.hasUnreadableContent = true
            return
        }
        for child in children {
            let childKey = key.appending(child.lastPathComponent)
            if restricted.contains(where: { childKey.isInside($0) }) { continue }
            guard let values = try? child.resourceValues(forKeys: Self.keys) else {
                measure.hasUnreadableContent = true
                continue
            }
            if values.isSymbolicLink == true || values.isVolume == true { continue }

            if let date = values.contentModificationDate {
                measure.modificationDate = max(date, measure.modificationDate ?? date)
            }
            if values.isDirectory == true {
                read(child, key: childKey, restricted: restricted, into: &measure)
            } else {
                measure.releasable.add(child, size: Int64(values.totalFileAllocatedSize ?? 0))
            }
        }
    }
}
