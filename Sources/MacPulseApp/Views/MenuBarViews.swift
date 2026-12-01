import MacPulseCore
import SwiftUI

struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        if case .loaded(let space) = model.state {
            let status = DiskStatus(available: space.available)
            Image(systemName: status == .healthy ? "internaldrive" : status.symbol)
            Text(ByteFormat.string(space.available))
        } else {
            Image(systemName: "internaldrive")
        }
    }
}

struct MenuBarView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DiskSummaryView(model: model)
            Divider()
            HStack {
                Button(Texts.open) {
                    openWindow(id: WindowID.main)
                    NSApplication.shared.activate()
                }
                Spacer()
                Button(Texts.quit) { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { model.refresh() }
    }
}
