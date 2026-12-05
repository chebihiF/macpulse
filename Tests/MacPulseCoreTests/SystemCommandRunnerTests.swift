import Foundation
import Testing

@testable import MacPulseCore

/// Processus factices inoffensifs (`/bin/echo`, `/bin/sleep`, `/bin/sh`), délais de quelques centaines de ms.
private func runner(timeout: TimeInterval, grace: TimeInterval = 0.3) -> SystemCommandRunner {
    SystemCommandRunner(
        home: URL(filePath: NSTemporaryDirectory()), timeout: timeout, killGrace: grace, directories: ["/bin"])
}

private func command(_ tool: String, _ arguments: [String]) -> ToolCommand {
    ToolCommand(tool: tool, arguments: arguments, environment: [:])
}

@Test func uneCommandeRapideRendLeResultat() {
    let outcome = runner(timeout: 5).run(command("echo", ["bonjour"]))
    #expect(outcome == .finished(status: 0, output: "bonjour\n"))
}

@Test func uneCommandeTropLongueEstArretee() {
    let start = Date()
    let outcome = runner(timeout: 0.3).run(command("sleep", ["30"]))
    #expect(outcome == .timedOut)
    #expect(Date().timeIntervalSince(start) < 5)
}

@Test func unProcessusQuiIgnoreSigtermEstTue() {
    let start = Date()
    let outcome = runner(timeout: 0.3).run(command("sh", ["-c", "trap '' TERM; exec sleep 30"]))
    #expect(outcome == .timedOut)
    #expect(Date().timeIntervalSince(start) < 5)
}

@Test func uneSortieVolumineuseNeBloquePas() {
    // Plus que la capacité d'un tube (64 Ko) : sans lecture en parallèle, ce serait un interblocage.
    let outcome = runner(timeout: 10).run(
        command("sh", ["-c", "i=0; while [ $i -lt 30000 ]; do echo abcdefghi; i=$((i+1)); done"]))
    guard case .finished(let status, let output) = outcome else {
        Issue.record("attendu : fini")
        return
    }
    #expect(status == 0)
    #expect(output.utf8.count == 300_000)
}

@Test func unPetitFilsQuiGardeLeTubeNeBloquePas() {
    let start = Date()
    let outcome = runner(timeout: 10).run(command("sh", ["-c", "sleep 30 & echo x"]))
    #expect(outcome == .finished(status: 0, output: "x\n"))
    #expect(Date().timeIntervalSince(start) < 5)
}

@Test func auDelaiLesPetitsFilsSontTuesAvecLeProcessus() throws {
    let pidFile = NSTemporaryDirectory() + "macpulse-petit-fils-\(UUID().uuidString)"
    defer { try? FileManager.default.removeItem(atPath: pidFile) }
    let outcome = runner(timeout: 0.5).run(
        command("sh", ["-c", "trap '' TERM; sleep 30 & echo $! > '\(pidFile)'; wait"]))
    #expect(outcome == .timedOut)
    let text = try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let pid = try #require(pid_t(text))
    // Laisse au noyau le temps de récupérer le processus.
    var alive = true
    for _ in 0..<20 where alive {
        alive = kill(pid, 0) == 0
        if alive { Thread.sleep(forTimeInterval: 0.1) }
    }
    if alive { kill(pid, SIGKILL) }
    #expect(!alive)
}

@Test func unProgrammeAbsentResteIntrouvable() {
    #expect(runner(timeout: 1).run(command("inexistant-macpulse", [])) == .notFound)
}
