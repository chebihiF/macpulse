import SwiftUI

@main
struct MacPulseApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window(Texts.appName, id: WindowID.main) {
            MainView(model: model)
                .frame(minWidth: 720, minHeight: 460)
        }

        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

enum WindowID {
    static let main = "main"
}
