import AppKit
import TremorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let controller = MonitorController()
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var popoverViewController: PopoverViewController!
    private var heatMapWindowController: HeatMapWindowController?
    private var onboardingWindowController: OnboardingWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeft
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }

        popoverViewController = PopoverViewController(controller: controller)
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = popoverViewController
        popover.delegate = self

        popoverViewController.onLayoutChange = { [weak self] size in
            self?.popover.contentSize = size
        }
        popoverViewController.onOpenHeatMap = { [weak self] in
            self?.menuOpenHeatMap()
        }
        popoverViewController.onOpenOnboarding = { [weak self] in
            self?.showOnboarding(force: true)
        }

        controller.onUpdate = { [weak self] in
            self?.refreshStatusBar()
            if self?.popover.isShown == true {
                self?.popoverViewController.refreshUI()
            }
            if self?.heatMapWindowController?.window?.isVisible == true {
                self?.heatMapWindowController?.refreshUI()
            }
            if self?.onboardingWindowController?.window?.isVisible == true {
                self?.onboardingWindowController?.refreshLiveState()
            }
        }

        refreshStatusBar()
        controller.start()

        if !controller.settings.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.showOnboarding(force: false)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    func popoverWillShow(_ notification: Notification) {
        syncUserInteractionFlag(popoverShown: true)
    }

    func popoverDidClose(_ notification: Notification) {
        syncUserInteractionFlag(popoverShown: false)
    }

    private func syncUserInteractionFlag(popoverShown: Bool? = nil) {
        let pShown = popoverShown ?? popover.isShown
        let hShown = heatMapWindowController?.window?.isVisible ?? false
        let oShown = onboardingWindowController?.window?.isVisible ?? false
        controller.isUserInteracting = pShown || hShown || oShown
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            let menu = buildContextMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
            return
        }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            popoverViewController.refreshUI()
            popover.contentSize = popoverViewController.fittingPopoverSize()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func refreshStatusBar() {
        guard let button = statusItem.button else { return }

        let prediction = controller.prediction
        let mode = controller.settings.menuBarDisplayMode
        let effectiveState: SignalState = controller.isPaused ? .calibrating : prediction.state

        button.image = VectorIcons.menuBarImage(
            samples: controller.samples,
            state: effectiveState,
            mode: mode
        )

        if mode == .iconOnly {
            button.imagePosition = .imageOnly
            button.title = ""
            return
        }

        button.imagePosition = .imageLeft
        let labelText: String
        if controller.isPaused {
            labelText = " Paused"
        } else if let rtt = prediction.currentMs {
            labelText = " \(Int(rtt.rounded()))ms"
        } else if prediction.state == .offline {
            labelText = " Offline"
        } else if prediction.consecutiveTimeouts > 0 {
            labelText = " Drop"
        } else {
            labelText = " --"
        }

        let textColor: NSColor
        if controller.isPaused || effectiveState == .calibrating || effectiveState == .stable {
            textColor = .labelColor
        } else {
            textColor = VectorIcons.statusColor(for: effectiveState)
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: textColor
        ]
        button.attributedTitle = NSAttributedString(string: labelText, attributes: attrs)
        button.toolTip = "Tremor · \(controller.settings.targetHost) · \(prediction.state.displayName)"
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()

        let pauseTitle = controller.isPaused ? "Resume Monitoring" : "Pause Monitoring"
        let pauseItem = NSMenuItem(title: pauseTitle, action: #selector(menuTogglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let simTitle = controller.isSimulatingTunnel ? "Stop Tunnel Demo" : "Simulate Tunnel Drop"
        let simItem = NSMenuItem(title: simTitle, action: #selector(menuSimulateTunnel), keyEquivalent: "")
        simItem.target = self
        menu.addItem(simItem)

        let speedItem = NSMenuItem(title: "Run Speed Test", action: #selector(menuRunSpeedCheck), keyEquivalent: "")
        speedItem.target = self
        menu.addItem(speedItem)

        menu.addItem(.separator())

        let dataTitle = controller.dataUsage.isRunning ? "Stop Data Session" : "Start Data Session"
        let dataToggleItem = NSMenuItem(title: dataTitle, action: #selector(menuToggleDataSession), keyEquivalent: "")
        dataToggleItem.target = self
        menu.addItem(dataToggleItem)

        let dataResetItem = NSMenuItem(title: "Reset Data Session", action: #selector(menuResetDataSession), keyEquivalent: "")
        dataResetItem.target = self
        menu.addItem(dataResetItem)

        menu.addItem(.separator())

        let heatMapItem = NSMenuItem(title: "Open Room Heat Map...", action: #selector(menuOpenHeatMap), keyEquivalent: "m")
        heatMapItem.target = self
        menu.addItem(heatMapItem)

        let guideItem = NSMenuItem(title: "Welcome Guide...", action: #selector(menuOpenOnboarding), keyEquivalent: "")
        guideItem.target = self
        menu.addItem(guideItem)

        let updateItem = NSMenuItem(title: "Check for Updates...", action: #selector(menuCheckForUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Quit Tremor", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func menuTogglePause() {
        controller.togglePause()
    }

    @objc private func menuSimulateTunnel() {
        controller.toggleTunnelSimulation()
    }

    @objc private func menuRunSpeedCheck() {
        controller.runSpeedTest()
    }

    @objc private func menuToggleDataSession() {
        controller.toggleDataSession()
    }

    @objc private func menuResetDataSession() {
        controller.resetDataSession()
    }

    @objc private func menuOpenHeatMap() {
        if popover.isShown {
            popover.performClose(nil)
        }
        if heatMapWindowController == nil {
            let wc = HeatMapWindowController(controller: controller)
            if let win = wc.window {
                NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: win,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        self?.controller.isUserInteracting = self?.popover.isShown ?? false
                    }
                }
            }
            heatMapWindowController = wc
        }
        controller.isUserInteracting = true
        heatMapWindowController?.showWindowAndRefresh()
    }

    @objc private func menuOpenOnboarding() {
        showOnboarding(force: true)
    }

    private func showOnboarding(force: Bool) {
        guard force || !controller.settings.hasCompletedOnboarding else { return }
        if popover.isShown {
            popover.performClose(nil)
        }
        if onboardingWindowController == nil {
            let wc = OnboardingWindowController(controller: controller)
            wc.onFinish = { [weak self] in
                self?.onboardingWindowController = nil
                self?.syncUserInteractionFlag()
            }
            wc.onOpenHeatMap = { [weak self] in
                self?.menuOpenHeatMap()
            }
            if let win = wc.window {
                NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: win,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        self?.onboardingWindowController = nil
                        self?.syncUserInteractionFlag()
                    }
                }
            }
            onboardingWindowController = wc
        }
        controller.isUserInteracting = true
        onboardingWindowController?.showAndReset()
    }

    @objc private func menuCheckForUpdates() {
        controller.checkForUpdatesManual()
        if !popover.isShown, let button = statusItem.button {
            popoverViewController.toggleSettingsDrawer(forceOpen: true)
            popoverViewController.refreshUI()
            popover.contentSize = popoverViewController.fittingPopoverSize()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            popoverViewController.toggleSettingsDrawer(forceOpen: true)
            popoverViewController.refreshUI()
        }
    }

    @objc private func menuOpenSettings() {
        guard let button = statusItem.button else { return }
        popoverViewController.toggleSettingsDrawer(forceOpen: true)
        popoverViewController.refreshUI()
        popover.contentSize = popoverViewController.fittingPopoverSize()
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Tremor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
