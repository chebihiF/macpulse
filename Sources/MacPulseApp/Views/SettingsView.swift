import MacPulseCore
import SwiftUI
import UniformTypeIdentifiers

extension Zone {
    var label: String {
        switch self {
        case .normal: Texts.zoneNormal
        case .buildOnly: Texts.zoneBuildOnly
        case .excluded: Texts.zoneExcluded
        }
    }
}

struct SettingsView: View {
    let storage: StorageModel
    @State private var adding: Zone?

    var body: some View {
        Form {
            Section {
                if storage.configurationUnreadable {
                    Label(Texts.configUnreadable, systemImage: "exclamationmark.triangle")
                } else if storage.configuration.folders.isEmpty {
                    Text(Texts.noFolder).foregroundStyle(.secondary)
                }
                ForEach(storage.configuration.folders) { folder in
                    row(folder)
                }
                if storage.saveFailed {
                    Label(Texts.configNotSaved, systemImage: "exclamationmark.triangle")
                }
            } header: {
                Text(Texts.foldersTitle)
            } footer: {
                Text(Texts.foldersHelp)
            }
            Menu(Texts.addFolder) {
                Button(Texts.addToAnalyze) { adding = .normal }
                Button(Texts.addBuildOnly) { adding = .buildOnly }
                Button(Texts.addExcluded) { adding = .excluded }
            }
            .disabled(storage.configurationUnreadable)
        }
        .formStyle(.grouped)
        .fileImporter(
            isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } }),
            allowedContentTypes: [.folder]
        ) { [zone = adding] result in
            if let zone, case .success(let url) = result {
                storage.set(url, zone: zone)
            }
        }
    }

    private func row(_ folder: ZoneFolder) -> some View {
        HStack {
            Text(folder.path)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Picker(
                Texts.zonePicker,
                selection: Binding(
                    get: { folder.zone },
                    set: { storage.set(URL(filePath: folder.path), zone: $0) })
            ) {
                ForEach(Zone.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Button(Texts.removeFolder, systemImage: "minus.circle") { storage.remove(folder) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }
}
