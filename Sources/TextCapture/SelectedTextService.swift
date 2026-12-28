import AppKit
import ApplicationServices

class SelectedTextService {
    private let minimumAttemptInterval: TimeInterval = 0.8
    private var lastAttemptAt: Date = .distantPast
    private var cachedSelection: String?
    private let trustedPromptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String

    func reset() {
        lastAttemptAt = .distantPast
        cachedSelection = nil
    }

    func requestTrustIfNeeded() -> Bool {
        let options = [trustedPromptKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    func selectedText() -> String? {
        guard isTrusted() else { return nil }

        let now = Date()
        if now.timeIntervalSince(lastAttemptAt) < minimumAttemptInterval {
            return cachedSelection
        }

        lastAttemptAt = now
        cachedSelection = captureSelectedText()?.trimmingCharacters(in: .whitespacesAndNewlines)
        if cachedSelection?.isEmpty == true {
            cachedSelection = nil
        }
        return cachedSelection
    }

    private func captureSelectedText() -> String? {
        let pasteboard = NSPasteboard.general
        let snapshot = snapshotPasteboard(pasteboard)
        let initialChangeCount = pasteboard.changeCount
        let initialString = pasteboard.string(forType: .string)

        defer {
            restorePasteboard(snapshot, to: pasteboard)
        }

        guard triggerCopyShortcut() else { return nil }

        for _ in 0..<30 {
            Thread.sleep(forTimeInterval: 0.05)

            if let copied = pasteboard.string(forType: .string),
               !copied.isEmpty,
               (pasteboard.changeCount != initialChangeCount || copied != initialString) {
                return copied
            }

            if pasteboard.changeCount != initialChangeCount,
               let copied = pasteboard.string(forType: .string),
               !copied.isEmpty {
                return copied
            }
        }

        return nil
    }

    private func triggerCopyShortcut() -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: false) else {
            return false
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    private func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let clone = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    clone.setData(data, forType: type)
                }
            }
            return clone
        }
    }

    private func restorePasteboard(_ items: [NSPasteboardItem], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if !items.isEmpty {
            pasteboard.writeObjects(items)
        }
    }
}
