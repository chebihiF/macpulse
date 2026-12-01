import Foundation
import MacPulseCore

do {
    let space = try VolumeDiskSpaceReader().read()
    let status =
        switch DiskStatus(available: space.available) {
        case .healthy: "correct"
        case .warning: "à surveiller"
        case .critical: "presque plein"
        }
    print("Libre : \(ByteFormat.string(space.available)) sur \(ByteFormat.string(space.total)) (\(status))")
} catch {
    FileHandle.standardError.write(Data("Impossible de lire l'espace disque.\n".utf8))
    exit(1)
}
