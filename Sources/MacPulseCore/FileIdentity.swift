import Foundation

/// Identifiant d'un fichier sur disque (volume + inode) : deux liens durs ont le même.
struct FileIdentity: Hashable {
    let device: Int32
    let inode: UInt64

    /// `nil` si le fichier n'a qu'un nom (cas courant, rien à dédupliquer) ou n'est pas lisible.
    /// `lstat` ne lit que les métadonnées et ne suit aucun lien.
    static func ofHardLinked(_ url: URL) -> FileIdentity? {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in
            path.map { lstat($0, &info) } ?? -1
        }
        guard status == 0, info.st_nlink > 1 else { return nil }
        return FileIdentity(device: info.st_dev, inode: info.st_ino)
    }
}

/// Ne laisse compter qu'une fois chaque fichier à plusieurs liens durs.
final class SeenFiles {
    private var seen = Set<FileIdentity>()

    /// Vrai si la taille du fichier doit être comptée (premier passage ou fichier à un seul nom).
    func shouldCount(_ url: URL) -> Bool {
        guard let identity = FileIdentity.ofHardLinked(url) else { return true }
        return seen.insert(identity).inserted
    }
}
