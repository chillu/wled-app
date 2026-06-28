import SwiftUI
import SwiftData
import WLEDShared

struct CreatePresetView: View {
    let topology: LEDTopology
    let client: WLEDClient
    @Binding var isPresented: Bool
    
    @Environment(\.modelContext) private var modelContext
    
    @Query private var settingsList: [LLMSettings]
    @Query private var appStates: [AppState]
    @Query private var scenes: [Scene]
    
    @State private var userPrompt: String = ""
    @State private var isGenerating: Bool = false
    @State private var statusMessage: String = ""
    @State private var showVoiceInput: Bool = false
    @State private var generatedResponse: LLMSceneResponse?
    @State private var showSettings: Bool = false
    @State private var effectNamesById: [Int: String] = [:]
    @State private var segmentNamesById: [Int: String] = [:]
    @State private var presetName: String?
    @State private var lastSystemPrompt: String = ""
    @State private var lastUserPrompt: String = ""
    
    private var settings: LLMSettings? { settingsList.first }
    private var deviceAddress: String { appStates.first?.wledDeviceAddress ?? "" }
    private var isPromptInspectorEnabled: Bool { settings?.debugPromptModeEnabled ?? false }
    private var presetDescriptionsBySlotId: [Int: String] {
        scenes.reduce(into: [Int: String]()) { result, scene in
            guard scene.kind == .devicePreset,
                  scene.sourceDeviceAddress == deviceAddress,
                  let presetId = scene.presetId,
                  let description = scene.layoutDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !description.isEmpty else { return }
            result[presetId] = description
        }
    }
    
    private func effectName(for effectId: Int) -> String {
        effectNamesById[effectId] ?? "Effect \(effectId)"
    }
    
    private func segmentName(for segmentId: Int) -> String {
        segmentNamesById[segmentId] ?? "Segment \(segmentId)"
    }
    
    // Suggested prompts
    private let suggestedPrompts = [
        "Elfgarden in the rain",
        "Starry night with twinkling stars",
        "Warm campfire glow",
        "Cyberpunk city neon",
        "Gentle ocean waves",
        "Thunderstorm with lightning",
        "Aurora borealis",
        "Halloween spooky eyes"
    ]
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Describe Your Mood") {
                    TextField("e.g., 'Elfgarden in the rain'", text: $userPrompt, axis: .vertical)
                        .lineLimit(3...6)
                    
                    HStack {
                        Button(action: { showVoiceInput = true }) {
                            Label("Dictate", systemImage: "mic")
                        }
                        
                        Spacer()
                        
                        if !userPrompt.isEmpty {
                            Button("Clear") {
                                userPrompt = ""
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                
                Section("Or Choose a Suggestion") {
                    FlowLayout(spacing: 8) {
                        ForEach(suggestedPrompts, id: \.self) { prompt in
                            Button(action: {
                                userPrompt = prompt
                            }) {
                                Text(prompt)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(userPrompt == prompt ? Color.accentColor : Color.secondary.opacity(0.2))
                                    )
                                    .foregroundStyle(userPrompt == prompt ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                
                if let response = generatedResponse {
                    Section("Generated Scene") {
                        SceneSummaryView(
                            title: response.title,
                            description: response.description,
                            presetId: response.presetId,
                            presetName: presetName,
                            segmentEffects: response.segmentEffects.map { effect in
                                SegmentEffectAssignment(
                                    segmentId: effect.segmentId,
                                    effectId: effect.effectId,
                                    color: effect.color,
                                    speed: effect.speed,
                                    intensity: effect.intensity,
                                    brightness: effect.brightness
                                )
                            },
                            effectNamesById: effectNamesById,
                            segmentNamesById: segmentNamesById
                        )
                    }
                    
                    Section {
                        Button("Save Scene") {
                            saveScene(response)
                        }
                        .disabled(userPrompt.isEmpty)
                    }
                }
                
                Section {
                    Button(action: generatePreset) {
                        HStack {
                            Text(generatedResponse == nil ? "Generate Preset" : "Regenerate")
                            Spacer()
                            if isGenerating {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(userPrompt.isEmpty || isGenerating)
                }
                
                if isPromptInspectorEnabled {
                    Section("Prompt Inspector") {
                        if lastSystemPrompt.isEmpty {
                            Text("Generate a scene to inspect the prompt.")
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("User Prompt")
                                    .font(.headline)
                                Text(lastUserPrompt)
                                    .font(.footnote)
                                    .textSelection(.enabled)
                                
                                Divider()
                                
                                Text("System Prompt")
                                    .font(.headline)
                                Text(lastSystemPrompt)
                                    .font(.footnote)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                
                if !statusMessage.isEmpty {
                    Section {
                        Text(statusMessage)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Section("Detected Setup") {
                    HStack {
                        Text("Topology")
                        Spacer()
                        Text(topology == .strip1D ? "1D LED Strip" : "2D LED Matrix")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("New Scene")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gear")
                    }
                }
            }
            .sheet(isPresented: $showVoiceInput) {
                VoiceInputView(text: $userPrompt, isPresented: $showVoiceInput)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
        .task {
            await loadEffectNames()
        }
    }
    
    private func loadEffectNames() async {
        do {
            let names = try await client.fetchEffectsList()
            var lookup: [Int: String] = [:]
            for (index, name) in names.enumerated() {
                lookup[index] = name
            }
            effectNamesById = lookup
        } catch {
            // Silent fallback — preview will show "Effect N" if lookup fails
        }
    }
    
    private func generatePreset() {
        guard let settings else {
            statusMessage = "LLM settings not configured. Open settings from the gear icon."
            return
        }
        
        guard (try? KeychainHelper.loadAPIKey()) != nil else {
            statusMessage = "API key not set. Open settings from the gear icon."
            return
        }
        
        isGenerating = true
        statusMessage = ""
        generatedResponse = nil
        presetName = nil
        segmentNamesById = [:]
        lastSystemPrompt = ""
        lastUserPrompt = ""
        
        let generator = LLMSceneGenerator(
            settings: settings,
            client: client,
            presetDescriptionsBySlotId: presetDescriptionsBySlotId
        )
        
        Task {
            await generator.generate(userPrompt: userPrompt)
            
            await MainActor.run {
                isGenerating = false
                lastSystemPrompt = generator.lastSystemPrompt ?? ""
                lastUserPrompt = generator.lastUserPrompt ?? userPrompt
                if let response = generator.generatedResponse {
                    generatedResponse = response
                    statusMessage = "Generated: \(response.title)"
                    Task {
                        await loadSegmentNames(for: response.presetId)
                    }
                } else if let error = generator.errorMessage {
                    statusMessage = error
                }
            }
        }
    }
    
    private func loadSegmentNames(for presetId: Int) async {
        do {
            let presets = try await client.fetchPresets(diagnostics: PresetFetchDiagnostics())
            guard let preset = presets[presetId] else { return }
            
            presetName = preset.name

            guard let segments = preset.state?.seg else { return }

            var lookup: [Int: String] = [:]
            for segment in segments {
                lookup[segment.id] = segment.n ?? "Segment \(segment.id)"
            }
            segmentNamesById = lookup
        } catch {
            // Silent fallback — preview will show "Segment N" if lookup fails
        }
    }
    
    private func saveScene(_ response: LLMSceneResponse) {
        let scene = LLMSceneGenerator.makeScene(
            from: response,
            userPrompt: userPrompt,
            systemPrompt: lastSystemPrompt.isEmpty ? nil : lastSystemPrompt,
            sourceAddress: deviceAddress
        )
        
        modelContext.insert(scene)
        try? modelContext.save()
        isPresented = false
    }
}

// MARK: - Voice Input Placeholder

struct VoiceInputView: View {
    @Binding var text: String
    @Binding var isPresented: Bool
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 64))
                                    .foregroundStyle(Color.accentColor)
                
                Text("Voice Dictation")
                    .font(.title2)
                
                Text("Tap the microphone and describe your mood...")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                
                Button("Use System Dictation") {
                    // In a real implementation, this would use SFSpeechRecognizer
                    // For now, just dismiss
                    isPresented = false
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("Voice Input")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
            }
        }
    }
}

// MARK: - Flow Layout Helper

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                       y: bounds.minY + result.positions[index].y), proposal: proposal)
        }
    }
    
    struct FlowResult {
        var size: CGSize = .zero
        var positions: [CGPoint] = []
        
        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var lineHeight: CGFloat = 0
            
            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)
                
                if x + size.width > maxWidth && x > 0 {
                    x = 0
                    y += lineHeight + spacing
                    lineHeight = 0
                }
                
                positions.append(CGPoint(x: x, y: y))
                lineHeight = max(lineHeight, size.height)
                x += size.width + spacing
                self.size.width = max(self.size.width, x)
            }
            
            self.size.height = y + lineHeight
        }
    }
}
