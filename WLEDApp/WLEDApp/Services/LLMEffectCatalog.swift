import Foundation
import WLEDShared

// MARK: - Catalog Types (WLEDApp-specific, includes effect tags)

struct LLMEffectCatalog: Codable {
    let effects: [LLMCatalogEffect]
    let palettes: [LLMCatalogPalette]
}

struct LLMCatalogEffect: Codable {
    let id: Int
    let name: String
    let description: String
    let flags: [String]
    let tags: [String]
    let parameters: [LLMEffectParameter]
    let palette: Bool
    let defaults: [String: Int]?
}

struct LLMCatalogPalette: Codable {
    let id: Int
    let name: String
    let description: String
}

struct LLMEffectParameter: Codable {
    let key: String
    let label: String
    let description: String
}

// MARK: - Runtime Annotated Types

struct LLMAnnotatedEffect {
    let id: Int
    let name: String
    let description: String
    let tags: [String]
    let parameters: [LLMEffectParameter]
    let palette: Bool
    let defaults: [String: Int]?
    let isSupported: Bool
}

struct LLMAnnotatedPalette {
    let id: Int
    let name: String
    let description: String
}

struct LLMPresetLayout {
    let slotId: Int
    let name: String
    let layoutDescription: String?
    let segments: [LLMPresetSegment]
    let totalLEDs: Int
    let isAlternating: Bool
    let isContinuous: Bool
}

struct LLMPresetSegment {
    let id: Int
    let name: String
    let start: Int
    let stop: Int
    let length: Int
    let isReversed: Bool
}

// MARK: - Catalog Loader

actor LLMEffectCatalogLoader {
    private var bundledCatalog: LLMEffectCatalog?
    
    func loadBundledCatalog() throws -> LLMEffectCatalog {
        if let bundledCatalog { return bundledCatalog }
        
        guard let url = Bundle.main.url(forResource: "effects-catalog", withExtension: "json") else {
            throw LLMCatalogError.missingCatalog
        }
        
        let data = try Data(contentsOf: url)
        let catalog = try JSONDecoder().decode(LLMEffectCatalog.self, from: data)
        self.bundledCatalog = catalog
        return catalog
    }
    
    /// Merges the bundled catalog with the runtime device effect/palette lists.
    /// The device lists are authoritative for IDs/names; we enrich with bundled descriptions, params and tags.
    func mergeWithRuntime(
        catalog: LLMEffectCatalog,
        deviceEffectNames: [String],
        devicePaletteNames: [String],
        fxData: [String],
        topology: LEDTopology
    ) -> (effects: [LLMAnnotatedEffect], palettes: [LLMAnnotatedPalette]) {
        let bundledByID = Dictionary(uniqueKeysWithValues: catalog.effects.map { ($0.id, $0) })
        
        let effects: [LLMAnnotatedEffect] = deviceEffectNames.enumerated().compactMap { index, name in
            guard name != "RSVD" && name != "-" else { return nil }
            
            let bundled = bundledByID[index]
            let metadata = index < fxData.count ? fxData[index] : nil
            let flags = Self.parseFlags(from: metadata)
            let isSupported = Self.isEffectCompatible(flags: flags, topology: topology)
            
            return LLMAnnotatedEffect(
                id: index,
                name: name,
                description: bundled?.description ?? "No description available",
                tags: bundled?.tags ?? [],
                parameters: bundled?.parameters ?? [],
                palette: bundled?.palette ?? true,
                defaults: bundled?.defaults,
                isSupported: isSupported
            )
        }
        
        let palettes: [LLMAnnotatedPalette] = devicePaletteNames.enumerated().map { index, name in
            let bundled = catalog.palettes.first { $0.id == index }
            return LLMAnnotatedPalette(
                id: index,
                name: name,
                description: bundled?.description ?? ""
            )
        }
        
        return (effects, palettes)
    }
    
    // MARK: - Preset Layout Builder
    
    func buildPresetLayouts(
        from presets: [Int: WLEDPreset],
        totalLEDs: Int,
        presetDescriptionsBySlotId: [Int: String] = [:]
    ) -> [LLMPresetLayout] {
        presets.compactMap { slotId, preset in
            guard let state = preset.state,
                  let segments = state.seg else { return nil }
            
            let validSegments = segments
                .filter { ($0.stop ?? 0) > ($0.start ?? 0) }
                .map { seg in
                    LLMPresetSegment(
                        id: seg.id,
                        name: seg.n ?? "Segment \(seg.id)",
                        start: seg.start ?? 0,
                        stop: seg.stop ?? 0,
                        length: (seg.stop ?? 0) - (seg.start ?? 0),
                        isReversed: seg.rev ?? false
                    )
                }
                .sorted { $0.id < $1.id }
            
            guard !validSegments.isEmpty else { return nil }
            
            // Heuristic: a layout is "alternating" if non-first segments alternate rev flags
            let strandSegments = validSegments.dropFirst()
            let hasAlternatingDirections = strandSegments.count > 1 &&
                Set(strandSegments.map(\.isReversed)).count > 1
            
            // Heuristic: a layout is "continuous" if there's a single large strand segment
            let hasSingleStrand = strandSegments.count == 1 &&
                (strandSegments.first?.length ?? 0) > totalLEDs / 3
            
            return LLMPresetLayout(
                slotId: slotId,
                name: preset.name ?? "Preset \(slotId)",
                layoutDescription: presetDescriptionsBySlotId[slotId],
                segments: Array(validSegments),
                totalLEDs: totalLEDs,
                isAlternating: hasAlternatingDirections,
                isContinuous: hasSingleStrand || !hasAlternatingDirections
            )
        }
        .sorted { $0.slotId < $1.slotId }
    }
    
    // MARK: - Helpers
    
    private static func parseFlags(from metadata: String?) -> [String] {
        guard let metadata else { return ["1"] }
        let parts = metadata.components(separatedBy: ";")
        guard parts.count >= 4 else { return ["1"] }
        return parts[3].map { String($0) }
    }
    
    private static func isEffectCompatible(flags: [String], topology: LEDTopology) -> Bool {
        let hasFlag1 = flags.contains("1")
        let hasFlag2 = flags.contains("2")
        
        switch topology {
        case .strip1D:
            return hasFlag1 || !hasFlag2
        case .matrix2D:
            return hasFlag2 || hasFlag1
        }
    }
}

enum LLMCatalogError: Error {
    case missingCatalog
}

// MARK: - Prompt Builder

struct LLMPromptBuilder {
    static func buildSystemPrompt(
        effects: [LLMAnnotatedEffect],
        palettes: [LLMAnnotatedPalette],
        presets: [LLMPresetLayout],
        includedTags: [String],
        topology: LEDTopology
    ) -> String {
        let visibleEffects = effects.filter { effect in
            includedTags.isEmpty || effect.tags.contains(where: { includedTags.contains($0) })
        }
        
        var prompt = "You are an expert LED lighting designer for a WLED installation.\n\n"
        
        prompt += "LED INSTALLATION\n"
        prompt += "- Topology: \(topology == .strip1D ? "1D LED strip" : "2D LED matrix")\n"
        if let totalLEDs = presets.first?.totalLEDs {
            prompt += "- Total LEDs: \(totalLEDs)\n"
        }
        prompt += "\n"
        
        prompt += "AVAILABLE EFFECTS (use only these IDs; names and tags describe behaviour)\n"
        prompt += "Tags indicate what each effect is good for. Prefer tags that match the user's request.\n"
        prompt += "Common tags: motion_directional (runs along the strip), motion_organic (flowing waves), sparkle_random (twinkles/rain/fireworks), static_glow (steady colour), pattern_geometric (repeating shapes), simulation_natural (fire/water/etc), reactive_audio (sound-reactive; only use if audio is relevant).\n\n"
        
        for effect in visibleEffects where effect.isSupported {
            let tags = effect.tags.isEmpty ? "" : " [\(effect.tags.joined(separator: ", "))]"
            prompt += "\(effect.id): \(effect.name)\(tags) - \(effect.description)\n"
            
            let params = effect.parameters.map { "\($0.key)=\($0.label)" }.joined(separator: ", ")
            if !params.isEmpty {
                prompt += "    Params: \(params)\n"
            }
            if effect.palette {
                prompt += "    Supports palette\n"
            }
            if let defaults = effect.defaults, !defaults.isEmpty {
                prompt += "    Defaults: \(defaults)\n"
            }
        }
        
        prompt += "\nAVAILABLE COLOUR PALETTES\n"
        for palette in palettes {
            prompt += "\(palette.id): \(palette.name) - \(palette.description)\n"
        }
        
        prompt += "\nAVAILABLE LAYOUT PRESETS (choose the one whose structure best fits the request)\n"
        if presets.isEmpty {
            prompt += "No presets loaded. Use presetId 0 and only segment 0.\n"
        } else {
            for preset in presets {
                prompt += "\nPreset #\(preset.slotId)\n"
                if let description = preset.layoutDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !description.isEmpty {
                    prompt += "  Description: \(description)\n"
                } else {
                    prompt += "  Title: \"\(preset.name)\"\n"
                }
                prompt += "  Segments:\n"
                for segment in preset.segments {
                    let wiringCorrection = segment.isReversed ? "reverse enabled" : "normal"
                    prompt += "    - Segment \(segment.id) \"\(segment.name)\": \(segment.length) LEDs, wiring correction: \(wiringCorrection)\n"
                }
                prompt += "  Layout notes:\n"
                if preset.isAlternating {
                    prompt += "    - Alternating strand layout. The wiring correction is already saved in the WLED preset and is applied automatically when the preset is activated.\n"
                    prompt += "    - For directional effects, assign effects for the intended physical motion; do not invert, avoid, or compensate for strands with reverse enabled.\n"
                    prompt += "    - Great for: sparkle_random effects (rain, twinkles, fireworks), or per-strand variations.\n"
                }
                if preset.isContinuous {
                    prompt += "    - Continuous/unified direction. Great for: motion_directional effects (chase, running, wipe, rainbow runner).\n"
                }
            }
        }
        
        prompt += "\nINSTRUCTIONS\n"
        prompt += "1. Pick ONE presetId from the Available Layout Presets that best matches the user's request.\n"
        prompt += "2. Assign an effect to each segment. Use DIFFERENT effects for different segments when it improves the scene.\n"
        prompt += "3. Only use effect IDs listed above.\n"
        prompt += "4. Speed (sx): 0-255, lower is slower. Intensity (ix): 0-255. Brightness (bri): 0-255.\n"
        prompt += "5. Colours (col): array of 1-3 RGB arrays, e.g. [[255,0,0],[0,255,0]].\n"
        prompt += "6. Return ONLY valid JSON with no markdown, no commentary.\n"
        
        prompt += "\nOUTPUT FORMAT\n"
        prompt += "{\n"
        prompt += "  \"title\": \"Short scene title\",\n"
        prompt += "  \"description\": \"One-sentence explanation of the choices\",\n"
        prompt += "  \"presetId\": 1,\n"
        prompt += "  \"segmentEffects\": [\n"
        prompt += "    {\"segmentId\": 0, \"effectId\": 28, \"speed\": 128, \"intensity\": 128, \"brightness\": 255, \"color\": [[255,255,255]]}\n"
        prompt += "  ]\n"
        prompt += "}\n"
        
        return prompt
    }
}
