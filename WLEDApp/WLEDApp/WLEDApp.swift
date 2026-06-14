import SwiftUI
import SwiftData

@main
struct WLEDApp: App {
    init() {
        WatchSessionManager.shared.activate()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [AppState.self, UserPreset.self])
    }
}
