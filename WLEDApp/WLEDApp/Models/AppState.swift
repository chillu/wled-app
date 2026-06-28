import Foundation
import SwiftData
import WLEDShared

// MARK: - App State (Device Connection & Topology)

@Model
class AppState {
    var wledDeviceAddress: String
    var detectedTopology: LEDTopology
    var totalLEDCount: Int
    var firmwareVersion: String
    var lastConnectedAt: Date?
    
    init(
        address: String = "",
        topology: LEDTopology = .strip1D,
        ledCount: Int = 0,
        version: String = ""
    ) {
        self.wledDeviceAddress = address
        self.detectedTopology = topology
        self.totalLEDCount = ledCount
        self.firmwareVersion = version
        self.lastConnectedAt = nil
    }
}

// MARK: - Scene (App-level lighting scenes on top of WLED presets)

/// Distinguishes scenes that are pure WLED device presets (baseline, tuned in the
/// WLED web UI) from scenes the app builds on top of a device preset layout.
enum SceneKind: String, Codable {
    /// Imported from the WLED device. Activating just sends `{"ps": N}` —
    /// the device preset's own effects and segment config are used as-is.
    /// `segmentEffects` is always nil for this kind.
    case devicePreset
    /// Created in the app (by user or LLM). Uses a WLED preset for segment layout
    /// (`presetId`), then optionally overlays per-segment effects (`segmentEffects`).
    case composite
}

@Model
class Scene {
    var id: UUID
    var title: String
    var userPrompt: String
    var kind: SceneKind
    
    /// WLED preset slot ID. When a Scene is activated, this preset is loaded
    /// first to set up the segment layout (boundaries, reverse flags, etc.).
    /// For device-imported presets this is the device slot; for composite scenes
    /// it is the preset the LLM/user chose as the best layout for the prompt.
    var presetId: Int?
    
    /// Optional per-segment effect overlay applied AFTER the preset is loaded.
    /// Always nil for `.devicePreset` scenes. May be nil for `.composite` scenes
    /// if the scene only wants to activate the preset without overriding effects.
    var segmentEffects: [SegmentEffectAssignment]?
    
    /// Natural-language description of what this scene's layout is good for,
    /// e.g. "Zigzag raindrop strands, good for directional rain effects".
    /// Used as context for the LLM when choosing a layout for new scenes.
    var layoutDescription: String?
    
    var audioAssetName: String?
    var sourceDeviceAddress: String?
    var createdAt: Date
    var updatedAt: Date
    
    init(
        title: String,
        userPrompt: String,
        kind: SceneKind = .composite,
        presetId: Int? = nil,
        segmentEffects: [SegmentEffectAssignment]? = nil,
        layoutDescription: String? = nil,
        audioAssetName: String? = nil,
        sourceDeviceAddress: String? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.userPrompt = userPrompt
        self.kind = kind
        self.presetId = presetId
        self.segmentEffects = segmentEffects
        self.layoutDescription = layoutDescription
        self.audioAssetName = audioAssetName
        self.sourceDeviceAddress = sourceDeviceAddress
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}
