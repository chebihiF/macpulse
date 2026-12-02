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
    @State private var choosing = false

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
                Button(Texts.addToAnalyze) { choose(.normal) }
                Button(Texts.addBuildOnly) { choose(.buildOnly) }
                Button(Texts.addExcluded) { choose(.excluded) }
            }
            .disabled(storage.configurationUnreadable)
        }
        .formStyle(.grouped)
        .fileImporter(
            isPresented: $choosing,
            allowedContentTypes: [.folder, .package, .application]
        ) { result in
            // La zone reste mémorisée jusqu'au retour du sélecteur : on ne la perd jamais.
            if case .success(let url) = result, let zone = adding {
                storage.set(url, zone: zone)
            }
            adding = nil
        }
    }

    private func choose(_ zone: Zone) {
        adding = zone
        choosing = true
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
