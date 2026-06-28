import SwiftUI
import SwiftData

/// Detail/editor for a WLED device preset imported as a `Scene`.
///
/// Lets the user add free-form plaintext context that is stored in the app's
/// SwiftData database, working around WLED's limited preset label (`n`).
struct PresetDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let scene: Scene

    @State private var context: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Preset") {
                    Text(scene.title)
                        .font(.headline)
                    Text("Preset #\(scene.presetId ?? 0)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    TextField("Add a detailed description or notes...", text: $context, axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("Context")
                } footer: {
                    Text("This context is saved locally in the app and can help you remember what the preset is for.")
                        .font(.caption)
                }
            }
            .navigationTitle("Preset Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                }
            }
            .onAppear {
                context = scene.layoutDescription ?? ""
            }
        }
    }

    private func save() {
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        scene.layoutDescription = trimmed.isEmpty ? nil : trimmed
        scene.updatedAt = Date()
        try? modelContext.save()
        dismiss()
    }
}
