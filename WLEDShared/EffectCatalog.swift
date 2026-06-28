import Foundation

// MARK: - Effect Catalog Types

public struct EffectCatalog: Codable {
    public let effects: [CatalogEffect]
    public let palettes: [CatalogPalette]
}

public struct CatalogEffect: Codable {
    public let id: Int
    public let name: String
    public let description: String
    public let flags: [String]
    public let colors: [String]?
    public let tags: [String]
    public let parameters: [EffectParameter]
    public let palette: Bool
    public let defaults: [String: Int]?
}

public struct CatalogPalette: Codable {
    public let id: Int
    public let name: String
    public let description: String
}

public struct EffectParameter: Codable {
    public let key: String
    public let label: String
    public let description: String
}

// MARK: - Runtime Merged Catalog

public struct AnnotatedEffect {
    public let id: Int
    public let name: String
    public let description: String
    public let flags: [String]
    public let tags: [String]
    public let parameters: [EffectParameter]
    public let palette: Bool
    public let defaults: [String: Int]?
    public let isSupported: Bool
    public let isCustom: Bool
}

public struct AnnotatedPalette {
    public let id: Int
    public let name: String
    public let description: String
}

// MARK: - Catalog Loader

public actor EffectCatalogLoader {
    private var bundledCatalog: EffectCatalog?
    private var runtimeCatalog: EffectCatalog?
    
    /// Loads the bundled catalog from the app bundle.
    public func loadBundledCatalog() throws -> EffectCatalog {
        guard let url = Bundle.main.url(forResource: "effects-catalog", withExtension: "json") else {
            // Return empty catalog if file not found (will be populated later)
            return EffectCatalog(effects: [], palettes: [])
        }
        
        let data = try Data(contentsOf: url)
        let catalog = try JSONDecoder().decode(EffectCatalog.self, from: data)
        self.bundledCatalog = catalog
        return catalog
    }
    
    /// Merges runtime-discovered effects with bundled descriptions.
    public func mergeWithRuntime(
        effectNames: [String],
        paletteNames: [String],
        fxData: [String],
        topology: LEDTopology
    ) -> [AnnotatedEffect] {
        var annotatedEffects: [AnnotatedEffect] = []
        
        for (index, name) in effectNames.enumerated() {
            // Skip unsupported/reserved effects
            guard name != "RSVD" && name != "-" else { continue }
            
            let metadata = index < fxData.count ? fxData[index] : nil
            let flags = Self.parseFlags(from: metadata)
            
            // Filter by topology
            let isCompatible = Self.isEffectCompatible(flags: flags, topology: topology)
            
            // Find bundled description
            let bundledEffect = bundledCatalog?.effects.first { $0.id == index }
            let description = bundledEffect?.description ?? "No description available"
            let parameters = bundledEffect?.parameters ?? []
            let palette = bundledEffect?.palette ?? true // Default to true
            let defaults = bundledEffect?.defaults
            
            let isCustom = bundledEffect == nil
            
            annotatedEffects.append(AnnotatedEffect(
                id: index,
                name: name,
                description: description,
                flags: flags,
                tags: bundledEffect?.tags ?? [],
                parameters: parameters,
                palette: palette,
                defaults: defaults,
                isSupported: isCompatible,
                isCustom: isCustom
            ))
        }
        
        return annotatedEffects
    }
    
    /// Builds the LLM system prompt from the filtered catalog.
    public func buildSystemPrompt(
        effects: [AnnotatedEffect],
        palettes: [AnnotatedPalette],
        topology: LEDTopology,
        mode: PromptMode
    ) -> String {
        var prompt = "You are an expert LED lighting designer. "
        
        switch mode {
        case .creation:
            prompt += "The user will describe a mood or scene. Your task is to select appropriate effects and parameters from the catalog below to create that atmosphere.\n\n"
        case .refinement:
            prompt += "The user wants to refine an existing LED configuration. Make minimal changes to fulfill their request while preserving the overall mood.\n\n"
        }
        
        prompt += "LED INSTALLATION:\n"
        prompt += "- Topology: \(topology == .strip1D ? "1D LED strip" : "2D LED matrix")\n\n"
        
        prompt += "AVAILABLE EFFECTS (only these may be used):\n"
        for effect in effects where effect.isSupported {
            prompt += "\n\(effect.id): \(effect.name)\n"
            prompt += "  Description: \(effect.description)\n"
            if !effect.parameters.isEmpty {
                prompt += "  Parameters:\n"
                for param in effect.parameters {
                    prompt += "    \(param.key) (\(param.label)): \(param.description)\n"
                }
            }
            if effect.palette {
                prompt += "  Supports color palettes\n"
            }
            if let defaults = effect.defaults {
                prompt += "  Suggested defaults: \(defaults)\n"
            }
        }
        
        prompt += "\nAVAILABLE COLOR PALETTES:\n"
        for palette in palettes {
            prompt += "\(palette.id): \(palette.name) - \(palette.description)\n"
        }
        
        prompt += "\nINSTRUCTIONS:\n"
        prompt += "- Return ONLY valid JSON in the specified format\n"
        prompt += "- Use only effect IDs and palette IDs from the catalog above\n"
        prompt += "- Speed (sx): 0-255, lower is slower\n"
        prompt += "- Intensity (ix): 0-255\n"
        prompt += "- Colors (col): array of RGB arrays, e.g., [[255,0,0],[0,255,0]]\n"
        
        return prompt
    }
    
    // MARK: - Parsing Helpers
    
    /// Parses the flags string from fxdata metadata.
    /// Format: "<params>;<colors>;<palette>;<flags>;<defaults>"
    private static func parseFlags(from metadata: String?) -> [String] {
        guard let metadata = metadata else { return ["1"] } // Default to 1D
        
        let parts = metadata.components(separatedBy: ";")
        guard parts.count >= 4 else { return ["1"] }
        
        let flagsString = parts[3]
        return flagsString.map { String($0) }
    }
    
    /// Checks if an effect is compatible with the detected topology.
    private static func isEffectCompatible(flags: [String], topology: LEDTopology) -> Bool {
        // Flags:
        // 0: single LED (unused)
        // 1: 1D optimized
        // 2: requires 2D matrix
        // 3: requires 3D cube (unused)
        
        let hasFlag1 = flags.contains("1")
        let hasFlag2 = flags.contains("2")
        
        switch topology {
        case .strip1D:
            // Strip can use 1D effects and effects that support both
            return hasFlag1 || !hasFlag2
        case .matrix2D:
            // Matrix can use 2D effects and effects that support both
            return hasFlag2 || hasFlag1
        }
    }
}

public enum PromptMode {
    case creation
    case refinement
}
