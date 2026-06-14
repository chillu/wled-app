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

// MARK: - User Preset (Patterns, Effects, Sequences)

@Model
class UserPreset {
    var id: UUID
    var title: String
    var userPrompt: String
    var type: PresetType
    var configuration: PresetConfiguration
    var audioAssetName: String?
    var createdAt: Date
    var updatedAt: Date
    
    /// If this preset was imported from a WLED device, the slot ID it came from.
    var sourcePresetId: Int?
    /// If this preset was imported from a WLED device, the address of that device.
    var sourceDeviceAddress: String?
    
    init(
        title: String,
        userPrompt: String,
        type: PresetType,
        configuration: PresetConfiguration,
        audioAssetName: String? = nil,
        sourcePresetId: Int? = nil,
        sourceDeviceAddress: String? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.userPrompt = userPrompt
        self.type = type
        self.configuration = configuration
        self.audioAssetName = audioAssetName
        self.sourcePresetId = sourcePresetId
        self.sourceDeviceAddress = sourceDeviceAddress
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

enum PresetType: String, Codable {
    case pattern
    case effect
    case oneOff
}

// MARK: - Preset Configuration

enum PresetConfiguration: Codable {
    case simple(WLEDState)
    case sequence([TimedState])
}

struct TimedState: Codable {
    var state: WLEDState
    var duration: TimeInterval?
    var transition: Int
}
