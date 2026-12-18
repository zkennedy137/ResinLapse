import SwiftUI

@main
struct ResinLapseApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.server == nil {
            ConnectView()
        } else {
            MainView()
        }
    }
}
