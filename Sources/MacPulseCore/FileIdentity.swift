import Foundation

/// Identifiant d'un fichier sur disque (volume + inode) : deux liens durs ont le même.
struct FileIdentity: Hashable {
    let device: Int32
    let inode: UInt64
    /// Nombre total de noms du fichier sur le volume (y compris hors du dossier lu).
    let linkCount: Int

    /// `nil` si le fichier n'a qu'un nom (cas courant, rien à dédupliquer) ou n'est pas lisible.
    /// `lstat` ne lit que les métadonnées et ne suit aucun lien.
    static func ofHardLinked(_ url: URL) -> FileIdentity? {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in
            path.map { lstat($0, &info) } ?? -1
        }
        guard status == 0, info.st_nlink > 1 else { return nil }
        return FileIdentity(device: info.st_dev, inode: info.st_ino, linkCount: Int(info.st_nlink))
    }
}

/// Ne laisse compter qu'une fois chaque fichier à plusieurs liens durs (premier nom rencontré).
final class SeenFiles {
    private var seen = Set<FileIdentity>()

    /// Vrai si la taille du fichier doit être comptée (premier passage ou fichier à un seul nom).
    func shouldCount(_ url: URL) -> Bool {
        guard let identity = FileIdentity.ofHardLinked(url) else { return true }
        return seen.insert(identity).inserted
    }
}

/// Espace réellement libérable : un fichier à plusieurs noms ne libère rien tant qu'un de ses noms
/// reste hors de l'emplacement mesuré. Il compte donc une fois, seulement si tous ses noms y sont passés.
/// Les clones APFS (espace partagé sans lien dur) ne sont pas détectés : leur taille reste surestimée.
struct ReleasableSize {
    private var unlinked: Int64 = 0
    private var linked: [FileIdentity: (passes: Int, size: Int64)] = [:]

    mutating func add(_ url: URL, size: Int64) {
        guard let identity = FileIdentity.ofHardLinked(url) else {
            unlinked += size
            return
        }
        let entry = linked[identity] ?? (0, size)
        linked[identity] = (entry.passes + 1, entry.size)
    }

    var total: Int64 {
        unlinked + linked.reduce(0) { $0 + ($1.key.linkCount == $1.value.passes ? $1.value.size : 0) }
    }
}
