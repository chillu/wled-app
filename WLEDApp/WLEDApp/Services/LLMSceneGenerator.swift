import Foundation
import WLEDShared

enum LLMSceneGeneratorError: Error, LocalizedError {
    case missingSettings
    case missingDeviceConnection
    case noPresetsAvailable
    
    var errorDescription: String? {
        switch self {
        case .missingSettings: return "LLM settings not configured."
        case .missingDeviceConnection: return "Not connected to a WLED device."
        case .noPresetsAvailable: return "No usable presets found on the device."
        }
    }
}

@MainActor
final class LLMSceneGenerator: ObservableObject {
    @Published var isGenerating = false
    @Published var generatedResponse: LLMSceneResponse?
    @Published var errorMessage: String?
    @Published var lastSystemPrompt: String?
    @Published var lastUserPrompt: String?
    
    private let settings: LLMSettings
    private let client: WLEDClient
    private let presetDescriptionsBySlotId: [Int: String]
    private let catalogLoader = LLMEffectCatalogLoader()
    
    init(
        settings: LLMSettings,
        client: WLEDClient,
        presetDescriptionsBySlotId: [Int: String] = [:]
    ) {
        self.settings = settings
        self.client = client
        self.presetDescriptionsBySlotId = presetDescriptionsBySlotId
    }
    
    func generate(userPrompt: String) async {
        isGenerating = true
        errorMessage = nil
        generatedResponse = nil
        lastUserPrompt = userPrompt
        
        do {
            guard let apiKey = try? KeychainHelper.loadAPIKey(), !apiKey.isEmpty else {
                throw LLMError.missingAPIKey
            }
            
            let catalog = try await catalogLoader.loadBundledCatalog()
            
            async let effectsTask = client.fetchEffectsList()
            async let palettesTask = client.fetchPalettesList()
            async let fxDataTask = client.fetchEffectMetadata()
            async let presetsTask = client.fetchPresets(diagnostics: PresetFetchDiagnostics())
            async let infoTask = client.fetchInfo()
            
            let deviceEffects = try await effectsTask
            let devicePalettes = try await palettesTask
            let fxData = try await fxDataTask
            let presets = try await presetsTask
            let info = try await infoTask
            
            let topology: LEDTopology
            do {
                (topology, _) = try await client.detectTopology()
            } catch {
                topology = .strip1D
            }
            
            let (effects, palettes) = await catalogLoader.mergeWithRuntime(
                catalog: catalog,
                deviceEffectNames: deviceEffects,
                devicePaletteNames: devicePalettes,
                fxData: fxData,
                topology: topology
            )
            
            let presetLayouts = await catalogLoader.buildPresetLayouts(
                from: presets,
                totalLEDs: info.ledCount,
                presetDescriptionsBySlotId: presetDescriptionsBySlotId
            )
            
            guard !presetLayouts.isEmpty else {
                throw LLMSceneGeneratorError.noPresetsAvailable
            }
            
            let systemPrompt = LLMPromptBuilder.buildSystemPrompt(
                effects: effects,
                palettes: palettes,
                presets: presetLayouts,
                includedTags: settings.includedTags,
                topology: topology
            )
            lastSystemPrompt = systemPrompt
            
            let llmClient = LLMClient(
                baseURL: settings.baseURL,
                apiKey: apiKey,
                modelName: settings.modelName,
                reasoningEffort: settings.reasoningEffort
            )
            
            let response = try await llmClient.generateScene(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
            
            generatedResponse = response
        } catch let error as LLMError {
            errorMessage = error.localizedDescription
        } catch let error as WLEDError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = "Generation failed: \(error.localizedDescription)"
        }
        
        isGenerating = false
    }
    
    static func makeScene(
        from response: LLMSceneResponse,
        userPrompt: String,
        systemPrompt: String? = nil,
        sourceAddress: String
    ) -> Scene {
        let segmentEffects = response.segmentEffects.map { assignment in
            SegmentEffectAssignment(
                segmentId: assignment.segmentId,
                effectId: assignment.effectId,
                color: assignment.color,
                speed: assignment.speed,
                intensity: assignment.intensity,
                brightness: assignment.brightness
            )
        }
        
        return Scene(
            title: response.title,
            userPrompt: userPrompt,
            kind: .composite,
            presetId: response.presetId,
            segmentEffects: segmentEffects,
            layoutDescription: response.description,
            llmSystemPrompt: systemPrompt,
            sourceDeviceAddress: sourceAddress
        )
    }
}
