import Foundation
import Testing

@testable import MacPulseCore

/// Scan factice : signale son départ, puis attend l'annulation (ou une libération) avant de rendre un rapport.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var started = 0
    private var released = false
    private var confirmedSeen: [Set<String>] = []

    var startedCount: Int { lock.withLock { started } }
    var confirmations: [Set<String>] { lock.withLock { confirmedSeen } }
    func release() { lock.withLock { released = true } }

    var runner: ScanController.Runner {
        { _, confirmed in
            self.lock.withLock {
                self.started += 1
                self.confirmedSeen.append(confirmed)
            }
            while !self.lock.withLock({ self.released }) {
                try Task.checkCancellation()
                Thread.sleep(forTimeInterval: 0.005)
            }
            var report = ScanReport()
            report.unreadableCount = 42
            return report
        }
    }

    func waitUntilStarted(_ count: Int = 1) async {
        for _ in 0..<1000 where startedCount < count { try? await Task.sleep(for: .milliseconds(5)) }
    }
}

@MainActor
@Suite struct ScanControllerTests {
    private func makeStore(_ fixture: Fixture) -> ZoneStore {
        ZoneStore(file: fixture.url("config/zones.json"))
    }

    @Test func scanCompletesAndReportsDone() async throws {
        let fixture = try Fixture()
        let gate = Gate()
        gate.release()
        let controller = ScanController(store: makeStore(fixture), runner: gate.runner)
        controller.start()
        #expect(controller.scan == .running)
        await controller.waitForScan()
        guard case .done(let report) = controller.scan else {
            Issue.record("pas terminé")
            return
        }
        #expect(report.unreadableCount == 42)
    }

    @Test func cancelAfterStartLeavesNoResult() async throws {
        let fixture = try Fixture()
        let gate = Gate()
        let controller = ScanController(store: makeStore(fixture), runner: gate.runner)
        controller.start()
        await gate.waitUntilStarted()
        controller.cancel()
        #expect(controller.scan == .idle)
        gate.release()
        try await Task.sleep(for: .milliseconds(100))
        #expect(controller.scan == .idle)
    }

    @Test func zoneChangeDuringScanDiscardsTheResult() async throws {
        let fixture = try Fixture()
        try fixture.file("a/x.txt")
        let gate = Gate()
        let controller = ScanController(store: makeStore(fixture), runner: gate.runner)
        controller.start()
        await gate.waitUntilStarted()
        controller.set(fixture.url("a"), zone: .excluded)
        #expect(controller.scan == .idle)
        #expect(controller.configuration.folders.count == 1)
        gate.release()
        try await Task.sleep(for: .milliseconds(100))
        #expect(controller.scan == .idle)
    }

    @Test func saveFailureBlocksTheScan() async throws {
        let fixture = try Fixture()
        try fixture.file("a/x.txt")
        // Dossier de configuration en lecture seule : la lecture réussit (fichier absent), l'écriture échoue.
        try FileManager.default.createDirectory(at: fixture.url("ro"), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: fixture.url("ro").path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.url("ro").path)
        }
        let store = ZoneStore(file: fixture.url("ro/zones.json"))
        let gate = Gate()
        gate.release()
        let controller = ScanController(store: store, runner: gate.runner)
        controller.set(fixture.url("a"), zone: .excluded)
        #expect(controller.saveFailed)
        #expect(controller.configuration.folders.isEmpty)
        controller.start()
        #expect(controller.scan == .idle)
        #expect(gate.startedCount == 0)
    }

    @Test func saveSuccessClearsEarlierFailure() async throws {
        let fixture = try Fixture()
        try fixture.file("a/x.txt")
        let controller = ScanController(store: makeStore(fixture), runner: Gate().runner)
        controller.set(fixture.url("a"), zone: .excluded)
        #expect(!controller.saveFailed)
        #expect(controller.configuration.folders.count == 1)
    }

    @Test func unreadableConfigurationIsNeverOverwritten() async throws {
        let fixture = try Fixture()
        try fixture.file("a/x.txt")
        try fixture.file("config/zones.json")
        let store = makeStore(fixture)
        let before = try Data(contentsOf: store.file)
        let gate = Gate()
        gate.release()
        let controller = ScanController(store: store, runner: gate.runner)
        #expect(controller.configurationUnreadable)
        controller.set(fixture.url("a"), zone: .excluded)
        controller.start()
        #expect(controller.scan == .idle)
        #expect(gate.startedCount == 0)
        #expect(try Data(contentsOf: store.file) == before)
    }

    @Test func unresolvedRuleBlocksUntilConfirmedThenIsForgotten() async throws {
        let fixture = try Fixture()
        try fixture.file("secret/b.txt")
        let store = makeStore(fixture)
        var zones = ZoneConfiguration()
        zones.set(fixture.url("secret"), zone: .excluded)
        try store.save(zones)
        try FileManager.default.moveItem(at: fixture.url("secret"), to: fixture.url("elsewhere"))

        let gate = Gate()
        gate.release()
        let controller = ScanController(store: store, runner: gate.runner)
        #expect(controller.pendingUnresolved.count == 1)
        controller.start()
        #expect(controller.scan == .idle)
        #expect(gate.startedCount == 0)

        let paths = controller.pendingUnresolved.map(\.path)
        controller.confirmUnresolved(paths)
        await controller.waitForScan()
        #expect(gate.startedCount == 1)
        #expect(gate.confirmations == [Set(paths)])

        // La confirmation ne vaut que pour une analyse.
        controller.start()
        #expect(controller.scan == .idle)
        #expect(gate.startedCount == 1)
    }

    @Test func confirmingOtherPathsDoesNotUnblock() async throws {
        let fixture = try Fixture()
        try fixture.file("secret/b.txt")
        let store = makeStore(fixture)
        var zones = ZoneConfiguration()
        zones.set(fixture.url("secret"), zone: .excluded)
        try store.save(zones)
        try FileManager.default.moveItem(at: fixture.url("secret"), to: fixture.url("elsewhere"))
        let gate = Gate()
        let controller = ScanController(store: store, runner: gate.runner)
        controller.confirmUnresolved(["/inconnu"])
        #expect(controller.scan == .idle)
        #expect(gate.startedCount == 0)
    }

    @Test func restartCancelsThePreviousScan() async throws {
        let fixture = try Fixture()
        let gate = Gate()
        let controller = ScanController(store: makeStore(fixture), runner: gate.runner)
        controller.start()
        await gate.waitUntilStarted()
        controller.start()
        await gate.waitUntilStarted(2)
        gate.release()
        await controller.waitForScan()
        guard case .done = controller.scan else {
            Issue.record("pas terminé")
            return
        }
        #expect(gate.startedCount == 2)
    }

    @Test func failingScanReportsFailed() async throws {
        let fixture = try Fixture()
        let controller = ScanController(store: makeStore(fixture)) { _, _ in throw CloudPolicyUnavailable() }
        controller.start()
        await controller.waitForScan()
        #expect(controller.scan == .failed)
    }
}
