import AppKit
import Combine
import SwiftUI

private let floatingWindowMinWidth: CGFloat = 220
private let floatingWindowMaxWidth: CGFloat = 540
private let floatingWindowMinHeight: CGFloat = 72
private let floatingWindowMaxHeight: CGFloat = 420

final class FloatingPanelController {
    private let monitor: SelectionMonitor
    private var window: NSPanel!
    private var monitorContentObserver: AnyCancellable?

    init(monitor: SelectionMonitor) {
        self.monitor = monitor
        setupWindow()
        bindMonitorContentUpdates()
    }

    func hide() {
        window.orderOut(nil)
    }

    private func setupWindow() {
        let contentView = FloatingWindowView(monitor: monitor)

        window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: floatingWindowMinWidth, height: floatingWindowMinHeight),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        window.contentView = NSHostingView(rootView: contentView)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isFloatingPanel = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hasShadow = true
        window.minSize = NSSize(width: floatingWindowMinWidth, height: floatingWindowMinHeight)
        window.maxSize = NSSize(width: floatingWindowMaxWidth, height: floatingWindowMaxHeight)
        window.orderOut(nil)
    }

    private func bindMonitorContentUpdates() {
        monitorContentObserver = Publishers.CombineLatest4(
            monitor.$selectedText,
            monitor.$translatedText,
            monitor.$isTranslating,
            monitor.$status
        )
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, _ in
                guard let self, self.window.isVisible else { return }
                self.resizeWindowToFitContent()
                self.positionWindow(near: NSEvent.mouseLocation)
            }
    }

    func present(near mouseLocation: NSPoint) {
        resizeWindowToFitContent()
        positionWindow(near: mouseLocation)
        window.orderFrontRegardless()
    }

    private func positionWindow(near mouseLocation: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main else {
            return
        }

        let offset: CGFloat = 18
        let padding: CGFloat = 8
        let windowSize = window.frame.size
        let visibleFrame = screen.visibleFrame

        let rightSpace = visibleFrame.maxX - mouseLocation.x - offset
        let leftSpace = mouseLocation.x - visibleFrame.minX - offset
        let aboveSpace = visibleFrame.maxY - mouseLocation.y - offset
        let belowSpace = mouseLocation.y - visibleFrame.minY - offset

        let placeRight = rightSpace >= windowSize.width || rightSpace >= leftSpace
        let placeBelow = belowSpace >= windowSize.height || belowSpace >= aboveSpace

        var originX = placeRight
            ? mouseLocation.x + offset
            : mouseLocation.x - windowSize.width - offset
        var originY = placeBelow
            ? mouseLocation.y - windowSize.height - offset
            : mouseLocation.y + offset

        originX = min(max(originX, visibleFrame.minX + padding), visibleFrame.maxX - windowSize.width - padding)
        originY = min(max(originY, visibleFrame.minY + padding), visibleFrame.maxY - windowSize.height - padding)

        window.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    private func resizeWindowToFitContent() {
        let targetSize = calculateWindowSize()
        if abs(window.frame.width - targetSize.width) < 1 && abs(window.frame.height - targetSize.height) < 1 {
            return
        }
        window.setContentSize(targetSize)
    }

    private func calculateWindowSize() -> NSSize {
        let horizontalPadding: CGFloat = 24
        let verticalPadding: CGFloat = 14
        let sectionSpacing: CGFloat = 8
        let inSectionSpacing: CGFloat = 2
        let dividerHeight: CGFloat = 1
        let progressRowHeight: CGFloat = 16
        let preferredTextWidthCap: CGFloat = 420

        let labelFont = NSFont.systemFont(ofSize: 10, weight: .medium)
        let originalFont = NSFont.systemFont(ofSize: 12)
        let translationFont = NSFont.systemFont(ofSize: 13)
        let statusFont = NSFont.systemFont(ofSize: 12)

        var preferredTextWidth: CGFloat = 0
        if !monitor.selectedText.isEmpty {
            preferredTextWidth = max(preferredTextWidth, singleLineWidth("Original", font: labelFont))
            preferredTextWidth = max(preferredTextWidth, min(singleLineWidth(monitor.selectedText, font: originalFont), preferredTextWidthCap))
        }

        if monitor.isTranslating {
            preferredTextWidth = max(preferredTextWidth, singleLineWidth("Translating...", font: statusFont) + 24)
        } else if !monitor.translatedText.isEmpty {
            preferredTextWidth = max(preferredTextWidth, singleLineWidth("Translation", font: labelFont))
            preferredTextWidth = max(preferredTextWidth, min(singleLineWidth(monitor.translatedText, font: translationFont), preferredTextWidthCap))
        } else {
            preferredTextWidth = max(preferredTextWidth, min(singleLineWidth(monitor.status, font: statusFont), preferredTextWidthCap))
        }

        let targetWidth = min(
            max(preferredTextWidth + horizontalPadding, floatingWindowMinWidth),
            floatingWindowMaxWidth
        )
        let textWrapWidth = max(targetWidth - horizontalPadding, 80)

        var contentHeight = verticalPadding
        if !monitor.selectedText.isEmpty {
            contentHeight += multilineHeight("Original", font: labelFont, width: textWrapWidth)
            contentHeight += inSectionSpacing
            contentHeight += multilineHeight(monitor.selectedText, font: originalFont, width: textWrapWidth)
            contentHeight += sectionSpacing + dividerHeight + sectionSpacing
        }

        if monitor.isTranslating {
            contentHeight += progressRowHeight
        } else if !monitor.translatedText.isEmpty {
            contentHeight += multilineHeight("Translation", font: labelFont, width: textWrapWidth)
            contentHeight += inSectionSpacing
            contentHeight += multilineHeight(monitor.translatedText, font: translationFont, width: textWrapWidth)
        } else {
            contentHeight += multilineHeight(monitor.status, font: statusFont, width: textWrapWidth)
        }

        let targetHeight = min(max(contentHeight, floatingWindowMinHeight), floatingWindowMaxHeight)
        return NSSize(width: targetWidth, height: targetHeight)
    }

    private func singleLineWidth(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func multilineHeight(_ text: String, font: NSFont, width: CGFloat) -> CGFloat {
        guard !text.isEmpty else {
            return ceil(font.ascender - font.descender + font.leading)
        }

        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let rect = attributed.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return ceil(rect.height)
    }
}
