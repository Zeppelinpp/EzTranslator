import AppKit

final class RightOptionController {
    private let monitor: SelectionMonitor
    private let hoverTextService: HoverTextService
    private let selectedTextService: SelectedTextService
    private let present: (NSPoint) -> Void
    private let hide: () -> Void

    private var hoverTimer: Timer?
    private var activationTimer: Timer?
    private var isRightOptionPressed = false
    private var isHoverTranslationActive = false
    private var activeSelectedText: String?
    private var lastHoveredWord: String = ""
    private var lastSampledMouseLocation: CGPoint?
    private let hoverMovementThreshold: CGFloat = 10
    private let activationDelay: TimeInterval = 0.05

    init(
        monitor: SelectionMonitor,
        hoverTextService: HoverTextService,
        selectedTextService: SelectedTextService,
        present: @escaping (NSPoint) -> Void,
        hide: @escaping () -> Void
    ) {
        self.monitor = monitor
        self.hoverTextService = hoverTextService
        self.selectedTextService = selectedTextService
        self.present = present
        self.hide = hide
    }

    func stop() {
        activationTimer?.invalidate()
        hoverTimer?.invalidate()
    }

    func handleFlagsChanged(_ event: NSEvent) {
        let isRightOptionEvent = event.keyCode == 61
        let isLeftOptionEvent = event.keyCode == 58
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let optionPressed = flags.contains(.option)

        if isLeftOptionEvent && optionPressed {
            cancelHoverTranslation()
            return
        }

        guard isRightOptionEvent else {
            if !optionPressed {
                cancelHoverTranslation()
            }
            return
        }

        if optionPressed {
            guard !isRightOptionPressed else { return }
            isRightOptionPressed = true
            scheduleHoverTranslationActivation()
        } else {
            cancelHoverTranslation()
        }
    }

    private func scheduleHoverTranslationActivation() {
        activationTimer?.invalidate()
        activationTimer = Timer.scheduledTimer(withTimeInterval: activationDelay, repeats: false) { [weak self] _ in
            guard let self, self.isRightOptionPressed else { return }
            self.beginHoverTranslation()
        }
        activationTimer?.tolerance = 0.1
    }

    private func beginHoverTranslation() {
        guard !isHoverTranslationActive else { return }

        isHoverTranslationActive = true
        activeSelectedText = nil
        _ = selectedTextService.requestTrustIfNeeded()
        selectedTextService.reset()
        hoverTimer?.invalidate()
        lastSampledMouseLocation = nil
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            self?.updateHoveredWordIfNeeded()
        }
        hoverTimer?.tolerance = 0.05
        updateHoveredWord()
    }

    private func cancelHoverTranslation() {
        activationTimer?.invalidate()
        activationTimer = nil
        isRightOptionPressed = false
        endHoverTranslation()
    }

    private func endHoverTranslation() {
        isHoverTranslationActive = false
        hoverTimer?.invalidate()
        hoverTimer = nil
        activeSelectedText = nil
        lastHoveredWord = ""
        lastSampledMouseLocation = nil
        selectedTextService.reset()
        monitor.clearTransientContent()
        hide()
    }

    private func updateHoveredWordIfNeeded() {
        let cursorPoint = CGEvent(source: nil)?.location ?? .zero

        guard shouldResample(for: cursorPoint) else { return }
        lastSampledMouseLocation = cursorPoint
        updateHoveredWord(at: cursorPoint)
    }

    private func updateHoveredWord() {
        let cursorPoint = CGEvent(source: nil)?.location ?? .zero
        lastSampledMouseLocation = cursorPoint
        updateHoveredWord(at: cursorPoint)
    }

    private func updateHoveredWord(at cursorPoint: CGPoint) {
        if !selectedTextService.isTrusted() {
            monitor.showSelectionPermissionStatus()
        }

        if let activeSelectedText {
            present(NSEvent.mouseLocation)

            guard activeSelectedText != lastHoveredWord else { return }
            lastHoveredWord = activeSelectedText
            monitor.translateText(activeSelectedText)
            return
        }

        if let selectedText = selectedTextService.selectedText() {
            activeSelectedText = selectedText
            present(NSEvent.mouseLocation)

            guard selectedText != lastHoveredWord else { return }
            lastHoveredWord = selectedText
            monitor.translateText(selectedText)
            return
        }

        guard hoverTextService.hasScreenCaptureAccess() else {
            monitor.showPermissionStatus()
            present(NSEvent.mouseLocation)
            return
        }

        let hoveredWord = hoverTextService.hoveredWordUsingOCR(at: cursorPoint)

        guard let hoveredWord else {
            lastHoveredWord = ""
            monitor.showIdleStatus()
            hide()
            return
        }

        present(NSEvent.mouseLocation)

        guard hoveredWord != lastHoveredWord else { return }
        lastHoveredWord = hoveredWord
        monitor.translateText(hoveredWord)
    }

    private func shouldResample(for cursorPoint: CGPoint) -> Bool {
        guard let lastSampledMouseLocation else { return true }

        let dx = cursorPoint.x - lastSampledMouseLocation.x
        let dy = cursorPoint.y - lastSampledMouseLocation.y
        return sqrt((dx * dx) + (dy * dy)) >= hoverMovementThreshold
    }
}
