import SwiftUI
import SwiftData
import WLEDShared

struct SceneSummaryView: View {
    let title: String
    let description: String
    let presetId: Int
    let segmentEffects: [SegmentEffectAssignment]
    let effectNamesById: [Int: String]
    let segmentNamesById: [Int: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Divider()

            Text("Preset #\(presetId)")
                .font(.subheadline)

            if segmentEffects.isEmpty {
                Text("No per-segment overrides saved for this scene.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(segmentEffects) { assignment in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(segmentName(for: assignment.segmentId)): \(effectName(for: assignment.effectId))")
                            .font(.subheadline)
                        Text(effectOverview(for: assignment))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func effectName(for effectId: Int) -> String {
        effectNamesById[effectId] ?? "Effect \(effectId)"
    }

    private func segmentName(for segmentId: Int) -> String {
        segmentNamesById[segmentId] ?? "Segment \(segmentId)"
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
}

struct PresetDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query private var settingsList: [LLMSettings]

    let scene: Scene

    @State private var context: String = ""
    @State private var effectNamesById: [Int: String] = [:]
    @State private var segmentNamesById: [Int: String] = [:]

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
                        SceneSummaryView(
                            title: scene.title,
                            description: scene.layoutDescription ?? "",
                            presetId: scene.presetId ?? 0,
                            segmentEffects: scene.segmentEffects ?? [],
                            effectNamesById: effectNamesById,
                            segmentNamesById: segmentNamesById
                        )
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
            .task {
                await loadPreviewData()
            }
        }
    }

    private func loadPreviewData() async {
        guard let address = scene.sourceDeviceAddress?.trimmingCharacters(in: .whitespacesAndNewlines),
              !address.isEmpty,
              let client = try? WLEDClient(address: address) else { return }

        async let effectNamesTask = client.fetchEffectsList()
        async let presetsTask = client.fetchPresets(diagnostics: PresetFetchDiagnostics())

        do {
            let effectNames = try await effectNamesTask
            let presets = try await presetsTask

            var effectLookup: [Int: String] = [:]
            for (index, name) in effectNames.enumerated() {
                effectLookup[index] = name
            }

            var segmentLookup: [Int: String] = [:]
            if let presetId = scene.presetId,
               let segments = presets[presetId]?.state?.seg {
                for segment in segments {
                    segmentLookup[segment.id] = segment.n ?? "Segment \(segment.id)"
                }
            }

            effectNamesById = effectLookup
            segmentNamesById = segmentLookup
        } catch {
            // Silent fallback to ID-based labels.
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
