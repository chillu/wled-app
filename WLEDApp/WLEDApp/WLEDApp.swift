import SwiftUI
import SwiftData

@main
struct WLEDApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [AppState.self, UserPreset.self])
    }
}
