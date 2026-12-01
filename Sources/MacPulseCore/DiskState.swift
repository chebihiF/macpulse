/// État de la lecture du disque, tel que l'interface l'affiche.
public enum DiskState: Equatable, Sendable {
    case loading
    case loaded(DiskSpace)
    case failed

    public init(reading reader: any DiskSpaceReading) {
        do {
            self = .loaded(try reader.read())
        } catch {
            self = .failed
        }
    }
}
