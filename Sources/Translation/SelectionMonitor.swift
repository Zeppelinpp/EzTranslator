import Combine
import Foundation

class SelectionMonitor: ObservableObject {
    @Published var selectedText: String = ""
    @Published var translatedText: String = ""
    @Published var isTranslating: Bool = false
    @Published var status: String = "Hold Option over a word to translate"

    private let idleStatus = "Hold Option over a word to translate"
    private var requestID: Int = 0
    private var translationCache: [String: String] = [:]

    func showIdleStatus() {
        if selectedText.isEmpty && translatedText.isEmpty && !isTranslating {
            status = idleStatus
        }
    }

    func showPermissionStatus() {
        selectedText = ""
        translatedText = ""
        isTranslating = false
        status = "Enable Screen Recording permission for FloatTranslator"
    }

    func showSelectionPermissionStatus() {
        selectedText = ""
        translatedText = ""
        isTranslating = false
        status = "Enable Accessibility permission for selected-text translation"
    }

    func clearTransientContent() {
        requestID += 1
        selectedText = ""
        translatedText = ""
        isTranslating = false
        status = idleStatus
    }

    func clearCache() {
        clearCache(keepCurrentContent: false)
    }

    func clearCache(keepCurrentContent: Bool) {
        translationCache.removeAll()
        if !keepCurrentContent {
            clearTransientContent()
        }
    }

    func translateText(_ text: String) {
        let candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            clearTransientContent()
            return
        }

        selectedText = candidate

        let cacheKey = "\(TranslatorService.shared.cacheContextKey())::\(candidate)"

        if let cached = translationCache[cacheKey] {
            translatedText = cached
            isTranslating = false
            status = idleStatus
            return
        }

        requestID += 1
        let currentRequestID = requestID

        translatedText = ""
        isTranslating = true
        status = "Translating..."

        TranslatorService.shared.translate(candidate) { [weak self] result in
            guard let self, self.requestID == currentRequestID else { return }

            self.translatedText = result
            self.isTranslating = false
            self.status = self.idleStatus

            if !result.hasPrefix("Error:") &&
                result != "Parse error" &&
                result != "No data" &&
                result != "Encode error" &&
                result != candidate {
                self.translationCache[cacheKey] = result
            }
        }
    }
}
