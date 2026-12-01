import Foundation
import Testing

@testable import MacPulseCore

@Suite struct CleanupCatalogTests {
    private let home = URL(filePath: "/Users/factice", directoryHint: .isDirectory)

    private func rule(_ id: String) throws -> CleanupRule {
        try #require(CleanupCatalog.rules.first { $0.id == id })
    }

    @Test func listsExactlyTheCachesInScope() {
        #expect(
            CleanupCatalog.rules.map(\.id) == [
                "uv", "pip", "npm", "pnpm", "homebrew", "xcode-derived-data", "gradle", "maven",
            ])
    }

    @Test func keepsEveryLocationStrictlyInsideTheHomeFolder() {
        let root = home.pathComponents
        for rule in CleanupCatalog.rules {
            let locations = rule.locations(home: home)
            #expect(!locations.isEmpty, "\(rule.id)")
            for location in locations {
                let components = location.pathComponents
                #expect(components.count > root.count, "\(rule.id)")
                #expect(components.starts(with: root), "\(rule.id)")
                #expect(!components.contains(".."), "\(rule.id)")
            }
        }
    }

    @Test(arguments: [
        ("uv", ".cache/uv"),
        ("pip", "Library/Caches/pip"),
        ("npm", ".npm/_cacache"),
        ("pnpm", "Library/pnpm/store"),
        ("homebrew", "Library/Caches/Homebrew"),
        ("xcode-derived-data", "Library/Developer/Xcode/DerivedData"),
        ("gradle", ".gradle/caches"),
        ("maven", ".m2/repository"),
    ])
    func usesTheDefaultLocationOfEachTool(id: String, path: String) throws {
        let expected = home.pathComponents + path.split(separator: "/").map(String.init)
        let locations = try rule(id).locations(home: home)
        #expect(locations.map(\.pathComponents) == [expected])
    }

    @Test func describesEveryRuleCompletely() {
        for rule in CleanupCatalog.rules {
            #expect(!rule.name.isEmpty, "\(rule.id)")
            #expect(!rule.consequence.isEmpty, "\(rule.id)")
            #expect(!rule.blockingProcesses.isEmpty, "\(rule.id)")
        }
    }

    @Test(arguments: ["uv", "pip", "npm", "pnpm", "homebrew"])
    func usesTheOfficialCommandAndAnnouncesAPermanentResult(id: String) throws {
        let rule = try rule(id)
        guard case .command(let command) = rule.action else {
            Issue.record("\(id) doit passer par la commande officielle")
            return
        }
        #expect(!command.isEmpty)
        #expect(rule.reversibility == .permanent)
    }

    @Test(arguments: ["xcode-derived-data", "gradle", "maven"])
    func movesTheOtherCachesToTheTrash(id: String) throws {
        let rule = try rule(id)
        #expect(rule.action == .trash)
        #expect(rule.reversibility == .trash)
        #expect(rule.consequence.contains("corbeille"))
    }

    @Test func marksOnlyGradleAndMavenAsOrange() {
        let orange = CleanupCatalog.rules.filter { $0.risk == .orange }.map(\.id)
        #expect(orange == ["gradle", "maven"])
        #expect(CleanupCatalog.rules.filter { $0.risk == .green }.count == 6)
    }

    @Test func warnsThatMavenArtifactsMayBeLost() throws {
        let maven = try rule("maven")
        #expect(maven.risk == .orange)
        #expect(maven.consequence.contains("locaux ou privés"))
        #expect(maven.consequence.contains("ne pas être retéléchargeables"))
    }
}
