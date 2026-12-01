import Foundation

/// Capacité d'un volume, en octets.
public struct DiskSpace: Equatable, Sendable {
    public let total: Int64
    public let available: Int64

    public init(total: Int64, available: Int64) {
        self.total = max(total, 0)
        self.available = min(max(available, 0), max(total, 0))
    }

    public var used: Int64 { total - available }

    /// Part utilisée, entre 0 et 1.
    public var usedFraction: Double {
        total == 0 ? 0 : Double(used) / Double(total)
    }
}
