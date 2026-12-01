/// Niveau d'alerte selon l'espace libre.
public enum DiskStatus: Equatable, Sendable {
    case healthy
    case warning
    case critical

    public struct Thresholds: Equatable, Sendable {
        public let warning: Int64
        public let critical: Int64

        public init(warning: Int64, critical: Int64) {
            self.warning = warning
            self.critical = critical
        }

        /// 30 Go et 15 Go, en unités décimales comme le Finder.
        public static let standard = Thresholds(warning: 30_000_000_000, critical: 15_000_000_000)
    }

    public init(available: Int64, thresholds: Thresholds = .standard) {
        if available < thresholds.critical {
            self = .critical
        } else if available < thresholds.warning {
            self = .warning
        } else {
            self = .healthy
        }
    }
}
