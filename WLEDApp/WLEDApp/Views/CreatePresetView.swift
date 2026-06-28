import SwiftUI
import SwiftData
import WLEDShared

struct CreatePresetView: View {
    let topology: LEDTopology
    @Binding var isPresented: Bool
    
    @Environment(\.modelContext) private var modelContext
    
    @State private var userPrompt: String = ""
    @State private var isGenerating: Bool = false
    @State private var statusMessage: String = ""
    @State private var showVoiceInput: Bool = false
    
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
                
                Section {
                    Button(action: generatePreset) {
                        HStack {
                            Text("Generate Preset")
                            Spacer()
                            if isGenerating {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(userPrompt.isEmpty || isGenerating)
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
            }
            .sheet(isPresented: $showVoiceInput) {
                VoiceInputView(text: $userPrompt, isPresented: $showVoiceInput)
            }
        }
    }
    
    private func generatePreset() {
        isGenerating = true
        statusMessage = "This is a placeholder. LLM integration coming in next phase."
        
        // Placeholder: Create a simple scene for testing
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let scene = Scene(
                title: "Test: \(userPrompt)",
                userPrompt: userPrompt,
                kind: .composite,
                presetId: nil,
                segmentEffects: nil
            )
            modelContext.insert(scene)
            try? modelContext.save()
            
            isGenerating = false
            isPresented = false
        }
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
