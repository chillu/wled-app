import Foundation
import SwiftData

@Model
class LLMSettings {
    /// Base URL for the OpenAI-compatible API. Default is OpenAI.
    var baseURL: String
    
    /// Model name to use. Default is a reasoning model with low reasoning effort.
    var modelName: String
    
    /// Reasoning effort for supported reasoning models (o1, o3-mini, etc.).
    /// Ignored for non-reasoning models.
    var reasoningEffort: String
    
    /// Effect tags to exclude from the LLM context by default.
    /// Stored as a comma-separated string for SwiftData compatibility.
    var excludedTagsString: String
    
    var createdAt: Date
    var updatedAt: Date
    
    init(
        baseURL: String = "https://api.openai.com/v1",
        modelName: String = "gpt-5.5",
        reasoningEffort: String = "low",
        excludedTags: [String] = ["game_2d", "text_image"]
    ) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.reasoningEffort = reasoningEffort
        self.excludedTagsString = excludedTags.joined(separator: ",")
        self.createdAt = Date()
        self.updatedAt = Date()
    }
    
    var excludedTags: [String] {
        get {
            excludedTagsString
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        set {
            excludedTagsString = newValue.joined(separator: ",")
        }
    }
}
