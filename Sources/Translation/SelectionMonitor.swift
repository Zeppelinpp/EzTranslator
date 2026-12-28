import Combine
import Foundation

class SelectionMonitor: ObservableObject {
    @Published var selectedText: String = ""
    @Published var translatedText: String = ""
    @Published var isTranslating: Bool = false
    @Published var status: String = "Hold Option over a word to translate"

    private let idleStatus = "Hold Option over a word to translate"
    private let translator: TranslatorService

    init(translator: TranslatorService = TranslatorService()) {
        self.translator = translator
    }

    func showIdleStatus() {
        if selectedText.isEmpty && translatedText.isEmpty && !isTranslating {
            status = idleStatus
        }
    }

    func showPermissionStatus() {
        translator.retireCurrent()
        showStatus("Enable Screen Recording permission for FloatTranslator")
    }

    func showSelectionPermissionStatus() {
        translator.retireCurrent()
        showStatus("Enable Accessibility permission for selected-text translation")
    }

    func clearTransientContent() {
        translator.retireCurrent()
        showStatus(idleStatus)
    }

    func clearCache() {
        clearCache(keepCurrentContent: false)
    }

    func clearCache(keepCurrentContent: Bool) {
        translator.clearCache()
        if !keepCurrentContent {
            showStatus(idleStatus)
        } else if isTranslating {
            isTranslating = false
            status = idleStatus
        }
    }

    func translateText(_ text: String) {
        translator.translate(text) { [weak self] update in
            self?.showTranslation(update)
        }
    }

    private func showStatus(_ message: String) {
        selectedText = ""
        translatedText = ""
        isTranslating = false
        status = message
    }

    private func showTranslation(_ update: TranslatorService.Update) {
        switch update {
        case .idle:
            showStatus(idleStatus)
        case .translating(let source):
            selectedText = source
            translatedText = ""
            isTranslating = true
            status = "Translating..."
        case .finished(let source, let result):
            selectedText = source
            switch result {
            case .success(let text): translatedText = text
            case .failure(let failure): translatedText = failure.displayText
            }
            isTranslating = false
            status = idleStatus
        }
    }
}
