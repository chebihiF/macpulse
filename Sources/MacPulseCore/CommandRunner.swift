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
        var environment = ["PATH": directories.joined(separator: ":"), "HOME": home]
        environment.merge(command.environment) { _, fixed in fixed }
        let pipe = Pipe()
        guard let pid = Self.spawn(path: path, arguments: command.arguments, environment: environment, output: pipe)
        else { return .notFound }
        // Le côté écriture appartient à l'enfant seul : sinon la lecture ne verrait jamais la fin du tube.
        try? pipe.fileHandleForWriting.close()
        let exited = DispatchSemaphore(value: 0)
        let status = Collected()
        Thread.detachNewThread {
            var raw: Int32 = 0
            while waitpid(pid, &raw, 0) < 0 && errno == EINTR {}
            status.setStatus(raw)
            exited.signal()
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
            // Le processus est chef de son propre groupe : les signaux visent le groupe entier (petits-fils compris).
            kill(-pid, SIGTERM)
            if exited.wait(timeout: .now() + killGrace) == .timedOut {
                kill(-pid, SIGKILL)
                _ = exited.wait(timeout: .now() + killGrace)
            } else {
                // Le chef a fini, mais un petit-fils a pu ignorer SIGTERM : on achève le groupe.
                kill(-pid, SIGKILL)
            }
        }
        // Un petit-fils peut garder le tube ouvert : fin de lecture attendue brièvement, jamais indéfiniment.
        _ = readDone.wait(timeout: .now() + (timedOut ? 0.5 : 1))
        reader.readabilityHandler = nil
        try? reader.close()
        if timedOut { return .timedOut }
        return .finished(
            status: Self.exitStatus(status.getStatus()), output: String(decoding: collected.get(), as: UTF8.self))
    }
}

extension SystemCommandRunner {
    /// Lance le programme dans son propre groupe de processus (`POSIX_SPAWN_SETPGROUP`), sortie standard
    /// dans `output`, erreur et entrée vers `/dev/null`. `nil` si le lancement échoue.
    fileprivate static func spawn(
        path: String, arguments: [String], environment: [String: String], output: Pipe
    ) -> pid_t? {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attributes, 0)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        let argv = ([path] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            for pointer in argv + envp { free(pointer) }
        }
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &actions, &attributes, argv, envp) == 0 else { return nil }
        return pid
    }

    /// Code de sortie d'un statut `waitpid` (128 + signal si le processus a été tué).
    fileprivate static func exitStatus(_ raw: Int32) -> Int32 {
        let signal = raw & 0x7f
        return signal == 0 ? (raw >> 8) & 0xff : 128 + signal
    }
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var status: Int32 = 0
    func setStatus(_ value: Int32) {
        lock.lock()
        status = value
        lock.unlock()
    }
    func getStatus() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        return status
    }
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
