import SwiftUI

struct MainView: View {
    let model: AppModel
    let storage: StorageModel
    @State private var cleanup = CleanupModel()
    @State private var journal = JournalModel()
    @State private var selection: AppSection? = .home

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            detail(selection ?? .home)
                .navigationTitle((selection ?? .home).title)
        }
    }

    @ViewBuilder
    private func detail(_ section: AppSection) -> some View {
        if section == .storage {
            StorageView(storage: storage) { selection = .settings }
        } else if section == .cleanup {
            CleanupView(cleanup: cleanup) { selection = .settings }
        } else if section == .journal {
            JournalView(journal: journal)
        } else if section == .settings {
            SettingsView(storage: storage)
        } else if section == .home {
            ScrollView {
                DiskSummaryView(model: model)
                    .frame(maxWidth: 520, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toolbar {
                Button(Texts.refresh, systemImage: "arrow.clockwise") { model.refresh() }
            }
        } else {
            ContentUnavailableView {
                Label(Texts.comingSoon, systemImage: section.symbol)
            } description: {
                Text(section.hint)
            }
        }
    }
}
