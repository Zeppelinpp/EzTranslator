import AppKit

final class RightOptionController {
    private let monitor: SelectionMonitor
    private let hoverTextService: HoverTextService
    private let selectedTextService: SelectedTextService
    private let present: (NSPoint) -> Void
    private let hide: () -> Void

    private var timers: [RightOptionSession.TimerKind: Timer] = [:]
    private lazy var session = RightOptionSession(
        capture: .init(
            pointerLocation: { CGEvent(source: nil)?.location ?? .zero },
            isSelectionTrusted: selectedTextService.isTrusted,
            selectedText: selectedTextService.selectedText,
            hasScreenCaptureAccess: hoverTextService.hasScreenCaptureAccess,
            hoveredWord: hoverTextService.hoveredWordUsingOCR
        ),
        perform: { [weak self] in self?.perform($0) }
    )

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
        session.stop()
    }

    func handleFlagsChanged(_ event: NSEvent) {
        let key: RightOptionSession.Key
        switch event.keyCode {
        case 61: key = .rightOption
        case 58: key = .leftOption
        default: key = .other
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        session.flagsChanged(key, optionPressed: flags.contains(.option))
    }

    private func perform(_ effect: RightOptionSession.Effect) {
        switch effect {
        case let .schedule(kind, interval, tolerance):
            timers[kind]?.invalidate()
            let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: kind == .polling) { [weak self] _ in
                self?.session.timerFired(kind)
            }
            timer.tolerance = tolerance
            timers[kind] = timer
        case let .cancel(kind):
            timers.removeValue(forKey: kind)?.invalidate()
        case .requestSelectionTrust:
            _ = selectedTextService.requestTrustIfNeeded()
        case .resetSelection:
            selectedTextService.reset()
        case .showSelectionPermission:
            monitor.showSelectionPermissionStatus()
        case .showScreenCapturePermission:
            monitor.showPermissionStatus()
        case .showIdle:
            monitor.showIdleStatus()
        case .clearTransientContent:
            monitor.clearTransientContent()
        case .presentAtPointer:
            present(NSEvent.mouseLocation)
        case .hide:
            hide()
        case let .translate(text):
            monitor.translateText(text)
        }
    }
}
