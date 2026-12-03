import Foundation
import MacPulseCore
import Observation

/// Façade SwiftUI : la lecture et le tri vivent dans `JournalListController` (MacPulseCore, testé).
@MainActor
@Observable
final class JournalModel {
    private let controller = JournalListController()

    var state: JournalListController.State { controller.state }

    var skippedLines: Int { controller.skippedLines }

    func load() { controller.load() }
}
