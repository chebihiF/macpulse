import Foundation
import MacPulseCore
import Observation

/// Façade SwiftUI : la logique d'état et de sélection vit dans `CleanupListController` (MacPulseCore, testé).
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
    var canClean: Bool { controller.canClean }
    var confirmation: CleanupSummary? { controller.confirmation }
    var isCleaning: Bool { controller.isCleaning }
    var results: [CleanupResult]? { controller.results }
    var chosenCount: Int { controller.selection.chosen.count }

    func isChosen(_ candidate: CleanupCandidate) -> Bool { controller.selection.contains(candidate) }
    func toggle(_ candidate: CleanupCandidate) { controller.toggle(candidate) }
    func requestConfirmation() { controller.requestConfirmation() }
    func cancelConfirmation() { controller.cancelConfirmation() }
    func confirm() { controller.confirm() }
    func dismissResults() { controller.dismissResults() }
    func start() { controller.start() }
    func cancel() { controller.cancel() }
}
