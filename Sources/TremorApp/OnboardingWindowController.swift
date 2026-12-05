import AppKit
import ServiceManagement
import TremorCore

@MainActor
final class OnboardingWindowController: NSWindowController {
    var onFinish: (() -> Void)?
    var onOpenHeatMap: (() -> Void)?

    private let controller: MonitorController
    private var currentStep: Int = 0
    private var expandedSteps: Set<Int> = []

    // Header
    private let stepTitleLabel = NSTextField(labelWithString: "")
    private let stepCounterLabel = NSTextField(labelWithString: "")
    private let stepDotsStack = NSStackView()

    // Step containers
    private let step1View = NSStackView()
    private let step2View = NSStackView()
    private let step3View = NSStackView()

    // Step 1 controls & drill-down
    private let alertStylePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Launch Tremor at login", target: nil, action: nil)
    private let autoUpdateCheckbox = NSButton(checkboxWithTitle: "Auto-check & install updates quietly when idle", target: nil, action: nil)
    private let step1DrillButton = NSButton(title: "▸ How drop detection & data usage work", target: nil, action: nil)
    private let step1DrillBox = NSTextField(wrappingLabelWithString: "")

    // Step 2 controls & drill-down
    private let liveWiFiStatusLabel = NSTextField(labelWithString: "")
    private let unlockWiFiButton = NSButton(title: "Enable Wi-Fi Name Detection", target: nil, action: nil)
    private let optInHomeCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let step2DrillButton = NSButton(title: "▸ Why does macOS ask for Location?", target: nil, action: nil)
    private let step2DrillBox = NSTextField(wrappingLabelWithString: "")

    // Step 3 drill-down
    private let step3DrillButton = NSButton(title: "▸ How the 14-day Wi-Fi Score is built", target: nil, action: nil)
    private let step3DrillBox = NSTextField(wrappingLabelWithString: "")

    // Footer buttons
    private let skipButton = NSButton(title: "Skip", target: nil, action: nil)
    private let backButton = NSButton(title: "Back", target: nil, action: nil)
    private let nextButton = NSButton(title: "Next", target: nil, action: nil)
    private let openMapButton = NSButton(title: "Open Room Heat Map", target: nil, action: nil)

    init(controller: MonitorController) {
        self.controller = controller
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 510, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Tremor"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()

        super.init(window: window)
        buildUI(in: window)
        refreshLiveState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showAndReset() {
        currentStep = 0
        controller.refreshWiFiState()
        refreshLiveState()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refreshLiveState() {
        let titles = [
            "1. Early Signal Drop Warnings",
            "2. Home Wi-Fi & Privacy",
            "3. Room Heat Tiles & 14-Day Score"
        ]
        stepTitleLabel.stringValue = titles[currentStep]
        stepCounterLabel.stringValue = "Step \(currentStep + 1) of 3"

        for (index, view) in stepDotsStack.arrangedSubviews.enumerated() {
            let active = (index == currentStep)
            view.layer?.backgroundColor = (
                active ? VectorIcons.statusColor(for: .stable) : NSColor.separatorColor.withAlphaComponent(0.45)
            ).cgColor
        }

        step1View.isHidden = (currentStep != 0)
        step2View.isHidden = (currentStep != 1)
        step3View.isHidden = (currentStep != 2)

        // Sync Step 1 preferences
        let settings = controller.settings
        if let idx = AlertStyle.allCases.firstIndex(of: settings.alertStyle) {
            alertStylePopup.selectItem(at: idx)
        }
        launchAtLoginCheckbox.isEnabled = controller.canConfigureLaunchAtLogin
        launchAtLoginCheckbox.state = controller.isLaunchAtLoginEnabled ? .on : .off
        autoUpdateCheckbox.state = settings.autoUpdateEnabled ? .on : .off

        let s1Expanded = expandedSteps.contains(0)
        step1DrillButton.title = (s1Expanded ? "▾ " : "▸ ") + "How drop detection & data usage work"
        step1DrillBox.isHidden = !s1Expanded

        // Sync Step 2 live Wi-Fi & opt-in
        let liveSSID = controller.currentWiFi?.ssid
        let fallbackSSID = liveSSID ?? controller.selectedHeatMapSSID ?? controller.heatMapStore.sortedProfiles.first?.ssid
        if let liveSSID {
            let rssi = controller.currentWiFi?.rssiDbm ?? -50
            liveWiFiStatusLabel.stringValue = "✓ Connected to \(liveSSID) (\(rssi) dBm)"
            liveWiFiStatusLabel.textColor = VectorIcons.statusColor(for: .stable)
            unlockWiFiButton.isHidden = true
        } else if controller.currentWiFi != nil {
            liveWiFiStatusLabel.stringValue = "Wi-Fi active (network name hidden by macOS)"
            liveWiFiStatusLabel.textColor = .secondaryLabelColor
            unlockWiFiButton.isHidden = false
            unlockWiFiButton.isEnabled = controller.canRequestLocationForSSID
            unlockWiFiButton.title = controller.canRequestLocationForSSID
                ? "Enable Wi-Fi Name Detection"
                : "Grant Location in System Settings → Privacy"
        } else {
            liveWiFiStatusLabel.stringValue = "No active Wi-Fi detected right now"
            liveWiFiStatusLabel.textColor = .secondaryLabelColor
            unlockWiFiButton.isHidden = !controller.canRequestLocationForSSID
        }

        if let targetSSID = fallbackSSID {
            optInHomeCheckbox.isHidden = false
            optInHomeCheckbox.title = "Track Room Heat Map & 14-day score for '\(targetSSID)'"
            let opted = controller.heatMapStore.profiles[targetSSID]?.isOptedIn ?? false
            optInHomeCheckbox.state = opted ? .on : .off
            optInHomeCheckbox.identifier = NSUserInterfaceItemIdentifier(targetSSID)
        } else {
            optInHomeCheckbox.isHidden = true
        }

        let s2Expanded = expandedSteps.contains(1)
        step2DrillButton.title = (s2Expanded ? "▾ " : "▸ ") + "Why does macOS ask for Location?"
        step2DrillBox.isHidden = !s2Expanded

        let s3Expanded = expandedSteps.contains(2)
        step3DrillButton.title = (s3Expanded ? "▾ " : "▸ ") + "How the 14-day Wi-Fi Score is built"
        step3DrillBox.isHidden = !s3Expanded

        // Footer buttons
        skipButton.isHidden = (currentStep == 2)
        backButton.isHidden = (currentStep == 0)
        if currentStep == 2 {
            nextButton.title = "Start Monitoring"
            nextButton.keyEquivalent = ""
            openMapButton.isHidden = false
            openMapButton.keyEquivalent = "\r"
        } else {
            nextButton.title = "Next"
            nextButton.keyEquivalent = "\r"
            openMapButton.isHidden = true
            openMapButton.keyEquivalent = ""
        }
    }

    // MARK: - UI Construction

    private func buildUI(in window: NSWindow) {
        let effect = NSVisualEffectView()
        effect.material = .windowBackground
        effect.state = .active
        effect.blendingMode = .behindWindow
        window.contentView = effect

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 14
        root.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: effect.topAnchor, constant: 18),
            root.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -16),
            root.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 20),
            root.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -20)
        ])

        // Header
        stepTitleLabel.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        stepCounterLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        stepCounterLabel.textColor = .secondaryLabelColor

        stepDotsStack.orientation = .horizontal
        stepDotsStack.spacing = 5
        for _ in 0..<3 {
            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.widthAnchor.constraint(equalToConstant: 18).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 6).isActive = true
            stepDotsStack.addArrangedSubview(dot)
        }

        let headerSpacer = NSView()
        headerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let metaStack = NSStackView(views: [stepCounterLabel, stepDotsStack])
        metaStack.orientation = .vertical
        metaStack.alignment = .trailing
        metaStack.spacing = 4

        let headerRow = NSStackView(views: [stepTitleLabel, headerSpacer, metaStack])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.translatesAutoresizingMaskIntoConstraints = false

        buildStep1()
        buildStep2()
        buildStep3()

        let bodySpacer = NSView()
        bodySpacer.setContentHuggingPriority(.defaultLow, for: .vertical)

        // Footer
        skipButton.bezelStyle = .rounded
        skipButton.target = self
        skipButton.action = #selector(handleSkip)

        backButton.bezelStyle = .rounded
        backButton.target = self
        backButton.action = #selector(handleBack)

        nextButton.bezelStyle = .rounded
        nextButton.target = self
        nextButton.action = #selector(handleNextOrFinish)

        openMapButton.bezelStyle = .rounded
        openMapButton.target = self
        openMapButton.action = #selector(handleOpenHeatMap)

        let footerSpacer = NSView()
        footerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let footerRow = NSStackView(views: [skipButton, footerSpacer, backButton, nextButton, openMapButton])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 8
        footerRow.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        root.addArrangedSubview(headerRow)
        root.addArrangedSubview(step1View)
        root.addArrangedSubview(step2View)
        root.addArrangedSubview(step3View)
        root.addArrangedSubview(bodySpacer)
        root.addArrangedSubview(divider)
        root.addArrangedSubview(footerRow)

        NSLayoutConstraint.activate([
            headerRow.widthAnchor.constraint(equalTo: root.widthAnchor),
            step1View.widthAnchor.constraint(equalTo: root.widthAnchor),
            step2View.widthAnchor.constraint(equalTo: root.widthAnchor),
            step3View.widthAnchor.constraint(equalTo: root.widthAnchor),
            divider.widthAnchor.constraint(equalTo: root.widthAnchor),
            footerRow.widthAnchor.constraint(equalTo: root.widthAnchor)
        ])
    }

    private func buildStep1() {
        step1View.orientation = .vertical
        step1View.alignment = .leading
        step1View.spacing = 12

        let intro = NSTextField(wrappingLabelWithString: "Tremor sits quietly in your menu bar and warns you seconds before Wi-Fi stalls or drops — so you never lose a video call or deploy mid-packet.")
        intro.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        intro.textColor = .secondaryLabelColor

        let pillsRow = NSStackView(views: [
            makeStatusPill(title: "Stable", subtitle: "Normal baseline", state: .stable),
            makeStatusPill(title: "Tremor", subtitle: "Rising jitter / lag", state: .tremor),
            makeStatusPill(title: "Drop Imminent", subtitle: "Fading link alert", state: .dropImminent)
        ])
        pillsRow.orientation = .horizontal
        pillsRow.distribution = .fillEqually
        pillsRow.spacing = 8
        pillsRow.translatesAutoresizingMaskIntoConstraints = false

        // Quick Preferences Card
        let prefsCard = makeCardContainer()
        let prefsStack = NSStackView()
        prefsStack.orientation = .vertical
        prefsStack.alignment = .leading
        prefsStack.spacing = 8
        prefsStack.translatesAutoresizingMaskIntoConstraints = false
        prefsCard.addSubview(prefsStack)
        NSLayoutConstraint.activate([
            prefsStack.topAnchor.constraint(equalTo: prefsCard.topAnchor, constant: 10),
            prefsStack.bottomAnchor.constraint(equalTo: prefsCard.bottomAnchor, constant: -10),
            prefsStack.leadingAnchor.constraint(equalTo: prefsCard.leadingAnchor, constant: 12),
            prefsStack.trailingAnchor.constraint(equalTo: prefsCard.trailingAnchor, constant: -12)
        ])

        alertStylePopup.controlSize = .small
        for style in AlertStyle.allCases {
            alertStylePopup.addItem(withTitle: style.displayName)
        }
        alertStylePopup.target = self
        alertStylePopup.action = #selector(handleAlertStyleChanged)

        let alertLabel = NSTextField(labelWithString: "Early Warning Style:")
        alertLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let alertRow = NSStackView(views: [alertLabel, alertStylePopup])
        alertRow.orientation = .horizontal
        alertRow.alignment = .centerY
        alertRow.spacing = 8

        launchAtLoginCheckbox.controlSize = .small
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(handleLaunchAtLoginToggled)

        autoUpdateCheckbox.controlSize = .small
        autoUpdateCheckbox.target = self
        autoUpdateCheckbox.action = #selector(handleAutoUpdateToggled)

        prefsStack.addArrangedSubview(alertRow)
        prefsStack.addArrangedSubview(launchAtLoginCheckbox)
        prefsStack.addArrangedSubview(autoUpdateCheckbox)

        configureDrillButton(step1DrillButton, tag: 0)
        step1DrillBox.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        step1DrillBox.textColor = .secondaryLabelColor
        step1DrillBox.stringValue =
            "• Tiny footprint: sends a 40-byte ping every second (~120 KB/hour, paused automatically when offline or asleep) and zero Speed Tests unless you click Speed Test.\n" +
            "• Stable prediction: single random ping hiccups are filtered out; Tremor alerts only on sustained jitter/latency spikes and waits for calm ticks before marking recovery."

        step1View.addArrangedSubview(intro)
        step1View.addArrangedSubview(pillsRow)
        step1View.addArrangedSubview(prefsCard)
        step1View.addArrangedSubview(step1DrillButton)
        step1View.addArrangedSubview(step1DrillBox)

        NSLayoutConstraint.activate([
            pillsRow.widthAnchor.constraint(equalTo: step1View.widthAnchor),
            prefsCard.widthAnchor.constraint(equalTo: step1View.widthAnchor),
            step1DrillBox.widthAnchor.constraint(equalTo: step1View.widthAnchor)
        ])
    }

    private func buildStep2() {
        step2View.orientation = .vertical
        step2View.alignment = .leading
        step2View.spacing = 12

        let intro = NSTextField(wrappingLabelWithString: "Pick which Wi-Fi networks are your trusted home routers. Mobile hotspots and public Wi-Fi stay excluded by default so your room map stays clean.")
        intro.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        intro.textColor = .secondaryLabelColor

        let card = makeCardContainer()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12)
        ])

        liveWiFiStatusLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        liveWiFiStatusLabel.lineBreakMode = .byTruncatingTail

        unlockWiFiButton.bezelStyle = .rounded
        unlockWiFiButton.controlSize = .small
        unlockWiFiButton.target = self
        unlockWiFiButton.action = #selector(handleUnlockWiFi)

        optInHomeCheckbox.controlSize = .small
        optInHomeCheckbox.target = self
        optInHomeCheckbox.action = #selector(handleToggleHomeOptIn)

        stack.addArrangedSubview(liveWiFiStatusLabel)
        stack.addArrangedSubview(unlockWiFiButton)
        stack.addArrangedSubview(optInHomeCheckbox)

        configureDrillButton(step2DrillButton, tag: 1)
        step2DrillBox.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        step2DrillBox.textColor = .secondaryLabelColor
        step2DrillBox.stringValue =
            "• Apple's privacy rule on macOS Sonoma/Sequoia hides your current Wi-Fi network name (SSID) unless an app is granted Location permission.\n" +
            "• Tremor never uploads data anywhere. All room spots, signal history, and settings stay strictly local inside ~/Library/Application Support/Tremor/."

        step2View.addArrangedSubview(intro)
        step2View.addArrangedSubview(card)
        step2View.addArrangedSubview(step2DrillButton)
        step2View.addArrangedSubview(step2DrillBox)

        NSLayoutConstraint.activate([
            card.widthAnchor.constraint(equalTo: step2View.widthAnchor),
            step2DrillBox.widthAnchor.constraint(equalTo: step2View.widthAnchor)
        ])
    }

    private func buildStep3() {
        step3View.orientation = .vertical
        step3View.alignment = .leading
        step3View.spacing = 12

        let intro = NSTextField(wrappingLabelWithString: "Walk into different rooms with your Mac and tap Quick Add chips (Living Room, Office, Bedroom) to build heat-colored tiles and an evolving 14-day Wi-Fi Score.")
        intro.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        intro.textColor = .secondaryLabelColor

        let sampleTilesRow = NSStackView(views: [
            makeMiniRoomTile(name: "Living Room", grade: "A+", metric: "-46 dBm · 14 ms", state: .stable),
            makeMiniRoomTile(name: "Office", grade: "A-", metric: "-55 dBm · 21 ms", state: .stable),
            makeMiniRoomTile(name: "Bedroom", grade: "C+", metric: "-74 dBm · 64 ms", state: .tremor)
        ])
        sampleTilesRow.orientation = .horizontal
        sampleTilesRow.distribution = .fillEqually
        sampleTilesRow.spacing = 8
        sampleTilesRow.translatesAutoresizingMaskIntoConstraints = false

        let tipLabel = NSTextField(wrappingLabelWithString: "Once a room reaches 6+ samples, Tremor alerts you automatically if signal or speed drops unusually far below that room's 14-day median.")
        tipLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        tipLabel.textColor = .secondaryLabelColor

        configureDrillButton(step3DrillButton, tag: 2)
        step3DrillBox.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        step3DrillBox.textColor = .secondaryLabelColor
        step3DrillBox.stringValue =
            "• 4 Pillars: Coverage (30% across rooms), Stability (30% from hourly live health), Signal (20% RSSI dBm), Speed & Latency (20%).\n" +
            "• Maturation: Confidence grows from New → Learning → Reliable → Established over 7–14 days across rooms, and shows right on the Room Map button in your popover."

        step3View.addArrangedSubview(intro)
        step3View.addArrangedSubview(sampleTilesRow)
        step3View.addArrangedSubview(tipLabel)
        step3View.addArrangedSubview(step3DrillButton)
        step3View.addArrangedSubview(step3DrillBox)

        NSLayoutConstraint.activate([
            sampleTilesRow.widthAnchor.constraint(equalTo: step3View.widthAnchor),
            step3DrillBox.widthAnchor.constraint(equalTo: step3View.widthAnchor)
        ])
    }

    // MARK: - Component Factories

    private func makeCardContainer() -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 8
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.45).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        return card
    }

    private func makeStatusPill(title: String, subtitle: String, state: SignalState) -> NSView {
        let accent = VectorIcons.statusColor(for: state)
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 8
        box.layer?.borderWidth = 1
        box.layer?.borderColor = accent.withAlphaComponent(0.45).cgColor
        box.layer?.backgroundColor = accent.withAlphaComponent(0.12).cgColor

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
        titleLbl.textColor = accent

        let subLbl = NSTextField(labelWithString: subtitle)
        subLbl.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        subLbl.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [titleLbl, subLbl])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10)
        ])
        return box
    }

    private func makeMiniRoomTile(name: String, grade: String, metric: String, state: SignalState) -> NSView {
        let accent = VectorIcons.statusColor(for: state)
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 8
        box.layer?.borderWidth = 1
        box.layer?.borderColor = accent.withAlphaComponent(0.40).cgColor
        box.layer?.backgroundColor = accent.withAlphaComponent(0.10).cgColor

        let nameLbl = NSTextField(labelWithString: name)
        nameLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)

        let gradeLbl = NSTextField(labelWithString: grade)
        gradeLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        gradeLbl.textColor = accent

        let top = NSStackView(views: [nameLbl, gradeLbl])
        top.orientation = .horizontal
        top.distribution = .equalSpacing

        let metLbl = NSTextField(labelWithString: metric)
        metLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        metLbl.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [top, metLbl])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return box
    }

    private func configureDrillButton(_ button: NSButton, tag: Int) {
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        button.contentTintColor = .secondaryLabelColor
        button.tag = tag
        button.target = self
        button.action = #selector(handleToggleDrillDown(_:))
    }

    // MARK: - Actions

    @objc private func handleToggleDrillDown(_ sender: NSButton) {
        if expandedSteps.contains(sender.tag) {
            expandedSteps.remove(sender.tag)
        } else {
            expandedSteps.insert(sender.tag)
        }
        refreshLiveState()
    }

    @objc private func handleAlertStyleChanged() {
        let idx = alertStylePopup.indexOfSelectedItem
        guard idx >= 0 && idx < AlertStyle.allCases.count else { return }
        let selected = AlertStyle.allCases[idx]
        controller.updateSettings { $0.alertStyle = selected }
    }

    @objc private func handleLaunchAtLoginToggled() {
        controller.setLaunchAtLogin(launchAtLoginCheckbox.state == .on)
    }

    @objc private func handleAutoUpdateToggled() {
        let enabled = (autoUpdateCheckbox.state == .on)
        controller.updateSettings { $0.autoUpdateEnabled = enabled }
    }

    @objc private func handleUnlockWiFi() {
        controller.requestLocationAndSSIDAccess()
        refreshLiveState()
    }

    @objc private func handleToggleHomeOptIn() {
        guard let ssid = optInHomeCheckbox.identifier?.rawValue else { return }
        controller.setSSIDOptIn(ssid: ssid, enabled: optInHomeCheckbox.state == .on)
        refreshLiveState()
    }

    @objc private func handleSkip() {
        controller.completeOnboarding()
        close()
        onFinish?()
    }

    @objc private func handleBack() {
        currentStep = max(0, currentStep - 1)
        refreshLiveState()
    }

    @objc private func handleNextOrFinish() {
        if currentStep < 2 {
            currentStep += 1
            refreshLiveState()
        } else {
            controller.completeOnboarding()
            close()
            onFinish?()
        }
    }

    @objc private func handleOpenHeatMap() {
        controller.completeOnboarding()
        close()
        onFinish?()
        onOpenHeatMap?()
    }
}
