import MacPulseCore
import SwiftUI

extension CleanupRule {
    /// `brew cleanup` agit hors du dossier personnel : l'exécuteur le refuse toujours.
    var isDisabled: Bool { action == .command("brew-cleanup") }

    var backText: String {
        switch reversibility {
        case .trash: Texts.backTrash
        case .recreatable: Texts.backRecreated
        case .permanent: Texts.backPermanent
        }
    }

    var riskWord: String { risk == .green ? Texts.riskSafe : Texts.riskCheck }
    var riskSymbol: String { risk == .green ? "checkmark.circle" : "exclamationmark.triangle" }
    var riskColor: Color { risk == .green ? .green : .orange }
}

struct CleanupView: View {
    let cleanup: CleanupModel
    let openSettings: () -> Void

    var body: some View {
        if cleanup.configurationUnreadable {
            ContentUnavailableView(Texts.cleanupConfigUnreadable, systemImage: "exclamationmark.triangle")
        } else if cleanup.isCleaning {
            ProgressView(Texts.cleaning)
        } else if let results = cleanup.results {
            ResultView(results: results, names: names) { cleanup.dismissResults() }
        } else {
            switch cleanup.state {
            case .idle:
                idle
            case .failed:
                start(Texts.cleanupFailed, symbol: "exclamationmark.triangle")
            case .running:
                VStack(spacing: 12) {
                    ProgressView(Texts.cleanupRunning)
                    Button(Texts.cancel) { cleanup.cancel() }
                }
            case .done(let plan):
                if plan.candidates.isEmpty { empty } else { list(plan) }
            }
        }
    }

    private var names: [URL: String] {
        guard case .done(let plan) = cleanup.state else { return [:] }
        return Dictionary(plan.candidates.map { ($0.location, $0.rule.name) }, uniquingKeysWith: { first, _ in first })
    }

    @ViewBuilder
    private var idle: some View {
        if cleanup.hasNoAllowedFolder { emptyNoFolder } else { start(Texts.cleanupHelp, symbol: "eraser") }
    }

    private var emptyNoFolder: some View {
        ContentUnavailableView {
            Label(Texts.cleanupEmpty, systemImage: "folder.badge.plus")
        } description: {
            Text(Texts.cleanupEmptyHelp)
        } actions: {
            Button(Texts.goToSettings, action: openSettings)
            Button(Texts.cleanupSearch) { cleanup.start() }
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(Texts.cleanupEmpty, systemImage: "tray")
        } description: {
            Text(Texts.cleanupEmptyHelp)
        } actions: {
            Button(Texts.goToSettings, action: openSettings)
            Button(Texts.cleanupSearchAgain) { cleanup.start() }
        }
    }

    private func start(_ message: String, symbol: String) -> some View {
        ContentUnavailableView {
            Label(message, systemImage: symbol)
        } actions: {
            Button(Texts.cleanupSearch) { cleanup.start() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func list(_ plan: CleanupPlan) -> some View {
        let total = plan.candidates.reduce(Int64(0)) { $0 + $1.size }
        return List {
            Section {
                Text("\(Texts.cleanupFound) : \(ByteFormat.string(total))")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                Text("\(Texts.cleanupFoundIn). \(Texts.cleanupHelp)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(plan.candidates) { candidate in
                    CleanupRow(
                        candidate: candidate, isChosen: cleanup.isChosen(candidate),
                        toggle: { cleanup.toggle(candidate) })
                }
            }
            if plan.hasUnreadableContent {
                Text(Texts.cleanupAccessDenied).font(.caption).foregroundStyle(.secondary)
            }
            if !plan.skipped.isEmpty {
                Section(Texts.skippedTitle) {
                    Text(Texts.skippedHelp).font(.caption).foregroundStyle(.secondary)
                    ForEach(plan.skipped) { skip in
                        LabeledContent(skip.rule.name, value: skip.reason.rawValue)
                    }
                }
            }
        }
        .toolbar {
            Button(Texts.cleanupSearchAgain, systemImage: "arrow.clockwise") { cleanup.start() }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(
            isPresented: Binding(
                get: { cleanup.confirmation != nil }, set: { if !$0 { cleanup.cancelConfirmation() } })
        ) {
            if let summary = cleanup.confirmation {
                ConfirmationView(
                    summary: summary, cancel: { cleanup.cancelConfirmation() }, confirm: { cleanup.confirm() })
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            Text(cleanup.chosenCount == 0 ? Texts.nothingChosen : "\(cleanup.chosenCount) \(Texts.chosenCount)")
                .foregroundStyle(.secondary)
            Spacer()
            Button(Texts.cleanButton) { cleanup.requestConfirmation() }
                .buttonStyle(.borderedProminent)
                .disabled(!cleanup.canClean)
        }
        .padding()
        .background(.bar)
    }
}

private struct ConfirmationView: View {
    let summary: CleanupSummary
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Texts.cleanQuestion(count: summary.count, size: ByteFormat.string(summary.estimatedSize)))
                .font(.title3.weight(.semibold))
            if !summary.trashed.isEmpty {
                group(Texts.trashedHeading, note: Texts.emptyTrashNote, items: summary.trashed)
            }
            if !summary.permanent.isEmpty {
                group(Texts.permanentHeading, note: Texts.permanentNote, items: summary.permanent)
            }
            HStack {
                Spacer()
                Button(Texts.cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button(Texts.confirm, action: confirm)
            }
        }
        .padding(20)
        .frame(minWidth: 420)
    }

    private func group(_ title: String, note: String, items: [CleanupCandidate]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.medium)
            ForEach(items) { item in
                HStack {
                    Text(item.rule.name)
                    Spacer()
                    Text("≈ \(ByteFormat.string(item.size))").monospacedDigit()
                }
            }
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ResultView: View {
    let results: [CleanupResult]
    let names: [URL: String]
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Texts.resultTitle).font(.title3.weight(.semibold))
            List(results, id: \.location) { result in
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(result)).fontWeight(.medium)
                    Text(detail(result)).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(Texts.done, action: close).buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    private func name(_ result: CleanupResult) -> String {
        names[result.location] ?? result.location.lastPathComponent
    }

    private func detail(_ result: CleanupResult) -> String {
        switch result.outcome {
        case .done: result.permanent ? Texts.resultDonePermanent : Texts.resultDoneTrash
        case .skipped(let reason): Texts.resultSkipped + reason
        case .failed(let reason): Texts.resultFailed + reason
        }
    }
}

private struct CleanupRow: View {
    let candidate: CleanupCandidate
    let isChosen: Bool
    let toggle: () -> Void

    private var rule: CleanupRule { candidate.rule }
    private var blocked: String? {
        candidate.blockedReason.map { Texts.blockedPrefix + $0 }
            ?? (rule.isDisabled ? Texts.disabledPrefix + Texts.brewDisabledReason : nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle(rule.name, isOn: Binding(get: { isChosen }, set: { _ in toggle() }))
                .labelsHidden()
                .disabled(blocked != nil)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(rule.name).fontWeight(.medium)
                    Label(rule.riskWord, systemImage: rule.riskSymbol)
                        .font(.caption)
                        .foregroundStyle(rule.riskColor)
                }
                if let blocked {
                    Text(blocked).font(.caption).foregroundStyle(.red)
                }
                Text(rule.consequence).font(.caption).foregroundStyle(.secondary)
                Text(rule.backText).font(.caption).foregroundStyle(.secondary)
                Text(Texts.originLine).font(.caption).foregroundStyle(.secondary)
                Text(dates).font(.caption).foregroundStyle(.secondary)
                Text("\(Texts.locationLabel) : \(candidate.location.path(percentEncoded: false))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(ByteFormat.string(candidate.size)).monospacedDigit().fontWeight(.semibold)
            Button(Texts.showInFinder, systemImage: "magnifyingglass") {
                NSWorkspace.shared.activateFileViewerSelecting([candidate.location])
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
        .opacity(blocked == nil ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }

    private var dates: String {
        var parts: [String] = []
        if let date = candidate.modificationDate { parts.append("\(Texts.modifiedLabel) \(relative(date))") }
        if let date = candidate.creationDate { parts.append("\(Texts.createdLabel) \(relative(date))") }
        parts.append(Texts.lastUsedUnknown)
        return parts.joined(separator: " · ")
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: .now)
    }
}
