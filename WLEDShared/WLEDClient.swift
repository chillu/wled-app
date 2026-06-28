import Foundation

public enum WLEDError: Error, LocalizedError {
    case invalidURL
    case invalidAddress
    case noData
    case decodingFailed(String)
    case httpError(Int)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Could not create a valid URL from the address."
        case .invalidAddress:
            return "Invalid device address."
        case .noData:
            return "No data received from the device."
        case .decodingFailed(let details):
            return "The device responded, but the data format was unexpected: \(details)"
        case .httpError(let code):
            return "HTTP error \(code)."
        case .networkError(let message):
            return "Network error: \(message)"
        }
    }
}

/// Pass-by-reference diagnostics for `WLEDClient.fetchPresets()`.
/// Populated with skipped/playlist preset keys for debugging import issues.
public final class PresetFetchDiagnostics {
    public var totalKeysParsed: Int = 0
    public var skippedKeys: [String] = []
    public var playlistKeys: [String] = []
    public init() {}
}

// MARK: - Effect Catalog Types

public struct WLEDFXData: Codable {
    public let id: Int
    public let name: String
}

public struct WLEDPaletteData: Codable {
    public let id: Int
    public let name: String
}

public struct WLEDRuntimeEffect {
    public let id: Int
    public let name: String
    public let metadata: String?
    public let isSupported: Bool
}

public actor WLEDClient {
    private let baseURL: URL
    private let session: URLSession
    
    public init(address: String) throws {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let url = URL(string: "http://\(trimmed)/json") else {
            throw WLEDError.invalidURL
        }
        self.baseURL = url
        
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        self.session = URLSession(configuration: config)
    }
    
    // MARK: - Core State
    
    public func fetchState() async throws -> WLEDState {
        let url = baseURL.appendingPathComponent("state")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode(WLEDState.self, from: data)
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("State decode failed. Raw response: \(preview)")
        }
    }
    
    public func updateState(_ state: WLEDState) async throws {
        let url = baseURL.appendingPathComponent("state")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(state)
        
        let data = try await performDataTask(for: request)
        _ = try JSONSerialization.jsonObject(with: data)
    }
    
    /// Activates a WLED preset by slot ID.
    /// Sends `{"ps": <id>}` to /json/state, which restores the full preset
    /// (segment layout, effects, colors, brightness) saved on the device.
    public func activatePreset(_ presetId: Int) async throws {
        let state = WLEDState(ps: presetId)
        try await updateState(state)
    }
    
    /// Applies per-segment effect assignments on top of the current device state.
    /// Only the specified fields (`fx`, `col`, `sx`, `ix`, `bri`) are sent per segment;
    /// segment boundaries (`start`/`stop`/`rev`) are left untouched on the device.
    public func applySegmentEffects(_ assignments: [SegmentEffectAssignment]) async throws {
        let segments = assignments.map { assignment in
            WLEDSegment(
                id: assignment.segmentId,
                fx: assignment.effectId,
                sx: assignment.speed ?? 128,
                ix: assignment.intensity ?? 128,
                pal: 0,
                col: assignment.color,
                bri: assignment.brightness
            )
        }
        let state = WLEDState(seg: segments)
        try await updateState(state)
    }
    
    // MARK: - Info & Topology
    
    public func fetchInfo() async throws -> WLEDInfo {
        let url = baseURL.appendingPathComponent("info")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode(WLEDInfo.self, from: data)
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("Info decode failed. Raw response: \(preview)")
        }
    }
    
    // MARK: - Effect & Palette Lists
    
    public func fetchEffectsList() async throws -> [String] {
        let url = baseURL.appendingPathComponent("eff")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode([String].self, from: data)
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("Effects list decode failed. Raw response: \(preview)")
        }
    }
    
    public func fetchPalettesList() async throws -> [String] {
        let url = baseURL.appendingPathComponent("pal")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode([String].self, from: data)
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("Palettes list decode failed. Raw response: \(preview)")
        }
    }
    
    // MARK: - Effect Metadata
    
    /// Fetches effect metadata strings from /json/fxdata.
    /// Returns array of metadata strings indexed by effect ID.
    /// Format: "<params>;<colors>;<palette>;<flags>;<defaults>"
    public func fetchEffectMetadata() async throws -> [String] {
        let url = baseURL.appendingPathComponent("fxdata")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode([String].self, from: data)
        } catch {
            if let recovered = recoverEffectMetadata(from: data) {
                return recovered
            }
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("FX data decode failed. Raw response: \(preview)")
        }
    }
    
    // MARK: - Presets

    /// Fetches saved presets from `/presets.json` (device root).
    /// This is the file the WLED web UI reads; it is not part of the documented `/json` API.
    /// Returns a dictionary keyed by the WLED preset slot ID.
    ///
    /// WLED preset files commonly mix entry shapes: regular state presets, empty slot
    /// placeholders, and playlist entries that reference other slots. We decode each
    /// entry individually so a single malformed/unsupported entry doesn't fail the whole
    /// call; skip-on-error keeps the import resilient across firmware versions.
    ///
    /// `diagnostics` (if non-nil) receives a summary of skipped entries for debugging.
    public func fetchPresets(diagnostics: PresetFetchDiagnostics? = nil) async throws -> [Int: WLEDPreset] {
        let url = baseURL.deletingLastPathComponent().appendingPathComponent("presets.json")
        let data = try await performRequest(to: url)

        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("Presets root is not a JSON object. Raw response: \(preview)")
        }

        let decoder = JSONDecoder()
        var result: [Int: WLEDPreset] = [:]
        var skippedKeys: [String] = []
        var playlistKeys: [String] = []

        for (key, value) in object {
            guard let slotId = Int(key) else {
                skippedKeys.append("'\(key)' (non-numeric)")
                continue
            }
            guard JSONSerialization.isValidJSONObject(value) else {
                skippedKeys.append("'\(key)' (invalid JSON)")
                continue
            }
            guard let entryData = try? JSONSerialization.data(withJSONObject: value) else {
                skippedKeys.append("'\(key)' (serialize failed)")
                continue
            }
            do {
                var preset = try decoder.decode(WLEDPreset.self, from: entryData)
                preset.slotId = slotId
                result[slotId] = preset
            } catch {
                // If the entry has no state fields (likely a playlist), record it separately
                let isPlaylist = (value as? [String: Any])?["ps"] is Any
                if isPlaylist {
                    playlistKeys.append("\(slotId)")
                } else {
                    skippedKeys.append("\(slotId): \(error.localizedDescription)")
                }
            }
        }

        diagnostics?.skippedKeys = skippedKeys
        diagnostics?.playlistKeys = playlistKeys
        diagnostics?.totalKeysParsed = object.count

        if result.isEmpty {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("No presets decoded (skipped \(skippedKeys.count), playlists \(playlistKeys.count)). Raw response: \(preview)")
        }

        return result
    }
    
    // MARK: - Convenience
    
    public func setEffect(
        _ effectId: Int,
        brightness: Int? = nil,
        speed: Int? = nil,
        intensity: Int? = nil,
        transition: Int? = nil,
        tt: Int? = nil,
        on: Bool? = true
    ) async throws {
        let segment = WLEDSegment(
            id: 0,
            start: nil,
            stop: nil,
            startY: nil,
            stopY: nil,
            fx: effectId,
            sx: speed ?? 128,
            ix: intensity ?? 128,
            c1: nil,
            c2: nil,
            c3: nil,
            o1: nil,
            o2: nil,
            o3: nil,
            pal: 0,
            col: nil,
            bri: nil,
            on: nil
        )
        
        let state = WLEDState(
            on: on,
            bri: brightness ?? 128,
            transition: transition,
            tt: tt,
            seg: [segment]
        )
        
        try await updateState(state)
    }
    
    // MARK: - Topology Detection
    
    /// Detects LED topology from WLED device info.
    /// Returns the detected topology and total LED count.
    public func detectTopology() async throws -> (topology: LEDTopology, ledCount: Int) {
        let info = try await fetchInfo()
        
        // Strategy 1: Check if device reports 2D segment fields or has matrix-like capabilities
        // WLED 0.14+ supports 2D; earlier versions are strip-only
        let firmwareVersion = info.ver
        let isModernFirmware = firmwareVersion.compare("0.14.0", options: .numeric) != .orderedAscending
        
        // Strategy 2: Check effect metadata for 2D effects
        let fxData = try? await fetchEffectMetadata()
        let has2DEffects = fxData?.contains { metadata in
            // Flag '2' indicates 2D matrix effect
            let flags = metadata.components(separatedBy: ";")[safe: 3] ?? ""
            return flags.contains("2")
        } ?? false
        
        // Strategy 3: Check if LED count suggests a matrix (e.g., 16x16 = 256, 8x32 = 256)
        // This is a heuristic — matrices often have counts that are perfect squares or common matrix sizes
        let ledCount = info.ledCount
        let isLikelyMatrix = isPerfectSquare(ledCount) || isCommonMatrixSize(ledCount)
        
        // Decision: if modern firmware AND (has 2D effects OR likely matrix size), assume matrix
        let topology: LEDTopology
        if isModernFirmware && (has2DEffects || isLikelyMatrix) {
            topology = .matrix2D
        } else {
            topology = .strip1D
        }
        
        return (topology, ledCount)
    }
    
    // MARK: - Private Helpers
    
    private func performRequest(to url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        
        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode != 200 {
            throw WLEDError.httpError(httpResponse.statusCode)
        }
        
        return data
    }
    
    private func performDataTask(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        
        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode != 200 {
            throw WLEDError.httpError(httpResponse.statusCode)
        }
        
        return data
    }

    /// Some WLED builds return `/json/fxdata` in a loosely encoded array form
    /// that is close to JSON but not valid enough for `JSONDecoder`.
    /// Recover by splitting the outer array on `","` and normalizing the item quoting.
    private func recoverEffectMetadata(from data: Data) -> [String]? {
        guard let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              raw.first == "[",
              raw.last == "]" else {
            return nil
        }

        let body = String(raw.dropFirst().dropLast())
        guard !body.isEmpty else { return [] }

        let parts = body.components(separatedBy: "\",\"")
        let recovered = parts.map { part in
            part
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\"\"", with: "\"")
        }

        return recovered.isEmpty ? nil : recovered
    }
    
    private func isPerfectSquare(_ n: Int) -> Bool {
        let root = Int(Double(n).squareRoot())
        return root * root == n
    }
    
    private func isCommonMatrixSize(_ n: Int) -> Bool {
        // Common matrix dimensions: 8x8=64, 8x32=256, 16x16=256, 16x32=512, 32x32=1024
        let commonSizes = [64, 128, 256, 512, 1024]
        return commonSizes.contains(n)
    }
}

// MARK: - Array Extensions

public extension Array {
    subscript(safe index: Int) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}
