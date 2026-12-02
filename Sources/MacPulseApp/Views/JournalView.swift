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
                List(Array(entries.enumerated()), id: \.offset) { _, entry in
                    row(entry)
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
