import Foundation

final class RightOptionSession {
    enum Key {
        case rightOption, leftOption, other
    }

    enum TimerKind {
        case activation, polling
    }

    struct Capture {
        let pointerLocation: () -> CGPoint
        let isSelectionTrusted: () -> Bool
        let selectedText: () -> String?
        let hasScreenCaptureAccess: () -> Bool
        let hoveredWord: (CGPoint) -> String?
    }

    enum Effect: Equatable {
        case schedule(TimerKind, interval: TimeInterval, tolerance: TimeInterval)
        case cancel(TimerKind)
        case requestSelectionTrust
        case resetSelection
        case showSelectionPermission
        case showScreenCapturePermission
        case showIdle
        case clearTransientContent
        case presentAtPointer
        case hide
        case translate(String)
    }

    private enum Phase {
        case idle, pending, active
    }

    private let capture: Capture
    private let perform: (Effect) -> Void
    private let movementThreshold: CGFloat = 10
    private var phase = Phase.idle
    private var pinnedSelection: String?
    private var lastRequestedText = ""
    private var lastSampledPointer: CGPoint?

    // Apply effects synchronously so their order relative to capture reads is preserved.
    init(capture: Capture, perform: @escaping (Effect) -> Void) {
        self.capture = capture
        self.perform = perform
    }

    func flagsChanged(_ key: Key, optionPressed: Bool) {
        guard optionPressed, key != .leftOption else {
            end()
            return
        }

        guard key == .rightOption, phase == .idle else { return }
        phase = .pending
        perform(.schedule(.activation, interval: 0.05, tolerance: 0.1))
    }

    func timerFired(_ timer: TimerKind) {
        switch (timer, phase) {
        case (.activation, .pending):
            phase = .active
            perform(.requestSelectionTrust)
            perform(.resetSelection)
            perform(.schedule(.polling, interval: 0.18, tolerance: 0.05))
            sample()
        case (.polling, .active):
            sample()
        default:
            break
        }
    }

    // App teardown stops timers without the monitor and panel effects of a release.
    func stop() {
        perform(.cancel(.activation))
        perform(.cancel(.polling))
    }

    private func end() {
        phase = .idle
        stop()
        pinnedSelection = nil
        lastRequestedText = ""
        lastSampledPointer = nil
        perform(.resetSelection)
        perform(.clearTransientContent)
        perform(.hide)
    }

    private func sample() {
        let point = capture.pointerLocation()
        if let lastSampledPointer {
            let dx = point.x - lastSampledPointer.x
            let dy = point.y - lastSampledPointer.y
            guard sqrt((dx * dx) + (dy * dy)) >= movementThreshold else { return }
        }
        lastSampledPointer = point

        // Missing Accessibility should not interrupt a translation already chosen during this hold.
        if !capture.isSelectionTrusted() && lastRequestedText.isEmpty {
            perform(.showSelectionPermission)
        }

        if let selection = pinnedSelection ?? capture.selectedText() {
            pinnedSelection = selection
            present(selection)
            return
        }

        guard capture.hasScreenCaptureAccess() else {
            lastRequestedText = ""
            perform(.showScreenCapturePermission)
            perform(.presentAtPointer)
            return
        }

        guard let word = capture.hoveredWord(point) else {
            lastRequestedText = ""
            perform(.showIdle)
            perform(.hide)
            return
        }

        present(word)
    }

    private func present(_ text: String) {
        perform(.presentAtPointer)
        guard text != lastRequestedText else { return }
        lastRequestedText = text
        perform(.translate(text))
    }
}
