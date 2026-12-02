import Foundation
import MacPulseCore
import Observation

/// Façade SwiftUI : la logique d'état vit dans `ScanController` (MacPulseCore, testé).
@MainActor
@Observable
final class StorageModel {
    typealias Scan = ScanController.Scan

    private let controller: ScanController

    init(store: ZoneStore = .standard) {
        controller = ScanController(store: store)
    }

    var configuration: ZoneConfiguration { controller.configuration }
    var configurationUnreadable: Bool { controller.configurationUnreadable }
    var saveFailed: Bool { controller.saveFailed }
    var scan: Scan { controller.scan }
    var pendingUnresolved: [ZoneFolder] { controller.pendingUnresolved }

    func set(_ url: URL, zone: Zone) { controller.set(url, zone: zone) }
    func remove(_ folder: ZoneFolder) { controller.remove(folder) }
    func start() { controller.start() }
    func confirmUnresolved(_ paths: [String]) { controller.confirmUnresolved(paths) }
    func cancel() { controller.cancel() }
}
