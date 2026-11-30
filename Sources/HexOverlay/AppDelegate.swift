import AppKit
import Carbon.HIToolbox
import HexOverlayCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let coordinator = Coordinator()
    private var panel: OverlayPanel?
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var hotKeys: [HotKey] = []
    private var runTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var updater: UpdateController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        let panel = OverlayPanel(coordinator: coordinator, openSettings: { [weak self] in self?.showSettings() }) {
            [coordinator] position in coordinator.update { $0.position = position }
        }
        self.panel = panel
        if coordinator.config.setupComplete && FileManager.default.isExecutableFile(atPath: coordinator.config.hexPath) {
            panel.orderFrontRegardless()
        } else {
            showSetup()
        }
        coordinator.configDidChange = { [weak panel] config in panel?.apply(config) }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.setAccessibilityLabel("Hex Overlay")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        showListening()

        hotKeys = [
            HotKey(keyCode: kVK_Space, modifiers: controlKey | optionKey) { [coordinator] in coordinator.ask(.suggest) },
            HotKey(keyCode: kVK_ANSI_O, modifiers: controlKey | optionKey) { [weak self] in self?.toggleOverlay() },
        ]
        runTask = Task { await coordinator.run() }
        updateTask = Task { await checkForUpdatesDaily() }
    }

    /// Checks once a day, quietly, so a new version shows up without asking. A build without a Developer ID
    /// signature can't install updates, and an update window mid-call would get in the way, so those skip it.
    private func checkForUpdatesDaily() async {
        let signed = (try? CodeSignatureVerifier.signingInfo(for: Bundle.main.bundleURL).teamIdentifier) != nil
        guard signed else { return }
        try? await Task.sleep(for: .seconds(30))
        while !Task.isCancelled {
            if updater == nil, setupWindow == nil, coordinator.meeting == nil { startUpdateCheck(quietly: true) }
            try? await Task.sleep(for: .seconds(24 * 60 * 60))
        }
    }

    @objc private func checkForUpdates() {
        if let updater { return updater.bringToFront() }
        startUpdateCheck(quietly: false)
    }

    private func startUpdateCheck(quietly: Bool) {
        let controller = UpdateController(
            openURL: { NSWorkspace.shared.open($0) },
            onFinish: { [weak self] in self?.updater = nil }
        )
        updater = controller
        controller.checkForUpdates(quietly: quietly)
    }

    /// Fills the menu bar glyph while Hex is recording a meeting.
    private func showListening() {
        let listening = withObservationTracking { coordinator.meeting != nil } onChange: { [weak self] in
            Task { @MainActor in self?.showListening() }
        }
        statusItem?.button?.image = listening ? StatusIcon.listening : StatusIcon.idle
    }

    func applicationWillTerminate(_ notification: Notification) {
        runTask?.cancel()
        updateTask?.cancel()
        coordinator.shutdown()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let visible = panel?.isVisible ?? false
        let toggle = menu.addItem(withTitle: visible ? "Hide Overlay" : "Show Overlay", action: #selector(toggleOverlay), keyEquivalent: "o")
        toggle.keyEquivalentModifierMask = [.control, .option]
        let suggest = menu.addItem(withTitle: "Suggest Now", action: #selector(suggestNow), keyEquivalent: " ")
        suggest.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Hex Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    }

    @objc private func toggleOverlay() {
        guard let panel else { return }
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    @objc private func suggestNow() {
        coordinator.ask(.suggest)
    }

    @objc private func showSettings() {
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func showSetup() {
        let window = NSWindow()
        window.contentViewController = NSHostingController(rootView: SetupView(coordinator: coordinator) { [weak self] in self?.finishSetup() })
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.title = "Set Up Hex Overlay"
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width: 560, height: 600))
        window.isReleasedWhenClosed = false
        window.center()
        setupWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func finishSetup() {
        coordinator.update { $0.setupComplete = true }
        setupWindow?.close()
        setupWindow = nil
        panel?.orderFrontRegardless()
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow()
        let host = NSHostingController(rootView: SettingsView(coordinator: coordinator) { [weak window] in window?.title = $0 })
        host.sceneBridgingOptions = [.toolbars]
        window.contentViewController = host
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 820, height: 600))
        window.contentMinSize = NSSize(width: 680, height: 420)
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    /// Menu bar apps have no menu bar, but its key equivalents still route ⌘C, ⌘V and ⌘W while Settings is open.
    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: "Quit Hex Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "Hex Overlay", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return main
    }
}
