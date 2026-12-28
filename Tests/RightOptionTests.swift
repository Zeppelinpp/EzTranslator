import Foundation

func runRightOptionTests() throws {
    try rightOptionFlagsControlTheHold()
    try rightOptionPollsFromTheLastSample()
    try rightOptionPinsSelection()
    try rightOptionShowsPermissionsInOrder()
    try rightOptionKeepsAnOCRRequestWithoutAccessibility()
}

private func rightOptionFlagsControlTheHold() throws {
    let probe = RightOptionProbe()
    let session = probe.makeSession()

    session.flagsChanged(.leftOption, optionPressed: true)
    try probe.expectCalls(release, "Left Option never starts an activation")

    session.flagsChanged(.rightOption, optionPressed: true)
    session.flagsChanged(.rightOption, optionPressed: true)
    session.flagsChanged(.other, optionPressed: true)
    session.timerFired(.polling)
    try probe.expectCalls(start, "Only the first Right Option flag schedules activation; nothing samples while pending")

    session.flagsChanged(.leftOption, optionPressed: true)
    session.timerFired(.activation)
    session.timerFired(.polling)
    try probe.expectCalls(release, "A Left Option event with aggregate Option still down cancels a pending hold")

    session.flagsChanged(.rightOption, optionPressed: true)
    session.flagsChanged(.other, optionPressed: false)
    try probe.expectCalls(start + release, "A non-Option flags event without Option down also cancels the hold")

    session.flagsChanged(.rightOption, optionPressed: true)
    session.timerFired(.activation)
    try probe.expectCalls(
        start + activation + hoverChecks(at: .zero) + [.effect(.showIdle), .effect(.hide)],
        "A new hold can activate after cancellation"
    )

    session.flagsChanged(.rightOption, optionPressed: true)
    session.flagsChanged(.other, optionPressed: true)
    session.timerFired(.activation)
    try probe.expectCalls([], "Duplicate flags cannot restart an active hold")

    session.flagsChanged(.leftOption, optionPressed: true)
    session.timerFired(.polling)
    try probe.expectCalls(release, "Left or mixed Option cancels polling as well as pending activation")

    session.flagsChanged(.rightOption, optionPressed: false)
    try probe.expectCalls(release, "Release still clears transient UI when the hold has already been cancelled")

    session.flagsChanged(.rightOption, optionPressed: true)
    session.stop()
    try probe.expectCalls(start + timerCancellation, "App teardown invalidates timers without release UI effects")
}

private func rightOptionPollsFromTheLastSample() throws {
    let probe = RightOptionProbe()
    let session = probe.makeSession()
    probe.point = CGPoint(x: 100, y: 200)
    probe.word = "hovered"

    session.flagsChanged(.rightOption, optionPressed: true)
    session.timerFired(.activation)
    try probe.expectCalls(
        start + activation + hoverChecks(at: probe.point) + [.effect(.presentAtPointer), .effect(.translate("hovered"))],
        "Activation schedules polling and samples immediately at the cursor point"
    )

    probe.point = CGPoint(x: 106, y: 207)
    session.timerFired(.polling)
    try probe.expectCalls([.pointer], "A diagonal move below ten points doesn't sample")

    probe.point = CGPoint(x: 106, y: 208)
    session.timerFired(.polling)
    try probe.expectCalls(
        hoverChecks(at: probe.point) + [.effect(.presentAtPointer)],
        "Ten points from the last sample is enough; duplicate OCR text still presents without translating"
    )

    probe.point = CGPoint(x: 116, y: 208)
    probe.word = nil
    session.timerFired(.polling)
    try probe.expectCalls(
        hoverChecks(at: probe.point) + [.effect(.showIdle), .effect(.hide)],
        "An OCR miss shows idle status and hides the panel"
    )

    probe.point = CGPoint(x: 126, y: 208)
    probe.word = "hovered"
    session.timerFired(.polling)
    try probe.expectCalls(
        hoverChecks(at: probe.point) + [.effect(.presentAtPointer), .effect(.translate("hovered"))],
        "An OCR miss clears the deduplication history"
    )
}

private func rightOptionPinsSelection() throws {
    let probe = RightOptionProbe()
    let session = probe.makeSession()
    probe.word = "shared"

    session.flagsChanged(.rightOption, optionPressed: true)
    session.timerFired(.activation)
    try probe.expectCalls(
        start + activation + hoverChecks(at: .zero) + [.effect(.presentAtPointer), .effect(.translate("shared"))],
        "Without selection, the hold starts with OCR"
    )

    probe.point.x = 10
    probe.selection = "shared"
    session.timerFired(.polling)
    try probe.expectCalls(
        [.pointer, .selectionTrust, .selectedText, .effect(.presentAtPointer)],
        "Selection takes precedence over OCR and shares deduplication with it"
    )

    probe.point.x = 20
    probe.selection = "changed"
    probe.screenAccess = false
    probe.selectionTrusted = false
    session.timerFired(.polling)
    try probe.expectCalls(
        [.pointer, .selectionTrust, .effect(.presentAtPointer)],
        "A pinned selection still presents without replacing its translation with a permission message"
    )

    session.flagsChanged(.rightOption, optionPressed: false)
    session.timerFired(.polling)
    try probe.expectCalls(release, "Right Option release stops polling and clears the selection and panel")

    probe.selectionTrusted = true
    probe.selection = "shared"
    session.flagsChanged(.rightOption, optionPressed: true)
    session.timerFired(.activation)
    try probe.expectCalls(
        start + activation + [.pointer, .selectionTrust, .selectedText, .effect(.presentAtPointer), .effect(.translate("shared"))],
        "A fresh hold reads selection at the same spot without screen access and translates the same text again"
    )
}

private func rightOptionShowsPermissionsInOrder() throws {
    let probe = RightOptionProbe()
    let session = probe.makeSession()
    probe.selectionTrusted = false
    probe.screenAccess = false

    session.flagsChanged(.rightOption, optionPressed: true)
    session.timerFired(.activation)
    try probe.expectCalls(start + activation + [
        .pointer, .selectionTrust, .effect(.showSelectionPermission), .selectedText, .screenAccess,
        .effect(.showScreenCapturePermission), .effect(.presentAtPointer)
    ], "Accessibility status precedes the selection attempt; denied screen access presents without OCR")

    probe.point.x = 10
    probe.screenAccess = true
    probe.word = "fallback"
    session.timerFired(.polling)
    try probe.expectCalls([
        .pointer, .selectionTrust, .effect(.showSelectionPermission), .selectedText, .screenAccess,
        .ocr(probe.point), .effect(.presentAtPointer), .effect(.translate("fallback"))
    ], "With screen access, OCR still runs after the Accessibility status and selection attempt")

    probe.point.x = 20
    probe.screenAccess = false
    session.timerFired(.polling)
    try probe.expectCalls([
        .pointer, .selectionTrust, .selectedText, .screenAccess,
        .effect(.showScreenCapturePermission), .effect(.presentAtPointer)
    ], "Denied screen access replaces the current OCR translation with permission guidance")

    probe.point.x = 30
    probe.screenAccess = true
    session.timerFired(.polling)
    try probe.expectCalls([
        .pointer, .selectionTrust, .effect(.showSelectionPermission), .selectedText, .screenAccess,
        .ocr(probe.point), .effect(.presentAtPointer), .effect(.translate("fallback"))
    ], "Restored screen access can translate the same word again")
}

private func rightOptionKeepsAnOCRRequestWithoutAccessibility() throws {
    let settings = TranslationSettings(instructions: "Translate to French", provider: .ollama(model: "test", think: false))
    let monitor = SelectionMonitor(translator: TranslatorService(settings: { settings }, request: { _, _, _ in }))
    var pointer = CGPoint.zero
    let session = RightOptionSession(
        capture: .init(
            pointerLocation: { pointer },
            isSelectionTrusted: { false },
            selectedText: { nil },
            hasScreenCaptureAccess: { true },
            hoveredWord: { _ in "hello" }
        ),
        perform: { effect in
            switch effect {
            case .showSelectionPermission: monitor.showSelectionPermissionStatus()
            case .translate(let text): monitor.translateText(text)
            default: break
            }
        }
    )

    session.flagsChanged(.rightOption, optionPressed: true)
    session.timerFired(.activation)
    try expect(monitor.selectedText == "hello" && monitor.isTranslating, "OCR should start a request without Accessibility")

    pointer.x = 10
    session.timerFired(.polling)
    try expect(monitor.selectedText == "hello" && monitor.isTranslating, "Sampling the same OCR word should leave its request active")

    monitor.clearCache(keepCurrentContent: true)
    pointer.x = 20
    session.timerFired(.polling)
    try expect(monitor.selectedText == "hello" && monitor.isTranslating, "Clearing the cache should not strand an active hold on its current word")
}

private let start: [RightOptionProbe.Call] = [.effect(.schedule(.activation, interval: 0.05, tolerance: 0.1))]
private let activation: [RightOptionProbe.Call] = [
    .effect(.requestSelectionTrust), .effect(.resetSelection), .effect(.schedule(.polling, interval: 0.18, tolerance: 0.05))
]
private let timerCancellation: [RightOptionProbe.Call] = [.effect(.cancel(.activation)), .effect(.cancel(.polling))]
private let release = timerCancellation + [.effect(.resetSelection), .effect(.clearTransientContent), .effect(.hide)]

private func hoverChecks(at point: CGPoint) -> [RightOptionProbe.Call] {
    [.pointer, .selectionTrust, .selectedText, .screenAccess, .ocr(point)]
}

private final class RightOptionProbe {
    enum Call: Equatable {
        case effect(RightOptionSession.Effect)
        case pointer, selectionTrust, selectedText, screenAccess
        case ocr(CGPoint)
    }

    var point = CGPoint.zero
    var selectionTrusted = true
    var selection: String?
    var screenAccess = true
    var word: String?
    private var calls: [Call] = []

    func makeSession() -> RightOptionSession {
        RightOptionSession(
            capture: .init(
                pointerLocation: { self.calls.append(.pointer); return self.point },
                isSelectionTrusted: { self.calls.append(.selectionTrust); return self.selectionTrusted },
                selectedText: { self.calls.append(.selectedText); return self.selection },
                hasScreenCaptureAccess: { self.calls.append(.screenAccess); return self.screenAccess },
                hoveredWord: { self.calls.append(.ocr($0)); return self.word }
            ),
            perform: { self.calls.append(.effect($0)) }
        )
    }

    func expectCalls(_ expected: [Call], _ message: String, file: StaticString = #fileID, line: UInt = #line) throws {
        defer { calls.removeAll() }
        try expect(calls == expected, "\(message): expected \(expected), got \(calls)", file: file, line: line)
    }
}
