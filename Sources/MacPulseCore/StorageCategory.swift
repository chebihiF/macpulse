public enum StorageCategory: String, Sendable, CaseIterable {
    case development
    case applications
    case documents
    case media
    case archives
    case other

    private static let developmentFolders: Set<String> = [
        "node_modules", "target", "build", "dist", ".build", ".next", ".gradle", ".m2", ".npm", ".venv", ".cache",
        "deriveddata", "__pycache__",
    ]
    private static let documentExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "md", "csv",
    ]
    private static let mediaExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "gif", "mp4", "mov", "mkv", "avi", "mp3", "m4a", "wav",
    ]
    private static let archiveExtensions: Set<String> = ["zip", "gz", "tgz", "rar", "7z", "dmg", "pkg", "iso", "xip"]

    /// `components` : noms des dossiers puis du fichier, à partir du dossier analysé inclus.
    static func of(components: [String]) -> StorageCategory {
        let folders = components.dropLast().map { $0.lowercased() }
        if folders.contains(where: developmentFolders.contains) { return .development }
        if folders.contains(where: { $0.hasSuffix(".app") }) { return .applications }

        let name = components.last?.lowercased() ?? ""
        let ext = name.split(separator: ".").dropFirst().last.map(String.init) ?? ""
        if documentExtensions.contains(ext) { return .documents }
        if mediaExtensions.contains(ext) { return .media }
        if archiveExtensions.contains(ext) { return .archives }
        return .other
    }
}
