import MacPulseCore
import SwiftUI

struct JournalView: View {
    let journal: JournalModel

    var body: some View {
        Group {
            switch journal.state {
            case .idle, .loading:
                ProgressView(Texts.loading)
            case .failed:
                ContentUnavailableView(
                    Texts.journalUnreadable, systemImage: "exclamationmark.triangle",
                    description: Text(Texts.journalUnreadableHelp))
            case .loaded(let entries) where entries.isEmpty:
                ContentUnavailableView(
                    Texts.journalEmpty, systemImage: "clock.arrow.circlepath",
                    description: Text(Texts.journalEmptyHelp))
            case .loaded(let entries):
                VStack(spacing: 0) {
                    if journal.skippedLines > 0 {
                        Text(Texts.journalSkipped(journal.skippedLines))
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(8)
                    }
                    List(entries.indices, id: \.self) { index in
                        row(entries[index])
                    }
                }
            }
        }
        .toolbar {
            Button(Texts.refresh, systemImage: "arrow.clockwise") { journal.load() }
        }
        .task { journal.load() }
    }

    private func row(_ entry: JournalEntry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.journalAction(entry.action) + " : " + name(entry))
                Text(
                    entry.date.formatted(date: .abbreviated, time: .shortened) + " · "
                        + Texts.journalResult(entry.result)
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text(ByteFormat.string(entry.size)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ entry: JournalEntry) -> String {
        URL(fileURLWithPath: entry.path).lastPathComponent
    }
}
