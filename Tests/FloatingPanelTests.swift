import AppKit

func runFloatingPanelTests() throws {
    let app = NSApplication.shared
    try testFloatingPanelGeometrySizeClamps()
    try testFloatingPanelGeometryPlacement()
    try testFloatingWindowViewFitsContent()
    try testFloatingPanelControllerLiveUpdates(app)
}

private func testFloatingPanelGeometrySizeClamps() throws {
    try expect(FloatingPanelGeometry.clampedSize(NSSize(width: 100, height: 30)) == NSSize(width: 220, height: 72),
               "small content should not shrink below the panel minimum")
    try expect(FloatingPanelGeometry.clampedSize(NSSize(width: 800, height: 900)) == NSSize(width: 540, height: 420),
               "large content should not exceed the panel maximum")
    try expect(FloatingPanelGeometry.clampedSize(NSSize(width: 240.5, height: 80.5)) == NSSize(width: 241, height: 81),
               "fractional layout sizes should round up, not clip")
}

private func testFloatingPanelGeometryPlacement() throws {
    let screen = NSRect(x: -1200, y: -800, width: 1000, height: 700)
    let size = NSSize(width: 220, height: 72)
    try expect(FloatingPanelGeometry.origin(for: size, near: NSPoint(x: -700, y: -450), in: screen) == NSPoint(x: -682, y: -540),
               "prefer right and below when there is room at a negative screen origin")
    try expect(FloatingPanelGeometry.origin(for: size, near: NSPoint(x: -202, y: -798), in: screen) == NSPoint(x: -440, y: -780),
               "flip left and above at the bottom-right edge")
    try expect(FloatingPanelGeometry.origin(for: size, near: NSPoint(x: -1198, y: -102), in: screen) == NSPoint(x: -1180, y: -192),
               "stay right and below at the top-left edge")

    let largeSize = NSSize(width: 540, height: 420)
    try expect(FloatingPanelGeometry.origin(for: largeSize, near: NSPoint(x: -700, y: -450), in: screen) == NSPoint(x: -748, y: -792),
               "clamp inside the padded visible frame when neither side fits")

    let narrowScreen = NSRect(x: -223, y: 0, width: 223, height: 100)
    let origin = FloatingPanelGeometry.origin(for: size, near: NSPoint(x: -100, y: 50), in: narrowScreen)
    try expect(narrowScreen.contains(NSRect(origin: origin, size: size)),
               "reduce edge padding if the panel only just fits on the screen")
}

private func testFloatingWindowViewFitsContent() throws {
    func measure(original: String = "", translation: String = "", loading: Bool = false, status: String = "") -> NSSize {
        FloatingWindowView(content: .init(selectedText: original, translatedText: translation, isTranslating: loading, status: status))
            .fittingPanelSize()
    }

    try expect(measure() == NSSize(width: 220, height: 72), "empty content should use the minimum size")
    let permission = measure(status: "Enable Accessibility permission for selected-text translation")
    try expect(permission.width > 220 && permission.height == 72,
               "single-line permission guidance should widen the panel without growing taller")

    let loading = measure(original: "A selection", loading: true)
    try expect(loading.height > permission.height, "the original, divider and progress row should require more height than a status")
    let paragraph = "This is a moderately long line of translated text that should wrap onto the next line. "
    let wrapped = String(repeating: paragraph, count: 5)
    try expect(measure(original: "A selection", translation: wrapped, loading: true, status: wrapped) == loading,
               "progress should be measured instead of any previous result or status")

    let short = measure(original: "A selection", translation: "A translation")
    let multiline = measure(original: "A selection", translation: wrapped)
    try expect(multiline.width > short.width && multiline.height > short.height && multiline.height < 420,
               "measure the wrapped translation at its chosen width, not as a single line")
    try expect(measure(original: "A selection", translation: wrapped, status: wrapped) == multiline,
               "a translation should be measured instead of the status")
    try expect(measure(original: "A selection", translation: String(repeating: paragraph, count: 60)) == NSSize(width: 444, height: 420),
               "long content should use the 420-point text preference plus padding and cap the scrolling viewport")
}

private func testFloatingPanelControllerLiveUpdates(_ app: NSApplication) throws {
    let existingWindows = Set(app.windows.map(ObjectIdentifier.init))
    let monitor = SelectionMonitor()
    let controller = FloatingPanelController(monitor: monitor)
    defer { controller.hide() }
    guard let panel = app.windows.first(where: { !existingWindows.contains(ObjectIdentifier($0)) }) as? NSPanel else {
        throw TestFailure(description: "expected the floating panel controller to create an NSPanel")
    }

    try expect(!panel.isVisible, "the panel should start hidden")
    try expect(panel.styleMask == [.borderless, .nonactivatingPanel] && panel.isFloatingPanel && !panel.isOpaque && panel.backgroundColor == .clear,
               "the floating panel should remain nonactivating, borderless and transparent")

    let screen = NSScreen.screens.first(where: { $0.frame.minX < 0 || $0.frame.minY < 0 }) ?? NSScreen.main
    let pointer = screen.map { NSPoint(x: $0.visibleFrame.midX, y: $0.visibleFrame.midY) } ?? .zero
    controller.present(near: pointer)
    try expect(panel.isVisible && !panel.isKeyWindow, "present should show the panel without making it key")
    if let screen {
        try expect(panel.frame.origin == FloatingPanelGeometry.origin(for: panel.frame.size, near: pointer, in: screen.visibleFrame),
                   "present should use the visible frame of the screen at the supplied pointer")
    }
    let idleSize = panel.frame.size

    monitor.showSelectionPermissionStatus()
    let deadline = Date().addingTimeInterval(1)
    while panel.frame.size == idleSize && Date() < deadline {
        RunLoop.main.run(until: min(deadline, Date().addingTimeInterval(0.01)))
    }
    try expect(panel.isVisible && panel.frame.width > idleSize.width,
               "a visible panel should resize for live monitor updates")

    let lastVisibleFrame = panel.frame
    monitor.showPermissionStatus() // Queue a visible update that will be delivered after hide.
    controller.hide()
    monitor.clearTransientContent()
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    try expect(!panel.isVisible && panel.frame == lastVisibleFrame,
               "queued and new hidden updates should neither reopen nor move the panel")

    controller.present(near: pointer)
    try expect(panel.isVisible && panel.frame.size == idleSize,
               "explicit presentation should fit the latest content after hidden updates")
}
