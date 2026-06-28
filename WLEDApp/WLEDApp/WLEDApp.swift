import SwiftUI
import SwiftData

@main
struct WLEDApp: App {
    init() {
        WatchSessionManager.shared.activate()
    }

    var body: some SwiftUI.Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(createModelContainer())
    }

    /// Creates the SwiftData model container. If the existing store schema is
    /// incompatible with the current models (e.g. after a model rename/field change),
    /// deletes the store so the app gets a fresh start.
    private func createModelContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: AppState.self, Scene.self, LLMSettings.self)
        } catch {
            // Schema mismatch — find and delete the incompatible store files
            deleteStoreFiles()
            do {
                return try ModelContainer(for: AppState.self, Scene.self, LLMSettings.self)
            } catch {
                fatalError("Could not create ModelContainer even after resetting store: \(error)")
            }
        }
    }

    /// Removes the default SwiftData store files from the app's application support directory.
    private func deleteStoreFiles() {
        let urls = [
            "default.store",
            "default.store-wal",
            "default.store-shm"
        ]
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let dir = directory else { return }
        for filename in urls {
            let fileURL = dir.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
    }
}
