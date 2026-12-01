import Foundation

/// Une commande officielle d'un outil : programme et arguments fixes, jamais passés à un shell.
public struct ToolCommand: Equatable, Sendable {
    public let tool: String
    public let arguments: [String]
    /// Variables ajoutées pour que l'outil ne cherche ni mise à jour ni connexion.
    public let environment: [String: String]

    /// Texte lisible pour le journal.
    var display: String { ([tool] + arguments).joined(separator: " ") }
}

public enum CommandOutcome: Equatable, Sendable {
    case finished(status: Int32, output: String)
    /// Programme introuvable ou impossible à lancer.
    case notFound
    /// Délai maximal dépassé : la commande a été arrêtée.
    case timedOut
}

/// Lance une commande. Injectable : les tests n'en lancent jamais de vraie.
public protocol CommandRunner: Sendable {
    func run(_ command: ToolCommand) -> CommandOutcome
}

/// Liste fermée des nettoyages par commande (ADR-001). Une règle du catalogue y renvoie par
/// son identifiant d'action ; tout autre identifiant est ignoré.
struct OfficialCleanup: Sendable {
    /// Interroge l'outil sur l'emplacement réel de son cache.
    let query: ToolCommand
    /// Le cache déclaré doit être l'emplacement simulé, ou (pnpm, dossier de version) un de ses sous-dossiers.
    let allowsSubfolder: Bool
    /// Suffixe ajouté à la réponse de l'outil (npm déclare `~/.npm`, le cache est dans `_cacache`).
    let suffix: String?
    let clean: ToolCommand

    static func forAction(_ id: String) -> OfficialCleanup? {
        switch id {
        case "uv-cache-prune":
            return OfficialCleanup(
                query: ToolCommand(tool: "uv", arguments: ["cache", "dir"], environment: ["UV_OFFLINE": "1"]),
                allowsSubfolder: false, suffix: nil,
                clean: ToolCommand(tool: "uv", arguments: ["cache", "prune"], environment: ["UV_OFFLINE": "1"]))
        case "pip-cache-purge":
            let env = ["PIP_NO_INPUT": "1", "PIP_DISABLE_PIP_VERSION_CHECK": "1"]
            return OfficialCleanup(
                query: ToolCommand(tool: "pip", arguments: ["cache", "dir"], environment: env),
                allowsSubfolder: false, suffix: nil,
                clean: ToolCommand(tool: "pip", arguments: ["cache", "purge"], environment: env))
        case "npm-cache-clean":
            let env = ["NPM_CONFIG_UPDATE_NOTIFIER": "false", "NPM_CONFIG_OFFLINE": "true"]
            return OfficialCleanup(
                query: ToolCommand(tool: "npm", arguments: ["config", "get", "cache"], environment: env),
                allowsSubfolder: false, suffix: "_cacache",
                clean: ToolCommand(tool: "npm", arguments: ["cache", "clean", "--force"], environment: env))
        case "pnpm-store-prune":
            let env = ["NPM_CONFIG_UPDATE_NOTIFIER": "false"]
            return OfficialCleanup(
                query: ToolCommand(tool: "pnpm", arguments: ["store", "path"], environment: env),
                allowsSubfolder: true, suffix: nil,
                clean: ToolCommand(tool: "pnpm", arguments: ["store", "prune"], environment: env))
        case "brew-cleanup":
            // Désactivé : `brew cleanup` supprime des versions du Cellar hors du dossier personnel et peut
            // désinstaller des dépendances, sans simulation ni choix. Réactivation future seulement avec une
            // liste préalable de ce qui sera retiré (`brew cleanup --dry-run`) et `HOMEBREW_NO_AUTOREMOVE=1`.
            return nil
        default:
            return nil
        }
    }

    /// Chemin déclaré par l'outil sous deux formes (tel qu'écrit, et canonique avec liens résolus), ou `nil`
    /// si la sortie est illisible : plusieurs lignes, chemin relatif, composant `.` ou `..`.
    func declaredCache(from output: String) -> [PathKey]? {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count == 1, let line = lines.first, line.hasPrefix("/"), !line.contains("\0") else { return nil }
        guard !line.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        let keys = [PathKey.literal(line), PathKey(URL(filePath: line))]
        return keys.map { key in suffix.map { key.appending($0) } ?? key }
    }

    /// Les deux formes du chemin déclaré doivent être l'emplacement simulé (ou dessous, pour pnpm).
    func matches(_ declared: [PathKey], simulated: URL) -> Bool {
        let expected = PathKey(simulated)
        return declared.allSatisfy { allowsSubfolder ? $0.isInside(expected) : $0 == expected }
    }
}

/// Lance de vrais programmes. Seul endroit de l'application où un `Process` est créé ; non testé
/// automatiquement (aucune vraie commande n'est lancée par les tests).
///
/// Le programme est cherché dans des dossiers fixes, jamais via un shell ni le `PATH` de l'appelant.
public struct SystemCommandRunner: CommandRunner {
    /// Délai par défaut d'une commande (un nettoyage d'outil dépasse rarement quelques minutes).
    public static let defaultTimeout: TimeInterval = 300

    private let directories: [String]
    private let home: String
    private let timeout: TimeInterval
    /// Attente après `terminate` avant d'envoyer SIGKILL.
    private let killGrace: TimeInterval

    public init(home: URL, timeout: TimeInterval = SystemCommandRunner.defaultTimeout) {
        self.init(
            home: home, timeout: timeout, killGrace: 2,
            directories: [
                "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
                home.appending(path: ".local/bin").path(percentEncoded: false),
            ])
    }

    /// Dossiers de recherche et temps de grâce réglables : sert aux tests, avec de faux processus inoffensifs.
    init(home: URL, timeout: TimeInterval, killGrace: TimeInterval, directories: [String]) {
        self.home = home.path(percentEncoded: false)
        self.timeout = timeout
        self.killGrace = killGrace
        self.directories = directories
    }

    public func run(_ command: ToolCommand) -> CommandOutcome {
        guard
            let path = directories.map({ "\($0)/\(command.tool)" })
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { return .notFound }
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = command.arguments
        var environment = ["PATH": directories.joined(separator: ":"), "HOME": home]
        environment.merge(command.environment) { _, fixed in fixed }
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return .notFound
        }
        // Lecture en parallèle : un outil bavard ne se bloque pas sur un tube plein, et le délai court
        // même si la lecture ne se termine pas.
        let reader = pipe.fileHandleForReading
        let collected = Collected()
        let readDone = DispatchSemaphore(value: 0)
        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                readDone.signal()
            } else {
                collected.append(chunk)
            }
        }
        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + killGrace) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + killGrace)
            }
        }
        // Un petit-fils peut garder le tube ouvert : fin de lecture attendue brièvement, jamais indéfiniment.
        // Limite connue : `Process` ne crée pas de groupe de processus ; seuls le process direct (SIGTERM puis
        // SIGKILL) est arrêté, pas ses éventuels petits-fils.
        _ = readDone.wait(timeout: .now() + (timedOut ? 0.5 : 1))
        reader.readabilityHandler = nil
        try? reader.close()
        if timedOut { return .timedOut }
        return .finished(
            status: process.terminationStatus, output: String(decoding: collected.get(), as: UTF8.self))
    }
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ new: Data) {
        lock.lock()
        data.append(new)
        lock.unlock()
    }
    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
