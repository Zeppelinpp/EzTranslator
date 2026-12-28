import Combine
import Foundation

struct OllamaLocalModel: Decodable {
    let name: String
    let capabilities: [String]?
}

struct OllamaModelListResponse: Decodable {
    let models: [OllamaLocalModel]
}

enum OllamaDiscoveryState: Equatable {
    case idle
    case loading
    case available
    case empty
    case unavailable(String)
}

final class OllamaModelDiscovery: ObservableObject {
    @Published private(set) var models: [String] = []
    @Published private(set) var state: OllamaDiscoveryState = .idle

    private let modelsURL = URL(string: "http://localhost:11434/api/tags")!
    private var dataTask: URLSessionDataTask?

    func refresh(completion: (([String]) -> Void)? = nil) {
        dataTask?.cancel()
        if state == .idle {
            state = .loading
        }

        var request = URLRequest(url: modelsURL)
        request.timeoutInterval = 3

        dataTask = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }

                if let error = error as? URLError, error.code == .cancelled {
                    return
                }

                if let error {
                    self.models = []
                    self.state = .unavailable(error.localizedDescription)
                    return
                }

                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode),
                      let data else {
                    self.models = []
                    self.state = .unavailable("Ollama returned an unexpected response.")
                    return
                }

                do {
                    let response = try JSONDecoder().decode(OllamaModelListResponse.self, from: data)
                    let translationModels = response.models.filter { model in
                        guard let capabilities = model.capabilities else { return true }
                        return capabilities.contains("completion")
                    }
                    let modelNames = Array(Set(translationModels.map(\.name)))
                        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

                    self.models = modelNames
                    self.state = modelNames.isEmpty ? .empty : .available
                    completion?(modelNames)
                } catch {
                    self.models = []
                    self.state = .unavailable("The local model list could not be read.")
                }
            }
        }
        dataTask?.resume()
    }

    deinit {
        dataTask?.cancel()
    }
}
