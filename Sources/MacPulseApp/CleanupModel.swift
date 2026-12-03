import Foundation
import MacPulseCore
import Observation

/// Façade SwiftUI : la logique d'état vit dans `CleanupListController` (MacPulseCore, testé).
@MainActor
@Observable
final class CleanupModel {
    typealias State = CleanupListController.State

    private let controller: CleanupListController

    init(store: ZoneStore = .standard) {
        controller = CleanupListController(store: store)
    }

    var state: State { controller.state }
    var configurationUnreadable: Bool { controller.configurationUnreadable }
    var hasNoAllowedFolder: Bool { controller.hasNoAllowedFolder }

    func start() { controller.start() }
    func cancel() { controller.cancel() }
}
