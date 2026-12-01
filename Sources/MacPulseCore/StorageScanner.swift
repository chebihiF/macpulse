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

    public init() {}

    public var totalSize: Int64 { sizeByCategory.values.reduce(0, +) }
}

public struct RootNotAllowed: Error, Equatable {}

/// Mesure l'espace occupé. Lecture des métadonnées uniquement : rien n'est ouvert, modifié ni supprimé.
public struct StorageScanner: Sendable {
    private let configuration: ZoneConfiguration

    public init(configuration: ZoneConfiguration) {
        self.configuration = configuration
    }

    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isVolumeKey, .totalFileAllocatedSizeKey,
    ]

    public func scanAll() throws -> ScanReport {
        var report = ScanReport()
        for root in configuration.scanRoots {
            try scan(root, into: &report)
        }
        report.items.sort { ($0.size, $1.name) > ($1.size, $0.name) }
        return report
    }

    private func scan(_ root: URL, into report: inout ScanReport) throws {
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
        let root = PathKey.canonical(root)

        for child in children(of: root, report: &report) {
            if let size = try measure(
                child, parent: key, components: [root.lastPathComponent], restricted: restricted, &report)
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

    /// `nil` : élément non mesuré (interdit, lien symbolique, autre volume ou illisible).
    private func measure(
        _ url: URL, parent: PathKey, components: [String], restricted: [(key: PathKey, zone: Zone)],
        _ report: inout ScanReport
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

        guard let values = try? url.resourceValues(forKeys: Self.keys) else {
            report.unreadableCount += 1
            return nil
        }
        if values.isSymbolicLink == true || values.isVolume == true { return nil }

        if values.isDirectory == true {
            var total: Int64 = 0
            for child in children(of: url, report: &report) {
                total +=
                    try measure(child, parent: key, components: components, restricted: restricted, &report) ?? 0
            }
            return total
        }
        let size = Int64(values.totalFileAllocatedSize ?? 0)
        report.sizeByCategory[StorageCategory.of(components: components), default: 0] += size
        return size
    }
}
