import Foundation

/// Dit quels programmes tournent. Injectable pour les tests.
public protocol ProcessProbe: Sendable {
    /// Noms des programmes en cours ; `nil` s'il est impossible de le savoir.
    func runningProcesses() -> Set<String>?
}

/// Lit la table des processus du système. Aucun programme n'est lancé ni interrompu.
public struct SystemProcessProbe: ProcessProbe {
    public init() {}

    public func runningProcesses() -> Set<String>? {
        guard let processes = Self.processTable() else { return nil }
        var names: Set<String> = []
        for var process in processes {
            let name = withUnsafeBytes(of: &process.kp_proc.p_comm) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
            names.insert(name)
            // Un script (npm, pip…) porte le nom de son interpréteur : ses arguments le révèlent.
            if let arguments = Self.arguments(of: process.kp_proc.p_pid) {
                names.formUnion(Self.names(inArguments: arguments))
            }
        }
        return names
    }

    private static func processTable() -> [kinfo_proc]? {
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&query, u_int(query.count), nil, &size, nil, 0) == 0 else { return nil }
        // Marge pour les processus apparus entre les deux appels.
        let capacity = size / MemoryLayout<kinfo_proc>.stride + 64
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
        size = capacity * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, u_int(query.count), &processes, &size, nil, 0) == 0, size > 0 else { return nil }
        return Array(processes.prefix(size / MemoryLayout<kinfo_proc>.stride))
    }

    /// `nil` pour les processus d'un autre utilisateur ou déjà terminés.
    private static func arguments(of pid: pid_t) -> [UInt8]? {
        var query: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, u_int(query.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, u_int(query.count), &buffer, &size, nil, 0) == 0 else { return nil }
        return Array(buffer.prefix(size))
    }

    /// Noms tirés d'un bloc `KERN_PROCARGS2` : nombre d'arguments, chemin du programme, puis arguments.
    static func names(inArguments buffer: [UInt8]) -> Set<String> {
        let header = MemoryLayout<Int32>.size
        guard buffer.count > header else { return [] }
        let count = buffer.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let fields = buffer.dropFirst(header)
            .split(separator: 0)
            .map { String(decoding: $0, as: UTF8.self) }
        guard let program = fields.first else { return [] }
        let arguments = Array(fields.dropFirst().prefix(max(0, min(count, 3))))

        var candidates = [program]
        if let first = arguments.first {
            // npm remplace son premier argument par un titre tel que « npm install ».
            candidates += [first, String(first.prefix { $0 != " " })]
        }
        if arguments.count > 1 {
            candidates.append(arguments[1] == "-m" && arguments.count > 2 ? arguments[2] : arguments[1])
        }
        return Set(candidates.map { URL(filePath: $0).lastPathComponent })
    }
}
