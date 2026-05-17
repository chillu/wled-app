import Foundation

enum WLEDError: Error, LocalizedError {
    case invalidURL
    case invalidAddress
    case noData
    case decodingFailed(String)
    case httpError(Int)
    case networkError(String)
    
    var errorDescription: String? {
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

actor WLEDClient {
    private let baseURL: URL
    private let session: URLSession
    
    init(address: String) throws {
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
    
    func fetchState() async throws -> WLEDState {
        let url = baseURL.appendingPathComponent("state")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode(WLEDState.self, from: data)
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("State decode failed. Raw response: \(preview)")
        }
    }
    
    func updateState(_ state: WLEDState) async throws {
        let url = baseURL.appendingPathComponent("state")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(state)
        
        let data = try await performDataTask(for: request)
        
        // WLED returns [{"success": true}] or similar
        _ = try JSONSerialization.jsonObject(with: data)
    }
    
    func setEffect(_ effectId: Int, brightness: Int? = nil, speed: Int? = nil, intensity: Int? = nil, transition: Int? = nil, tt: Int? = nil, on: Bool? = true) async throws {
        var segment = WLEDSegment(
            id: 0,
            fx: effectId,
            sx: speed ?? 128,
            ix: intensity ?? 128,
            pal: 0,
            col: nil
        )
        
        var state = WLEDState(
            on: on,
            bri: brightness ?? 128,
            transition: transition,
            tt: tt,
            seg: [segment]
        )
        
        try await updateState(state)
    }
    
    func fetchInfo() async throws -> WLEDInfo {
        let url = baseURL.appendingPathComponent("info")
        let data = try await performRequest(to: url)
        
        do {
            return try JSONDecoder().decode(WLEDInfo.self, from: data)
        } catch {
            let preview = String(data: data, encoding: .utf8)?.prefix(200) ?? "<not UTF-8>"
            throw WLEDError.decodingFailed("Info decode failed. Raw response: \(preview)")
        }
    }
    
    // MARK: - Private helpers
    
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
}
