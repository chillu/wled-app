import Foundation
import WLEDShared

enum LLMError: Error, LocalizedError {
    case invalidURL
    case missingAPIKey
    case invalidResponse
    case decodingFailed(String)
    case apiError(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid API base URL"
        case .missingAPIKey: return "API key is missing. Add it in Settings."
        case .invalidResponse: return "Unexpected response from LLM API"
        case .decodingFailed(let msg): return "Failed to decode LLM response: \(msg)"
        case .apiError(let msg): return "LLM API error: \(msg)"
        }
    }
}

struct LLMSceneResponse: Codable {
    let title: String
    let description: String
    let presetId: Int
    let segmentEffects: [LLMSegmentEffectAssignment]
}

struct LLMSegmentEffectAssignment: Codable {
    let segmentId: Int
    let effectId: Int
    let speed: Int?
    let intensity: Int?
    let brightness: Int?
    let color: [[Int]]?
}

actor LLMClient {
    private let baseURL: String
    private let apiKey: String
    private let modelName: String
    private let reasoningEffort: String
    
    init(baseURL: String, apiKey: String, modelName: String, reasoningEffort: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.modelName = modelName
        self.reasoningEffort = reasoningEffort
    }
    
    func generateScene(systemPrompt: String, userPrompt: String) async throws -> LLMSceneResponse {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespaces).appending("/chat/completions")) else {
            throw LLMError.invalidURL
        }
        
        guard !apiKey.isEmpty else {
            throw LLMError.missingAPIKey
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        
        var body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ],
            "response_format": ["type": "json_object"]
        ]
        
        // Only send reasoning_effort for known reasoning models
        if isReasoningModel(modelName) {
            body["reasoning_effort"] = reasoningEffort
        }
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMError.invalidResponse
        }
        
        guard (200...299).contains(httpResponse.statusCode) else {
            let bodyString = String(data: data, encoding: .utf8) ?? "<no body>"
            throw LLMError.apiError("HTTP \(httpResponse.statusCode): \(bodyString)")
        }
        
        let rawContent = try extractContent(from: data)
        return try parseSceneResponse(rawContent)
    }
    
    private func isReasoningModel(_ model: String) -> Bool {
        let lower = model.lowercased()
        return lower.contains("gpt-5.5") || lower.contains("o1") || lower.contains("o3") || lower.contains("reasoning")
    }
    
    private func extractContent(from data: Data) throws -> String {
        struct ChatCompletionResponse: Codable {
            struct Choice: Codable {
                struct Message: Codable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }
        
        do {
            let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            guard let first = decoded.choices.first?.message.content else {
                throw LLMError.decodingFailed("No choices in response")
            }
            return first
        } catch {
            throw LLMError.decodingFailed("Could not parse chat completion: \(error.localizedDescription)")
        }
    }
    
    private func parseSceneResponse(_ content: String) throws -> LLMSceneResponse {
        let cleaned = content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let data = cleaned.data(using: .utf8) else {
            throw LLMError.decodingFailed("Response is not valid UTF-8")
        }
        
        do {
            return try JSONDecoder().decode(LLMSceneResponse.self, from: data)
        } catch {
            throw LLMError.decodingFailed("\(error.localizedDescription). Raw: \(cleaned)")
        }
    }
}
