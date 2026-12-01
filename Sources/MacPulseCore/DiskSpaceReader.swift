import Foundation

public protocol DiskSpaceReading: Sendable {
    func read() throws -> DiskSpace
}

public struct DiskSpaceUnavailable: Error, Equatable {
    public init() {}
}

/// Lit la capacité du volume qui contient `url`. Aucun fichier n'est parcouru.
public struct VolumeDiskSpaceReader: DiskSpaceReading {
    private let url: URL

    public init(url: URL = URL.homeDirectory) {
        self.url = url
    }

    public func read() throws -> DiskSpace {
        // Copie de l'URL : les valeurs de ressources sont mises en cache par instance.
        let fresh = URL(filePath: url.path(percentEncoded: false))
        let values = try fresh.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ])
        guard let total = values.volumeTotalCapacity,
            let available = values.volumeAvailableCapacityForImportantUsage
        else {
            throw DiskSpaceUnavailable()
        }
        return DiskSpace(total: Int64(total), available: available)
    }
}
