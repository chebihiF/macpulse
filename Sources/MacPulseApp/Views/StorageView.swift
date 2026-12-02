import MacPulseCore
import SwiftUI

extension StorageCategory {
    var label: String {
        switch self {
        case .development: Texts.development
        case .applications: Texts.applications
        case .documents: Texts.documents
        case .media: Texts.media
        case .archives: Texts.archives
        case .other: Texts.other
        }
    }
}

struct StorageView: View {
    let storage: StorageModel
    let openSettings: () -> Void

    var body: some View {
        if storage.configurationUnreadable {
            ContentUnavailableView(Texts.configUnreadable, systemImage: "exclamationmark.triangle")
        } else if storage.saveFailed {
            ContentUnavailableView {
                Label(Texts.scanBlocked, systemImage: "exclamationmark.triangle")
            } actions: {
                Button(Texts.goToSettings, action: openSettings)
            }
        } else if storage.configuration.scanRoots.isEmpty {
            ContentUnavailableView {
                Label(Texts.noFolder, systemImage: "folder.badge.plus")
            } description: {
                Text(Texts.noFolderHelp)
            } actions: {
                Button(Texts.goToSettings, action: openSettings)
            }
        } else if !storage.pendingUnresolved.isEmpty {
            let shown = storage.pendingUnresolved.map(\.path)
            ContentUnavailableView {
                Label(Texts.unresolvedTitle, systemImage: "exclamationmark.triangle")
            } description: {
                Text(Texts.unresolvedHelp + "\n" + shown.joined(separator: "\n"))
            } actions: {
                Button(Texts.goToSettings, action: openSettings)
                Button(Texts.unresolvedConfirm) { storage.confirmUnresolved(shown) }
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch storage.scan {
        case .idle:
            start(Texts.analyzeHelp, symbol: "chart.pie")
        case .failed:
            start(Texts.scanFailed, symbol: "exclamationmark.triangle")
        case .running:
            VStack(spacing: 12) {
                ProgressView(Texts.analyzing)
                Button(Texts.cancel) { storage.cancel() }
            }
        case .done(let report):
            results(report)
        }
    }

    private func start(_ message: String, symbol: String) -> some View {
        ContentUnavailableView {
            Label(message, systemImage: symbol)
        } actions: {
            Button(Texts.analyze) { storage.start() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func results(_ report: ScanReport) -> some View {
        let categories = report.sizeByCategory.sorted { $0.value > $1.value }
        return List {
            Section(Texts.analyzedTotal) {
                Text(ByteFormat.string(report.totalSize))
                    .font(.system(.title, design: .rounded, weight: .semibold))
                if report.unreadableCount + report.excludedCount + report.buildOnlyCount + report.cloudCount > 0 {
                    Text(notCounted(report))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section(Texts.byCategory) {
                ForEach(categories, id: \.key) { category, size in
                    ProgressView(value: Double(size), total: Double(max(report.totalSize, 1))) {
                        LabeledContent(category.label, value: ByteFormat.string(size))
                    }
                }
            }
            Section(Texts.biggest) {
                ForEach(report.items.prefix(30)) { item in
                    HStack {
                        Label(item.name, systemImage: item.isDirectory ? "folder" : "doc")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(ByteFormat.string(item.size)).monospacedDigit()
                        Button(Texts.showInFinder, systemImage: "magnifyingglass") {
                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .toolbar {
            Button(Texts.analyze, systemImage: "arrow.clockwise") { storage.start() }
        }
    }

    private func notCounted(_ report: ScanReport) -> String {
        let parts = [
            (report.unreadableCount, Texts.unreadable),
            (report.excludedCount, Texts.excluded),
            (report.buildOnlyCount, Texts.buildOnly),
            (report.cloudCount, Texts.cloud),
        ]
        .filter { $0.0 > 0 }
        .map { "\($0.0) \($0.1)" }
        return "\(Texts.notCounted) : \(parts.joined(separator: ", "))"
    }
}
