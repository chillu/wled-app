import SwiftUI
import SwiftData
import WLEDShared

struct PresetDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query private var settingsList: [LLMSettings]

    let scene: Scene

    @State private var context: String = ""

    private var isPromptInspectorEnabled: Bool {
        settingsList.first?.debugPromptModeEnabled ?? false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Scene") {
                    LabeledContent("Title", value: scene.title)
                    LabeledContent("Type", value: scene.kind == .devicePreset ? "Device Preset" : "Composite Scene")
                    if let presetId = scene.presetId {
                        LabeledContent("Preset", value: "#\(presetId)")
                    }
                    if let sourceAddress = scene.sourceDeviceAddress, !sourceAddress.isEmpty {
                        LabeledContent("Device", value: sourceAddress)
                    }
                }

                Section("Original Description") {
                    Text(scene.userPrompt)
                        .textSelection(.enabled)
                }

                if scene.kind == .devicePreset {
                    Section {
                        TextField("Add a detailed description or notes...", text: $context, axis: .vertical)
                            .lineLimit(3...8)
                    } header: {
                        Text("Layout Context")
                    } footer: {
                        Text("This local description is used to guide the LLM toward the right preset layout.")
                            .font(.caption)
                    }
                } else {
                    Section("Generated Overview") {
                        if let summary = scene.layoutDescription, !summary.isEmpty {
                            Text(summary)
                                .foregroundStyle(.secondary)
                        }

                        if let segmentEffects = scene.segmentEffects, !segmentEffects.isEmpty {
                            ForEach(segmentEffects) { assignment in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Segment \(assignment.segmentId) -> Effect \(assignment.effectId)")
                                        .font(.subheadline)
                                    Text(effectOverview(for: assignment))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Text("No per-segment overrides saved for this scene.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if isPromptInspectorEnabled {
                    Section("Prompt Inspector") {
                        if let systemPrompt = scene.llmSystemPrompt, !systemPrompt.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("User Prompt")
                                    .font(.headline)
                                Text(scene.userPrompt)
                                    .font(.footnote)
                                    .textSelection(.enabled)

                                Divider()

                                Text("System Prompt")
                                    .font(.headline)
                                Text(systemPrompt)
                                    .font(.footnote)
                                    .textSelection(.enabled)
                            }
                        } else {
                            Text(scene.kind == .devicePreset ? "Imported device presets do not have a saved LLM prompt." : "No saved prompt for this scene. Regenerate and save it again to capture the exact prompt.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Scene Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
                if scene.kind == .devicePreset {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            save()
                        }
                    }
                }
            }
            .onAppear {
                context = scene.layoutDescription ?? ""
            }
        }
    }

    private func effectOverview(for assignment: SegmentEffectAssignment) -> String {
        let speed = assignment.speed ?? 128
        let intensity = assignment.intensity ?? 128
        let brightness = assignment.brightness ?? 255
        let colorDescription: String
        if let color = assignment.color, !color.isEmpty {
            colorDescription = color.map { rgb in
                "[\(rgb.map(String.init).joined(separator: ","))]"
            }.joined(separator: ", ")
        } else {
            colorDescription = "default"
        }

        return "speed \(speed), intensity \(intensity), brightness \(brightness), color \(colorDescription)"
    }

    private func save() {
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        scene.layoutDescription = trimmed.isEmpty ? nil : trimmed
        scene.updatedAt = Date()
        try? modelContext.save()
        dismiss()
    }
}
