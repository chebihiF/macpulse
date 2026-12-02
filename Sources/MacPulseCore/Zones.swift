import Foundation

/// Ce que l'application a le droit de faire dans un dossier.
public enum Zone: String, Codable, Sendable, CaseIterable {
    case normal
    case buildOnly
    case excluded

    var strictness: Int {
        switch self {
        case .normal: 0
        case .buildOnly: 1
        case .excluded: 2
        }
    }
}

public struct ZoneFolder: Codable, Equatable, Sendable, Identifiable {
    public let path: String
    public var zone: Zone

    public var id: String { path }
}

/// Chemin comparable : liens résolus, casse et accents composés ignorés (APFS ne les distingue pas par défaut).
struct PathKey: Equatable {
    let components: [String]

    init(_ url: URL) {
        components = Self.normalized(Self.canonical(url).pathComponents)
    }

    private init(components: [String]) {
        self.components = components
    }

    /// Chemin tel qu'écrit, sans interroger le disque.
    static func literal(_ path: String) -> PathKey {
        PathKey(components: normalized(URL(filePath: path).pathComponents))
    }

    /// Ajoute un nom sans interroger le disque : un lien n'est donc pas résolu.
    func appending(_ name: String) -> PathKey {
        PathKey(components: components + Self.normalized([name]))
    }

    private static func normalized(_ names: [String]) -> [String] {
        names.filter { $0 != "/" }.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    }

    static func canonical(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    func isInside(_ other: PathKey) -> Bool {
        components.starts(with: other.components)
    }
}

public struct ZoneConfiguration: Codable, Equatable, Sendable {
    public private(set) var folders: [ZoneFolder]

    public init(folders: [ZoneFolder] = []) {
        self.folders = folders
    }

    public mutating func set(_ url: URL, zone: Zone) {
        let key = PathKey(url)
        folders.removeAll { PathKey(URL(filePath: $0.path)) == key }
        folders.append(ZoneFolder(path: PathKey.canonical(url).path(percentEncoded: false), zone: zone))
    }

    /// Ajoute le choix du sélecteur. `false` : rien d'ajouté (annulation, ou zone en cours d'ajout inconnue).
    @discardableResult
    public mutating func add(_ selection: Result<URL, any Error>, zone: Zone?) -> Bool {
        guard let zone, case .success(let url) = selection else { return false }
        set(url, zone: zone)
        return true
    }

    public mutating func remove(_ folder: ZoneFolder) {
        folders.removeAll { $0.path == folder.path }
    }

    /// La règle la plus stricte parmi les dossiers parents. `nil` : hors de tout dossier choisi, donc interdit.
    public func zone(for url: URL) -> Zone? {
        let key = PathKey(url)
        return
            folders
            .filter { key.isInside(PathKey(URL(filePath: $0.path))) }
            .map(\.zone)
            .max { $0.strictness < $1.strictness }
    }

    /// Règles de restriction (exclu, build seul) dont le dossier a disparu (renommé, déplacé, supprimé), n'est plus un dossier,
    /// ou est devenu un lien menant ailleurs : elles ne protègent plus ce qu'elles protégeaient.
    public var unresolvedRules: [ZoneFolder] {
        folders.filter { folder in
            // Un dossier autorisé introuvable ne protège rien et n'est pas lu : sans risque.
            guard folder.zone != .normal else { return false }
            let url = URL(filePath: folder.path)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue
            else { return true }
            return PathKey(url) != PathKey.literal(folder.path)
        }
    }

    /// Dossiers à analyser, sans ceux qu'une règle plus stricte couvre ni les doublons imbriqués.
    public var scanRoots: [URL] {
        let allowed =
            folders
            .map { URL(filePath: $0.path, directoryHint: .isDirectory) }
            .filter { zone(for: $0) == .normal }
            .sorted { PathKey($0).components.count < PathKey($1).components.count }
        return allowed.reduce(into: []) { roots, url in
            if !roots.contains(where: { PathKey(url).isInside(PathKey($0)) }) {
                roots.append(url)
            }
        }
    }
}
