import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = SelectionMonitor()
    private let appSettings = AppSettings.shared
    private let hoverTextService = HoverTextService()
    private let selectedTextService = SelectedTextService()
    private let permissions = PermissionStatus()

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var permissionRefreshTimer: Timer?
    private var localMonitor: Any?
    private var globalFlagsMonitor: Any?

    private lazy var floatingPanel = FloatingPanelController(monitor: monitor)
    private lazy var rightOption = RightOptionController(
        monitor: monitor,
        hoverTextService: hoverTextService,
        selectedTextService: selectedTextService,
        present: { [weak self] location in self?.floatingPanel.present(near: location) },
        hide: { [weak self] in self?.floatingPanel.hide() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        _ = floatingPanel
        setupStatusItem()

        NSApp.setActivationPolicy(.accessory)

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }

            if event.type == .flagsChanged {
                self.rightOption.handleFlagsChanged(event)
                return event
            }

            if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "q" {
                NSApp.terminate(nil)
                return nil
            }

            return event
        }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.rightOption.handleFlagsChanged(event)
        }
    }

    private func setupStatusItem() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = statusItem

        if let button = statusItem.button {
            button.image = loadStatusBarIcon()
            button.image?.isTemplate = true
            button.toolTip = "FloatTranslator"
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Hold Option to Translate", action: nil, keyEquivalent: ""))
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings...",
            action: #selector(openSettingsWindow),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit FloatTranslator",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func loadStatusBarIcon() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "StatusBarIconTemplate", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(systemSymbolName: "globe", accessibilityDescription: "FloatTranslator")
        }
        image.size = NSSize(width: 20, height: 18)
        image.accessibilityDescription = "FloatTranslator"
        return image
    }

    private func setupMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        let settingsItem = NSMenuItem(
            title: "Settings...",
            action: #selector(openSettingsWindow),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit FloatTranslator",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenu.addItem(quitItem)

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)

        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }

    @objc
    private func openSettingsWindow() {
        if settingsWindow == nil {
            let content = SettingsView(
                settings: appSettings,
                permissions: permissions,
                onClearCache: { [weak self] in
                    self?.monitor.clearCache(keepCurrentContent: true)
                },
                onRequestScreenRecordingPermission: { [weak self] in
                    self?.requestScreenRecordingPermission()
                },
                onOpenScreenRecordingSettings: { [weak self] in
                    self?.openPrivacySettings("Privacy_ScreenCapture")
                },
                onOpenAccessibilitySettings: { [weak self] in
                    self?.openPrivacySettings("Privacy_Accessibility")
                }
            )

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )

            window.title = "Settings"
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.center()
            window.contentView = NSHostingView(rootView: content)
            settingsWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshPermissionStatus()
        guard permissionRefreshTimer == nil else { return }

        // System Settings can change access while our Settings window is in the background.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshPermissionStatus()
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        permissionRefreshTimer = timer
    }

    func windowWillClose(_ notification: Notification) {
        permissionRefreshTimer?.invalidate()
        permissionRefreshTimer = nil
    }

    private func refreshPermissionStatus() {
        permissions.update(
            screenRecording: hoverTextService.hasScreenCaptureAccess(),
            accessibility: selectedTextService.isTrusted()
        )
    }

    private func openPrivacySettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func requestScreenRecordingPermission() {
        _ = hoverTextService.requestScreenCaptureAccessIfNeeded()
        refreshPermissionStatus()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        rightOption.stop()
        permissionRefreshTimer?.invalidate()

        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }

        if let globalFlagsMonitor {
            NSEvent.removeMonitor(globalFlagsMonitor)
        }
    }
}
