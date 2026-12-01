import MacPulseCore
import SwiftUI

struct DiskSummaryView: View {
    let model: AppModel

    var body: some View {
        switch model.state {
        case .loading:
            ProgressView(Texts.loading)
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                Label(Texts.readFailed, systemImage: "questionmark.circle")
                Button(Texts.retry) { model.refresh() }
            }
        case .loaded(let space):
            summary(space)
        }
    }

    private func summary(_ space: DiskSpace) -> some View {
        let status = DiskStatus(available: space.available)
        return VStack(alignment: .leading, spacing: 10) {
            Text(Texts.freeSpace)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ByteFormat.string(space.available))
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                Text("\(Texts.outOf) \(ByteFormat.string(space.total))")
                    .foregroundStyle(.secondary)
            }
            Label(status.label, systemImage: status.symbol)
                .foregroundStyle(status.color)
            ProgressView(value: space.usedFraction) {
                Text("\(Texts.used) : \(ByteFormat.string(space.used))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .tint(status.color)
        }
        .accessibilityElement(children: .combine)
    }
}
