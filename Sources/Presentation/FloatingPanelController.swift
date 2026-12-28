import AppKit
import Combine
import SwiftUI

final class FloatingPanelController {
    private let monitor: SelectionMonitor
    private let window: NSPanel
    private let hostingView: NSHostingView<FloatingWindowView>
    private var monitorContentObserver: AnyCancellable?

    init(monitor: SelectionMonitor) {
        self.monitor = monitor
        let view = Self.windowView(for: monitor)
        hostingView = NSHostingView(rootView: view)
        hostingView.sizingOptions = []
        window = NSPanel(
            contentRect: NSRect(origin: .zero, size: view.fittingPanelSize()),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        window.contentView = hostingView
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isFloatingPanel = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hasShadow = true
        window.minSize = FloatingPanelGeometry.minimumSize
        window.maxSize = FloatingPanelGeometry.maximumSize
        window.orderOut(nil)

        monitorContentObserver = Publishers.CombineLatest4(
            monitor.$selectedText,
            monitor.$translatedText,
            monitor.$isTranslating,
            monitor.$status
        )
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, _ in
                guard let self, self.window.isVisible else { return }
                self.updateWindow(near: NSEvent.mouseLocation)
            }
    }

    func present(near mouseLocation: NSPoint) {
        updateWindow(near: mouseLocation)
        window.orderFrontRegardless()
    }

    func hide() {
        window.orderOut(nil)
    }

    private func updateWindow(near mouseLocation: NSPoint) {
        let view = Self.windowView(for: monitor)
        if view.content != hostingView.rootView.content {
            let size = view.fittingPanelSize()
            hostingView.rootView = view
            if window.frame.size != size {
                window.setContentSize(size)
            }
        }

        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main else {
            return
        }
        window.setFrameOrigin(FloatingPanelGeometry.origin(for: window.frame.size, near: mouseLocation, in: screen.visibleFrame))
    }

    private static func windowView(for monitor: SelectionMonitor) -> FloatingWindowView {
        FloatingWindowView(content: .init(
            selectedText: monitor.selectedText,
            translatedText: monitor.translatedText,
            isTranslating: monitor.isTranslating,
            status: monitor.status
        ))
    }
}

enum FloatingPanelGeometry {
    static let minimumSize = NSSize(width: 220, height: 72)
    static let maximumSize = NSSize(width: 540, height: 420)

    static func clampedSize(_ size: NSSize) -> NSSize {
        NSSize(
            width: min(max(ceil(size.width), minimumSize.width), maximumSize.width),
            height: min(max(ceil(size.height), minimumSize.height), maximumSize.height)
        )
    }

    static func origin(for size: NSSize, near pointer: NSPoint, in visibleFrame: NSRect) -> NSPoint {
        let offset: CGFloat = 18
        let rightSpace = visibleFrame.maxX - pointer.x - offset
        let leftSpace = pointer.x - visibleFrame.minX - offset
        let aboveSpace = visibleFrame.maxY - pointer.y - offset
        let belowSpace = pointer.y - visibleFrame.minY - offset

        let placeRight = rightSpace >= size.width || rightSpace >= leftSpace
        let placeBelow = belowSpace >= size.height || belowSpace >= aboveSpace
        let x = placeRight ? pointer.x + offset : pointer.x - size.width - offset
        let y = placeBelow ? pointer.y - size.height - offset : pointer.y + offset

        return NSPoint(
            x: clampedOrigin(x, length: size.width, lowerEdge: visibleFrame.minX, upperEdge: visibleFrame.maxX),
            y: clampedOrigin(y, length: size.height, lowerEdge: visibleFrame.minY, upperEdge: visibleFrame.maxY)
        )
    }

    private static func clampedOrigin(_ origin: CGFloat, length: CGFloat, lowerEdge: CGFloat, upperEdge: CGFloat) -> CGFloat {
        // Give up padding before letting a panel that fits extend past the screen edge.
        let padding = min(8, max(0, (upperEdge - lowerEdge - length) / 2))
        return max(lowerEdge + padding, min(origin, upperEdge - length - padding))
    }
}
