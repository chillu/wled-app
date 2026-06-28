import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @Query private var settingsList: [LLMSettings]
    
    @State private var baseURL: String = ""
    @State private var modelName: String = ""
    @State private var reasoningEffort: String = "low"
    @State private var selectedExcludedTags: Set<String> = []
    @State private var availableTags: [String] = []
    @State private var apiKey: String = ""
    @State private var statusMessage: String = ""
    
    private var settings: LLMSettings {
        settingsList.first ?? {
            let new = LLMSettings()
            modelContext.insert(new)
            return new
        }()
    }
    
    private let reasoningOptions = ["low", "medium", "high"]
    
    var body: some View {
        NavigationStack {
            Form {
                Section("LLM Provider") {
                    TextField("Base URL", text: $baseURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    
                    TextField("Model", text: $modelName)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    
                    Picker("Reasoning Effort", selection: $reasoningEffort) {
                        ForEach(reasoningOptions, id: \.self) { option in
                            Text(option.capitalized).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    Text("Reasoning effort is sent for models that support it, such as gpt-5.5.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Section("API Key") {
                    SecureField("API Key", text: $apiKey)
                    
                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Section {
                    Text("Effects with any selected tag are hidden from the LLM.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Excluded Effect Tags")
                } footer: {
                    if selectedExcludedTags.isEmpty {
                        Text("No tags excluded. All effects are available to the LLM.")
                            .font(.caption)
                    } else {
                        Text("Excluded: \(selectedExcludedTags.sorted().joined(separator: ", "))")
                            .font(.caption)
                    }
                }
                
                Section {
                    ForEach(availableTags, id: \.self) { tag in
                        Button {
                            toggleTag(tag)
                        } label: {
                            HStack {
                                Text(tag.replacingOccurrences(of: "_", with: " ").capitalized)
                                Spacer()
                                if selectedExcludedTags.contains(tag) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("LLM Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveSettings()
                    }
                }
            }
            .onAppear {
                loadValues()
                availableTags = loadAvailableTags()
            }
        }
    }
    
    private func loadValues() {
        baseURL = settings.baseURL
        modelName = settings.modelName
        reasoningEffort = settings.reasoningEffort
        selectedExcludedTags = Set(settings.excludedTags)
        
        do {
            apiKey = try KeychainHelper.loadAPIKey()
        } catch KeychainError.itemNotFound {
            apiKey = ""
        } catch {
            statusMessage = "Could not read keychain: \(error.localizedDescription)"
        }
    }
    
    private func loadAvailableTags() -> [String] {
        guard let url = Bundle.main.url(forResource: "effects-catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(LLMEffectCatalog.self, from: data) else {
            return []
        }
        
        var tags = Set<String>()
        for effect in catalog.effects {
            tags.formUnion(effect.tags)
        }
        return tags.sorted()
    }
    
    private func toggleTag(_ tag: String) {
        if selectedExcludedTags.contains(tag) {
            selectedExcludedTags.remove(tag)
        } else {
            selectedExcludedTags.insert(tag)
        }
    }
    
    private func saveSettings() {
        settings.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
        settings.modelName = modelName.trimmingCharacters(in: .whitespaces)
        settings.reasoningEffort = reasoningEffort
        settings.excludedTags = Array(selectedExcludedTags)
        settings.updatedAt = Date()
        
        do {
            if apiKey.isEmpty {
                try KeychainHelper.deleteAPIKey()
            } else {
                try KeychainHelper.saveAPIKey(apiKey)
            }
            
            try modelContext.save()
            dismiss()
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }
}
