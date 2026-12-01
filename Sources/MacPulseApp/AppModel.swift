import Foundation
import MacPulseCore
import Observation

@MainActor
@Observable
final class AppModel {
    enum State: Equatable {
        case loading
        case loaded(DiskSpace)
        case failed
    }

    private(set) var state: State = .loading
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
        do {
            state = .loaded(try reader.read())
        } catch {
            state = .failed
        }
    }
}
