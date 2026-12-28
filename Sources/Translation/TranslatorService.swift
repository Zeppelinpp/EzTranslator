import Foundation

struct OllamaRequest: Codable {
    let model: String
    let prompt: String
    let stream: Bool
    let think: Bool
    let options: OllamaOptions
}

struct OllamaOptions: Codable {
    let temperature: Double
}

struct OllamaResponse: Codable {
    let response: String
}

struct OllamaErrorResponse: Decodable {
    let error: String
}

struct OpenAIChatMessage: Codable {
    let role: String
    let content: String
}

struct OpenAIChatRequest: Codable {
    let model: String
    let messages: [OpenAIChatMessage]
    let temperature: Double
}

struct OpenAIChatChoice: Codable {
    let message: OpenAIChatMessage
}

struct OpenAIChatResponse: Codable {
    let choices: [OpenAIChatChoice]
}

class TranslatorService {
    static let shared = TranslatorService()

    private enum TranslationRequestResult {
        case success(String)
        case failure(String)
    }

    private let settings = AppSettings.shared
    private let ollamaURL = URL(string: "http://localhost:11434/api/generate")!
    private let openAICompletionsPath = "chat/completions"

    func translate(_ text: String, completion: @escaping (String) -> Void) {
        translate(text, instructions: settings.effectiveTranslationInstructions, isRetry: false, completion: completion)
    }

    func cacheContextKey() -> String {
        let context = [settings.provider.rawValue, settings.effectiveTranslationInstructions]
        switch settings.provider {
        case .ollama:
            return (context + [settings.effectiveOllamaModel, String(settings.ollamaThinkingEnabled)])
                .joined(separator: "|")
        case .openAICompatible:
            return (context + [settings.effectiveOpenAIModel, settings.effectiveOpenAIBaseURL])
                .joined(separator: "|")
        }
    }

    private func translate(_ text: String, instructions: String, isRetry: Bool, completion: @escaping (String) -> Void) {
        let retryInstructions = isRetry
            ? "\n\nTranslate any source text that has an equivalent in the requested language. Leave names or identifiers unchanged when appropriate."
            : ""
        let prompt = "\(instructions)\(retryInstructions)\n\nText:\n\(text)"

        requestTranslation(prompt: prompt) { [weak self] result in
            guard let self else { return }

            switch result {
            case .success(let translatedRaw):
                let translated = translatedRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !isRetry && self.looksLikeEcho(of: text, response: translated) {
                    self.translate(text, instructions: instructions, isRetry: true, completion: completion)
                    return
                }

                DispatchQueue.main.async {
                    completion(translated)
                }
            case .failure(let error):
                DispatchQueue.main.async {
                    completion(error)
                }
            }
        }
    }

    private func requestTranslation(prompt: String, completion: @escaping (TranslationRequestResult) -> Void) {
        switch settings.provider {
        case .ollama:
            requestOllamaTranslation(
                model: settings.effectiveOllamaModel,
                prompt: prompt,
                think: settings.ollamaThinkingEnabled,
                completion: completion
            )
        case .openAICompatible:
            requestOpenAICompatibleTranslation(prompt: prompt, completion: completion)
        }
    }

    private func requestOllamaTranslation(
        model: String,
        prompt: String,
        think: Bool,
        completion: @escaping (TranslationRequestResult) -> Void
    ) {
        let request = OllamaRequest(
            model: model,
            prompt: prompt,
            stream: false,
            think: think,
            options: OllamaOptions(temperature: 0.1)
        )

        var urlRequest = URLRequest(url: ollamaURL)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = 60

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            completion(.failure("Encode error"))
            return
        }

        URLSession.shared.dataTask(with: urlRequest) { [self] data, response, error in
            if let error = error {
                completion(.failure("Error: \(error.localizedDescription)"))
                return
            }

            guard let data = data else {
                completion(.failure("No data"))
                return
            }

            if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
                let detail = (try? JSONDecoder().decode(OllamaErrorResponse.self, from: data))?.error
                if think, httpResponse.statusCode == 400,
                   detail?.hasSuffix(" does not support thinking") == true {
                    requestOllamaTranslation(model: model, prompt: prompt, think: false, completion: completion)
                    return
                }
                completion(.failure("Error: \(detail ?? "Ollama returned HTTP \(httpResponse.statusCode)")"))
                return
            }

            do {
                let response = try JSONDecoder().decode(OllamaResponse.self, from: data)
                completion(.success(response.response))
            } catch {
                completion(.failure("Parse error"))
            }
        }.resume()
    }

    private func requestOpenAICompatibleTranslation(prompt: String, completion: @escaping (TranslationRequestResult) -> Void) {
        let endpoint = openAIEndpointURL(from: settings.effectiveOpenAIBaseURL)
        let requestBody = OpenAIChatRequest(
            model: settings.effectiveOpenAIModel,
            messages: [OpenAIChatMessage(role: "user", content: prompt)],
            temperature: 0.1
        )

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = 60

        let apiKey = settings.effectiveOpenAIAPIKey
        if !apiKey.isEmpty {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            urlRequest.httpBody = try JSONEncoder().encode(requestBody)
        } catch {
            completion(.failure("Encode error"))
            return
        }

        URLSession.shared.dataTask(with: urlRequest) { data, _, error in
            if let error = error {
                completion(.failure("Error: \(error.localizedDescription)"))
                return
            }

            guard let data = data else {
                completion(.failure("No data"))
                return
            }

            do {
                let response = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
                guard let content = response.choices.first?.message.content,
                      !content.isEmpty else {
                    completion(.failure("Parse error"))
                    return
                }
                completion(.success(content))
            } catch {
                completion(.failure("Parse error"))
            }
        }.resume()
    }

    private func openAIEndpointURL(from baseURLString: String) -> URL {
        let fallback = URL(string: "\(AppSettings.defaultOpenAIBaseURL)/\(openAICompletionsPath)")!
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = URL(string: trimmed), !trimmed.isEmpty else {
            return fallback
        }

        let path = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix(openAICompletionsPath) {
            return baseURL
        }

        return baseURL
            .appendingPathComponent("chat")
            .appendingPathComponent("completions")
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
