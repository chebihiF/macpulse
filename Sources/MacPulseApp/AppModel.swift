import Foundation
import MacPulseCore
import Observation

@MainActor
@Observable
final class AppModel {
    private(set) var state: DiskState = .loading
    private let reader: any DiskSpaceReading
    private var refreshTask: Task<Void, Never>?

    init(reader: any DiskSpaceReading = VolumeDiskSpaceReader()) {
        self.reader = reader
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func refresh() {
        state = DiskState(reading: reader)
    }
}
