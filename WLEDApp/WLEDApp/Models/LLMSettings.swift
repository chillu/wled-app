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
    
    /// Effect tags to include in the LLM context by default.
    /// When empty, all effects are available. Stored as a comma-separated string for SwiftData compatibility.
    var includedTagsString: String
    
    /// Shows the exact prompt payload inline in the scene generator UI.
    var debugPromptModeEnabled: Bool
    
    var createdAt: Date
    var updatedAt: Date
    
    init(
        baseURL: String = "https://api.openai.com/v1",
        modelName: String = "gpt-5.5",
        reasoningEffort: String = "low",
        includedTags: [String] = ["baseline"],
        debugPromptModeEnabled: Bool = false
    ) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.reasoningEffort = reasoningEffort
        self.includedTagsString = includedTags.joined(separator: ",")
        self.debugPromptModeEnabled = debugPromptModeEnabled
        self.createdAt = Date()
        self.updatedAt = Date()
    }
    
    var includedTags: [String] {
        get {
            includedTagsString
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        set {
            includedTagsString = newValue.joined(separator: ",")
        }
    }
}
