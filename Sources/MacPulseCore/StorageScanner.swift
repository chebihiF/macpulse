import Darwin
import Foundation

public struct StorageItem: Equatable, Sendable, Identifiable {
    public let url: URL
    public let size: Int64
    public let isDirectory: Bool

    public var id: URL { url }
    public var name: String { url.lastPathComponent }
}

public struct ScanReport: Equatable, Sendable {
    /// Éléments de premier niveau, du plus gros au plus petit.
    public var items: [StorageItem] = []
    public var sizeByCategory: [StorageCategory: Int64] = [:]
    public var unreadableCount = 0
    public var excludedCount = 0
    public var buildOnlyCount = 0
    /// Éléments dont le contenu n'est pas sur le disque (iCloud) : ni lus ni mesurés.
    public var cloudCount = 0

    public init() {}

    public var totalSize: Int64 { sizeByCategory.values.reduce(0, +) }
}

public struct RootNotAllowed: Error, Equatable {}

/// L'interdiction de télécharger n'a pas pu être posée : rien n'est lu.
/// Des règles ne trouvent plus leur dossier et l'utilisateur ne l'a pas confirmé : rien n'est analysé.
public struct UnresolvedRules: Error, Equatable {
    public let paths: [String]
}

public struct CloudPolicyUnavailable: Error, Equatable {}

/// Mesure l'espace occupé. Lecture des métadonnées uniquement : rien n'est ouvert, modifié ni supprimé.
public struct StorageScanner: Sendable {
    private let configuration: ZoneConfiguration
    private let isDataless: @Sendable (URL) -> Bool
    private let setMaterializationPolicy: @Sendable (Int32) -> Int32

    public init(configuration: ZoneConfiguration) {
        self.init(configuration: configuration, isDataless: Self.hasDatalessFlag)
    }

    init(
        configuration: ZoneConfiguration,
        isDataless: @escaping @Sendable (URL) -> Bool,
        setMaterializationPolicy: @escaping @Sendable (Int32) -> Int32 = {
            setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, $0)
        }
    ) {
        self.configuration = configuration
        self.isDataless = isDataless
        self.setMaterializationPolicy = setMaterializationPolicy
    }

    /// `lstat` ne lit que les métadonnées : aucun lien suivi, aucun contenu demandé.
    static func hasDatalessFlag(_ url: URL) -> Bool {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in
            path.map { lstat($0, &info) } ?? -1
        }
        return status == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
    }

    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey, .totalFileAllocatedSizeKey,
    ]

    /// Échec fermé : une règle introuvable non confirmée (`confirmedUnresolved`, chemins des règles) bloque toute l'analyse,
    /// car le dossier protégé a pu être déplacé n'importe où dans les zones analysées.
    public func scanAll(confirmedUnresolved: Set<String> = []) throws -> ScanReport {
        let pending = configuration.unresolvedRules.map(\.path).filter { !confirmedUnresolved.contains($0) }
        guard pending.isEmpty else { throw UnresolvedRules(paths: pending) }
        // La politique vaut pour ce fil seulement : l'analyse est synchrone et n'en change pas.
        let previous = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        guard previous >= 0, setMaterializationPolicy(IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0 else {
            throw CloudPolicyUnavailable()
        }
        defer { _ = setMaterializationPolicy(previous) }

        var report = ScanReport()
        let seen = SeenFiles()
        for root in configuration.scanRoots {
            try scan(root, seen: seen, into: &report)
        }
        report.items.sort { ($0.size, $1.name) > ($1.size, $0.name) }
        return report
    }

    private func scan(_ root: URL, seen: SeenFiles, into report: inout ScanReport) throws {
        guard configuration.zone(for: root) == .normal else { throw RootNotAllowed() }
        let restricted = configuration.folders
            .filter { $0.zone != .normal }
            .map { (key: PathKey(URL(filePath: $0.path)), zone: $0.zone) }
        // Un dossier choisi devenu un lien (lui ou un parent) mènerait ailleurs : il n'est pas lu.
        let key = PathKey(root)
        guard key == PathKey.literal(root.path(percentEncoded: false)) else {
            report.unreadableCount += 1
            return
        }
        if isDataless(root) {
            report.cloudCount += 1
            return
        }
        let root = PathKey.canonical(root)

        for child in children(of: root, report: &report) {
            if let size = try measure(
                child, parent: key, components: [root.lastPathComponent], restricted: restricted, seen: seen, &report)
            {
                let isDirectory = (try? child.resourceValues(forKeys: Self.keys))?.isDirectory ?? false
                report.items.append(StorageItem(url: child, size: size, isDirectory: isDirectory))
            }
        }
    }

    private func children(of directory: URL, report: inout ScanReport) -> [URL] {
        do {
            return try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(Self.keys))
        } catch {
            report.unreadableCount += 1
            return []
        }
    }

    /// `nil` : élément non mesuré (interdit, non téléchargé, lien symbolique, autre volume ou illisible).
    private func measure(
        _ url: URL, parent: PathKey, components: [String], restricted: [(key: PathKey, zone: Zone)],
        seen: SeenFiles, _ report: inout ScanReport
    ) throws -> Int64? {
        try Task.checkCancellation()

        // Les zones sont vérifiées avant toute lecture de l'élément, sans résoudre de lien.
        let components = components + [url.lastPathComponent]
        let key = parent.appending(url.lastPathComponent)
        let zones = restricted.filter { key.isInside($0.key) }.map(\.zone)
        if zones.contains(.excluded) {
            report.excludedCount += 1
            return nil
        }
        if zones.contains(.buildOnly) {
            report.buildOnlyCount += 1
            return nil
        }

        if isDataless(url) {
            report.cloudCount += 1
            return nil
        }

        guard let values = try? url.resourceValues(forKeys: Self.keys) else {
            report.unreadableCount += 1
            return nil
        }
        if values.isSymbolicLink == true || values.isVolume == true { return nil }

        if values.isDirectory == true {
            var total: Int64 = 0
            for child in children(of: url, report: &report) {
                total +=
                    try measure(child, parent: key, components: components, restricted: restricted, seen: seen, &report)
                    ?? 0
            }
            return total
        }
        // Un fichier à plusieurs liens durs n'occupe l'espace qu'une fois : la taille va au premier nom
        // rencontré (selon l'ordre de parcours, acceptable pour l'affichage), les autres valent 0.
        // Les clones APFS (espace partagé sans lien dur) ne sont pas détectés : taille surestimée.
        let size = seen.shouldCount(url) ? Int64(values.totalFileAllocatedSize ?? 0) : 0
        report.sizeByCategory[StorageCategory.of(components: components), default: 0] += size
        return size
    }
}
