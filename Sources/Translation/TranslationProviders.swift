import Foundation

final class TranslationProviders {
    typealias Send = (URLRequest, @escaping (Data?, URLResponse?, Error?) -> Void) -> Void

    private let send: Send
    private let ollamaURL = URL(string: "http://localhost:11434/api/generate")!
    private let openAICompletionsPath = "chat/completions"

    init(send: @escaping Send = { request, completion in
        URLSession.shared.dataTask(with: request) { data, response, error in
            completion(data, response, error)
        }.resume()
    }) {
        self.send = send
    }

    func request(
        _ provider: TranslationSettings.Provider,
        prompt: String,
        completion: @escaping (TranslationResult) -> Void
    ) {
        switch provider {
        case .ollama(let model, let think):
            requestOllamaTranslation(model: model, prompt: prompt, think: think, completion: completion)
        case .openAICompatible(let model, let baseURL, let apiKey, _):
            requestOpenAICompatibleTranslation(model: model, baseURL: baseURL, apiKey: apiKey, prompt: prompt, completion: completion)
        }
    }

    private func requestOllamaTranslation(
        model: String,
        prompt: String,
        think: Bool,
        completion: @escaping (TranslationResult) -> Void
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
            completion(.failure(.encoding))
            return
        }

        send(urlRequest) { [self] data, response, error in
            if let error = error {
                completion(.failure(.transport(error.localizedDescription)))
                return
            }

            guard let data = data else {
                completion(.failure(.noData))
                return
            }

            if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
                let detail = (try? JSONDecoder().decode(OllamaErrorResponse.self, from: data))?.error
                if think, httpResponse.statusCode == 400,
                   detail?.hasSuffix(" does not support thinking") == true {
                    requestOllamaTranslation(model: model, prompt: prompt, think: false, completion: completion)
                    return
                }
                completion(.failure(.ollamaHTTP(status: httpResponse.statusCode, detail: detail)))
                return
            }

            do {
                let response = try JSONDecoder().decode(OllamaResponse.self, from: data)
                completion(.success(response.response))
            } catch {
                completion(.failure(.parsing))
            }
        }
    }

    private func requestOpenAICompatibleTranslation(
        model: String,
        baseURL: String,
        apiKey: String,
        prompt: String,
        completion: @escaping (TranslationResult) -> Void
    ) {
        let endpoint = openAIEndpointURL(from: baseURL)
        let requestBody = OpenAIChatRequest(
            model: model,
            messages: [OpenAIChatMessage(role: "user", content: prompt)],
            temperature: 0.1
        )

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = 60

        if !apiKey.isEmpty {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            urlRequest.httpBody = try JSONEncoder().encode(requestBody)
        } catch {
            completion(.failure(.encoding))
            return
        }

        send(urlRequest) { data, _, error in
            if let error = error {
                completion(.failure(.transport(error.localizedDescription)))
                return
            }

            guard let data = data else {
                completion(.failure(.noData))
                return
            }

            do {
                let response = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
                guard let content = response.choices.first?.message.content,
                      !content.isEmpty else {
                    completion(.failure(.parsing))
                    return
                }
                completion(.success(content))
            } catch {
                completion(.failure(.parsing))
            }
        }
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
}

private struct OllamaRequest: Encodable {
    let model: String
    let prompt: String
    let stream: Bool
    let think: Bool
    let options: OllamaOptions
}

private struct OllamaOptions: Encodable {
    let temperature: Double
}

private struct OllamaResponse: Decodable {
    let response: String
}

private struct OllamaErrorResponse: Decodable {
    let error: String
}

private struct OpenAIChatMessage: Codable {
    let role: String
    let content: String
}

private struct OpenAIChatRequest: Encodable {
    let model: String
    let messages: [OpenAIChatMessage]
    let temperature: Double
}

private struct OpenAIChatChoice: Decodable {
    let message: OpenAIChatMessage
}

private struct OpenAIChatResponse: Decodable {
    let choices: [OpenAIChatChoice]
}
