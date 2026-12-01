import Foundation

/// Lit et écrit les zones dans un fichier local, hors du dépôt.
public struct ZoneStore: Sendable {
    public let file: URL

    public init(file: URL) {
        self.file = file
    }

    public static var standard: ZoneStore {
        if let override = ProcessInfo.processInfo.environment["MACPULSE_CONFIG"] {
            return ZoneStore(file: URL(filePath: override))
        }
        return ZoneStore(file: URL.applicationSupportDirectory.appending(path: "MacPulse/zones.local.json"))
    }

    /// Fichier absent : aucune zone. Fichier illisible ou invalide : erreur, pour ne jamais perdre une exclusion.
    public func load() throws -> ZoneConfiguration {
        do {
            let configuration = try JSONDecoder().decode(ZoneConfiguration.self, from: Data(contentsOf: file))
            // Un chemin vide ou relatif désignerait un dossier dépendant du contexte de lancement.
            guard configuration.folders.allSatisfy({ $0.path.hasPrefix("/") }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return configuration
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ZoneConfiguration()
        }
    }

    public func save(_ configuration: ZoneConfiguration) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(configuration).write(to: file, options: .atomic)
    }
}
