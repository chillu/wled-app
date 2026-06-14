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
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("FX data decode failed. Raw response: \(preview)")
        }
    }
    
    // MARK: - Presets
    
    /// Fetches saved presets from /json/presets.
    /// Returns a dictionary keyed by the WLED preset slot ID.
    public func fetchPresets() async throws -> [Int: WLEDPreset] {
        let url = baseURL.appendingPathComponent("presets")
        let data = try await performRequest(to: url)
        
        do {
            let decoded = try JSONDecoder().decode([String: WLEDPreset].self, from: data)
            return decoded.reduce(into: [Int: WLEDPreset]()) { result, pair in
                if let id = Int(pair.key) {
                    result[id] = pair.value
                }
            }
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("Presets decode failed. Raw response: \(preview)")
        }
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
