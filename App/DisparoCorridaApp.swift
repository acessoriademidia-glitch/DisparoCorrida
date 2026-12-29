import SwiftUI

@main
struct DisparoCorridaApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .onAppear { model.start() }
                .onChange(of: phase) { _, now in model.scene(active: now == .active) }
        }
    }
}
