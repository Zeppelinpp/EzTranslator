import Foundation

struct TranslationSettings {
    enum Provider {
        case ollama(model: String, think: Bool)
        case openAICompatible(model: String, baseURL: String, apiKey: String, credentialRevision: UUID)
    }

    let instructions: String
    let provider: Provider

    static func current() -> Self {
        let settings = AppSettings.shared
        let provider: Provider
        switch settings.provider {
        case .ollama:
            provider = .ollama(model: settings.effectiveOllamaModel, think: settings.ollamaThinkingEnabled)
        case .openAICompatible:
            provider = .openAICompatible(
                model: settings.effectiveOpenAIModel,
                baseURL: settings.effectiveOpenAIBaseURL,
                apiKey: settings.effectiveOpenAIAPIKey,
                credentialRevision: settings.openAICredentialRevision
            )
        }
        return Self(instructions: settings.effectiveTranslationInstructions, provider: provider)
    }
}

enum TranslationFailure: Error {
    case encoding
    case transport(String)
    case noData
    case ollamaHTTP(status: Int, detail: String?)
    case parsing

    var displayText: String {
        switch self {
        case .encoding: return "Encode error"
        case .transport(let detail): return "Error: \(detail)"
        case .noData: return "No data"
        case .ollamaHTTP(let status, let detail): return "Error: \(detail ?? "Ollama returned HTTP \(status)")"
        case .parsing: return "Parse error"
        }
    }
}

typealias TranslationResult = Result<String, TranslationFailure>

// The caller starts and retires requests on the main thread; provider callbacks may arrive on any queue.
final class TranslatorService {
    enum Update {
        case idle
        case translating(source: String)
        case finished(source: String, result: TranslationResult)
    }

    typealias ProviderRequest = (TranslationSettings.Provider, String, @escaping (TranslationResult) -> Void) -> Void

    private struct CacheKey: Hashable {
        enum Provider: Hashable {
            case ollama(model: String, think: Bool)
            case openAICompatible(model: String, baseURL: String, credentialRevision: UUID)
        }

        let source: String
        let instructions: String
        let provider: Provider
    }

    private struct Request {
        let source: String
        let settings: TranslationSettings
        let cacheRevision: UUID

        var cacheKey: CacheKey {
            let provider: CacheKey.Provider
            switch settings.provider {
            case .ollama(let model, let think):
                provider = .ollama(model: model, think: think)
            case .openAICompatible(let model, let baseURL, _, let credentialRevision):
                provider = .openAICompatible(model: model, baseURL: baseURL, credentialRevision: credentialRevision)
            }
            return CacheKey(source: source, instructions: settings.instructions, provider: provider)
        }

        func prompt(isRetry: Bool) -> String {
            let retryInstructions = isRetry
                ? "\n\nTranslate any source text that has an equivalent in the requested language. Leave names or identifiers unchanged when appropriate."
                : ""
            return "\(settings.instructions)\(retryInstructions)\n\nText:\n\(source)"
        }
    }

    private let settings: () -> TranslationSettings
    private let requestTranslation: ProviderRequest
    private var currentRequestID: UUID?
    private var cacheRevision = UUID()
    private var cache: [CacheKey: String] = [:]

    init(
        settings: @escaping () -> TranslationSettings = TranslationSettings.current,
        request: @escaping ProviderRequest = TranslationProviders().request
    ) {
        self.settings = settings
        self.requestTranslation = request
    }

    func translate(_ text: String, onUpdate: @escaping (Update) -> Void) {
        retireCurrent()
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            onUpdate(.idle)
            return
        }

        let request = Request(source: source, settings: settings(), cacheRevision: cacheRevision)
        if let cached = cache[request.cacheKey] {
            onUpdate(.finished(source: source, result: .success(cached)))
            return
        }

        let id = UUID()
        currentRequestID = id
        onUpdate(.translating(source: source))
        perform(request, id: id, isRetry: false, onUpdate: onUpdate)
    }

    func retireCurrent() {
        currentRequestID = nil
    }

    // Let the active request finish on screen without putting a pre-clear result back in the cache.
    func clearCache() {
        cacheRevision = UUID()
        cache.removeAll()
    }

    private func perform(_ request: Request, id: UUID, isRetry: Bool, onUpdate: @escaping (Update) -> Void) {
        guard currentRequestID == id else { return }
        requestTranslation(request.settings.provider, request.prompt(isRetry: isRetry)) { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentRequestID == id else { return }

                let outcome = result.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if case .success(let translated) = outcome {
                    let isEcho = self.looksLikeEcho(of: request.source, response: translated)
                    if isEcho && !isRetry {
                        self.perform(request, id: id, isRetry: true, onUpdate: onUpdate)
                        return
                    }
                    if !isEcho && request.cacheRevision == self.cacheRevision {
                        self.cache[request.cacheKey] = translated
                    }
                }
                self.retireCurrent()
                onUpdate(.finished(source: request.source, result: outcome))
            }
        }
    }

    private func looksLikeEcho(of source: String, response: String) -> Bool {
        let normalizedSource = normalizeForComparison(source)
        let normalizedResponse = normalizeForComparison(response)

        guard !normalizedSource.isEmpty, !normalizedResponse.isEmpty else { return false }
        return normalizedSource == normalizedResponse
    }

    private func normalizeForComparison(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "“", with: "")
            .replacingOccurrences(of: "”", with: "")
            .lowercased()
    }
}
