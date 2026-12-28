import Combine
import Foundation

enum TranslationProvider: String, CaseIterable, Identifiable {
    case ollama
    case openAICompatible = "openai_compatible"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ollama:
            return "Ollama"
        case .openAICompatible:
            return "OpenAI-Compatible"
        }
    }
}

class AppSettings: ObservableObject {
    static let shared = AppSettings()

    static let defaultOllamaModel = "qwen2.5:0.5b"
    static let defaultOpenAIModel = "gpt-4.1-mini"
    static let defaultOpenAIBaseURL = "https://api.openai.com/v1"
    static let defaultSystemPrompt = """
    Preserve the exact meaning, including qualifications, uncertainty, and implied meaning. Do not add details or drop information.
    Write as a native speaker would in the target language. Render idioms by their intended meaning; if there is no close equivalent, convey the meaning plainly. Match the source's tone, formality, and voice. Keep its imagery when it works naturally in the target language.
    For a standalone word, give one concise common equivalent. Preserve names, numbers, units, code, and meaningful line breaks. Use target-language punctuation.

    Return only the translation, without labels or notes.
    """

    private static let previousDefaultSystemPrompt = """
    You are a translation engine.
    If the source text is Chinese, translate it to English.
    Otherwise, translate it to Simplified Chinese.
    Output only the translation.
    Preserve meaning, tone, punctuation, numbers, casing, and line breaks.
    Do not explain, annotate, add alternatives, or use quotation marks.
    """

    private enum Keys {
        static let provider = "FloatTranslatorProvider"
        static let systemPrompt = "FloatTranslatorSystemPrompt"
        static let targetLanguage = "FloatTranslatorTargetLanguage"
        static let ollamaModel = "FloatTranslatorOllamaModel"
        static let ollamaThinkingEnabled = "FloatTranslatorOllamaThinkingEnabled"
        static let openAIModel = "FloatTranslatorOpenAIModel"
        static let openAIBaseURL = "FloatTranslatorOpenAIBaseURL"
        static let openAIAPIKey = "FloatTranslatorOpenAIAPIKey"
    }

    @Published var provider: TranslationProvider {
        didSet {
            save(provider.rawValue, forKey: Keys.provider)
        }
    }

    @Published var systemPrompt: String {
        didSet {
            if systemPrompt == Self.defaultSystemPrompt {
                UserDefaults.standard.removeObject(forKey: Keys.systemPrompt)
            } else {
                save(systemPrompt, forKey: Keys.systemPrompt)
            }
        }
    }

    @Published var targetLanguage: String {
        didSet {
            save(targetLanguage, forKey: Keys.targetLanguage)
        }
    }

    @Published var ollamaModel: String {
        didSet {
            save(ollamaModel, forKey: Keys.ollamaModel)
        }
    }

    @Published var ollamaThinkingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(ollamaThinkingEnabled, forKey: Keys.ollamaThinkingEnabled)
        }
    }

    @Published var openAIModel: String {
        didSet {
            save(openAIModel, forKey: Keys.openAIModel)
        }
    }

    @Published var openAIBaseURL: String {
        didSet {
            save(openAIBaseURL, forKey: Keys.openAIBaseURL)
        }
    }

    private(set) var openAICredentialRevision = UUID()

    @Published var openAIAPIKey: String {
        didSet {
            if effectiveOpenAIAPIKey != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) {
                openAICredentialRevision = UUID()
            }
            save(openAIAPIKey, forKey: Keys.openAIAPIKey)
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        let providerRaw = defaults.string(forKey: Keys.provider) ?? TranslationProvider.ollama.rawValue
        provider = TranslationProvider(rawValue: providerRaw) ?? .ollama
        let savedSystemPrompt = defaults.string(forKey: Keys.systemPrompt)
        if savedSystemPrompt == Self.previousDefaultSystemPrompt {
            defaults.removeObject(forKey: Keys.systemPrompt)
            systemPrompt = Self.defaultSystemPrompt
        } else {
            systemPrompt = savedSystemPrompt ?? Self.defaultSystemPrompt
        }
        targetLanguage = defaults.string(forKey: Keys.targetLanguage) ?? ""
        ollamaModel = defaults.string(forKey: Keys.ollamaModel) ?? Self.defaultOllamaModel
        ollamaThinkingEnabled = defaults.bool(forKey: Keys.ollamaThinkingEnabled)
        openAIModel = defaults.string(forKey: Keys.openAIModel) ?? Self.defaultOpenAIModel
        openAIBaseURL = defaults.string(forKey: Keys.openAIBaseURL) ?? Self.defaultOpenAIBaseURL
        openAIAPIKey = defaults.string(forKey: Keys.openAIAPIKey) ?? ""
    }

    var effectiveSystemPrompt: String {
        let trimmed = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultSystemPrompt : trimmed
    }

    var effectiveTranslationInstructions: String {
        let prompt = effectiveSystemPrompt
        let target = targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)

        if prompt == Self.defaultSystemPrompt {
            let direction = target.isEmpty
                ? "Translate the text below. If it is mainly Chinese, translate into English; otherwise translate into Simplified Chinese (简体中文)."
                : "Detect the source language and translate the text below into \(target)."
            return "\(direction)\n\n\(prompt)"
        }

        guard !target.isEmpty else { return prompt }
        return "\(prompt)\n\nDetect the source language and translate into \(target). This overrides any conflicting language instructions."
    }

    var effectiveOllamaModel: String {
        let trimmed = ollamaModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultOllamaModel : trimmed
    }

    var effectiveOpenAIModel: String {
        let trimmed = openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultOpenAIModel : trimmed
    }

    var effectiveOpenAIBaseURL: String {
        let trimmed = openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultOpenAIBaseURL : trimmed
    }

    var effectiveOpenAIAPIKey: String {
        openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func resetSystemPrompt() {
        systemPrompt = Self.defaultSystemPrompt
    }

    private func save(_ value: String, forKey key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
