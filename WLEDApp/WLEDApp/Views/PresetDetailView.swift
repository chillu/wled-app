import SwiftUI
import SwiftData
import WLEDShared

struct SceneSummaryView: View {
    let title: String
    let description: String
    let presetId: Int
    let presetName: String?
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

            Text(presetLabel)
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
                        ColorPreviewRow(colors: assignment.color)
                    }
                }
            }
        }
    }

    private func effectName(for effectId: Int) -> String {
        effectNamesById[effectId] ?? "Effect \(effectId)"
    }

    private var presetLabel: String {
        guard let presetName = presetName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !presetName.isEmpty else {
            return "Preset #\(presetId)"
        }

        return "\(presetName) (#\(presetId))"
    }

    private func segmentName(for segmentId: Int) -> String {
        segmentNamesById[segmentId] ?? "Segment \(segmentId)"
    }

    private func effectOverview(for assignment: SegmentEffectAssignment) -> String {
        let speed = assignment.speed ?? 128
        let intensity = assignment.intensity ?? 128
        let brightness = assignment.brightness ?? 255

        return "speed \(speed), intensity \(intensity), brightness \(brightness)"
    }
}

private struct ColorPreviewRow: View {
    let colors: [[Int]]?

    var body: some View {
        if let colorValues = colors, !colorValues.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Stored RGB colors")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(colorValues.enumerated()), id: \.offset) { index, rgb in
                        VStack(alignment: .center, spacing: 4) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(color(for: rgb))
                                .frame(width: 34, height: 22)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(.secondary.opacity(0.35), lineWidth: 1)
                                }
                                .accessibilityLabel("Color \(index + 1), \(rgbDescription(for: rgb))")
                            Text(rgbDescription(for: rgb))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }
            }
        } else {
            Text("Stored RGB colors: default")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func color(for rgb: [Int]) -> Color {
        let channels = normalizedChannels(for: rgb)
        return Color(
            red: Double(channels.red) / 255.0,
            green: Double(channels.green) / 255.0,
            blue: Double(channels.blue) / 255.0
        )
    }

    private func rgbDescription(for rgb: [Int]) -> String {
        let channels = normalizedChannels(for: rgb)
        return "\(channels.red),\(channels.green),\(channels.blue)"
    }

    private func normalizedChannels(for rgb: [Int]) -> (red: Int, green: Int, blue: Int) {
        let red = rgb.indices.contains(0) ? rgb[0] : 0
        let green = rgb.indices.contains(1) ? rgb[1] : 0
        let blue = rgb.indices.contains(2) ? rgb[2] : 0

        return (
            red: min(max(red, 0), 255),
            green: min(max(green, 0), 255),
            blue: min(max(blue, 0), 255)
        )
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
    @State private var presetName: String?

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
                        LabeledContent("Preset", value: presetLabel(for: presetId))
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
                            presetName: presetName,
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
            var fetchedPresetName: String?
            if let presetId = scene.presetId,
               let preset = presets[presetId] {
                fetchedPresetName = preset.name
                if let segments = preset.state?.seg {
                    for segment in segments {
                        segmentLookup[segment.id] = segment.n ?? "Segment \(segment.id)"
                    }
                }
            }

            effectNamesById = effectLookup
            segmentNamesById = segmentLookup
            presetName = fetchedPresetName
        } catch {
            // Silent fallback to ID-based labels.
        }
    }

    private func presetLabel(for presetId: Int) -> String {
        guard let presetName = presetName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !presetName.isEmpty else {
            return "#\(presetId)"
        }

        return "\(presetName) (#\(presetId))"
    }

    private func save() {
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        scene.layoutDescription = trimmed.isEmpty ? nil : trimmed
        scene.updatedAt = Date()
        try? modelContext.save()
        dismiss()
    }
}
