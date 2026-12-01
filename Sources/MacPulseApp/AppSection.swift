enum AppSection: String, CaseIterable, Identifiable {
    case home, storage, cleanup, filing, backup, journal, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .home: Texts.home
        case .storage: Texts.storage
        case .cleanup: Texts.cleanup
        case .filing: Texts.filing
        case .backup: Texts.backup
        case .journal: Texts.journal
        case .settings: Texts.settings
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .storage: "chart.pie"
        case .cleanup: "eraser"
        case .filing: "folder"
        case .backup: "icloud"
        case .journal: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }

    var hint: String {
        switch self {
        case .home: ""
        case .storage: Texts.storageHint
        case .cleanup: Texts.cleanupHint
        case .filing: Texts.filingHint
        case .backup: Texts.backupHint
        case .journal: Texts.journalHint
        case .settings: Texts.settingsHint
        }
    }
}
