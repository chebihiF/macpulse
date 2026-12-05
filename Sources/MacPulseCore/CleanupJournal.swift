import Foundation

/// Une ligne du journal : une action, ou l'intention de la faire.
public struct JournalEntry: Codable, Equatable, Sendable {
    public let date: Date
    public let ruleID: String
    public let path: String
    public let size: Int64
    public let action: String
    /// `intention` avant l'action, puis `done`, `skipped: motif` ou `failed: motif`.
    public let result: String
}

/// Journal local, une ligne JSON par entrée, en ajout seulement. L'emplacement est injecté
/// (il doit être hors du dépôt et hors des dossiers nettoyés).
public struct CleanupJournal: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Vérifie que le journal est inscriptible, sans y rien écrire. Lève sinon.
    /// Refuse aussi un journal situé dans l'un des emplacements donnés (il serait nettoyé avec eux).
    func prepare(refusingInside locations: [URL] = []) throws {
        let written = PathKey.literal(url.path(percentEncoded: false))
        // Fichier absent : on résout le plus proche ancêtre existant, puis on rajoute les noms restants.
        // Jamais de normalisation lexicale : « .. » après un lien mènerait ailleurs. Chemin refusé.
        guard !url.pathComponents.contains("..") else { throw CocoaError(.fileWriteNoPermission) }
        var ancestor = url
        var missing: [String] = []
        while !FileManager.default.fileExists(atPath: ancestor.path(percentEncoded: false)),
            ancestor.pathComponents.count > 1
        {
            missing.insert(ancestor.lastPathComponent, at: 0)
            ancestor = ancestor.deletingLastPathComponent()
        }
        let resolved = missing.reduce(PathKey(ancestor)) { $0.appending($1) }
        for location in locations {
            let place = PathKey.literal(location.path(percentEncoded: false))
            if written.isInside(place) || resolved.isInside(place) || resolved.isInside(PathKey(location)) {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: url.path(percentEncoded: false)) {
            guard manager.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        let handle = try FileHandle(forWritingTo: url)
        try handle.close()
    }

    func append(_ entry: JournalEntry) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var line = try encoder.encode(entry)
        line.append(0x0A)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        try handle.synchronize()
    }

    public func entries() throws -> [JournalEntry] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { try decoder.decode(JournalEntry.self, from: Data($0.utf8)) }
    }

    /// Lecture tolérante : une ligne illisible est ignorée et comptée, le fichier n'est pas modifié.
    public func lenientEntries() throws -> (entries: [JournalEntry], skipped: Int) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var skipped = 0
        let entries = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").compactMap {
            line -> JournalEntry? in
            if let entry = try? decoder.decode(JournalEntry.self, from: Data(line.utf8)) { return entry }
            skipped += 1
            return nil
        }
        return (entries, skipped)
    }
}
