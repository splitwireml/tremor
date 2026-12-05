import AppKit
import TremorCore

@MainActor
final class PopoverViewController: NSViewController, NSTextFieldDelegate {
    private let controller: MonitorController
    var onLayoutChange: ((CGSize) -> Void)?

    private let popoverWidth: CGFloat = 338
    private var settingsExpanded = false

    // Header
    private let headerIconView = NSImageView()
    private let hostSubtitleLabel = NSTextField(labelWithString: "")
    private let statePillContainer = NSView()
    private let statePillLabel = NSTextField(labelWithString: "Calibrating")
    private let pauseButton = NSButton(title: "", target: nil, action: nil)

    // Visual instruments
    private let seismographView = SeismographView()
    private let riskMeterView = RiskMeterView()

    // 4-cell telemetry strip
    private let currentValueLabel = NSTextField(labelWithString: "--")
    private let currentSubLabel = NSTextField(labelWithString: "live")
    private let baselineValueLabel = NSTextField(labelWithString: "--")
    private let baselineDeltaLabel = NSTextField(labelWithString: "Δ --")
    private let jitterValueLabel = NSTextField(labelWithString: "--")
    private let lossValueLabel = NSTextField(labelWithString: "0%")

    // Actions
    private let speedButton = NSButton(title: "Speed Check", target: nil, action: nil)
    private let simulateButton = NSButton(title: "Simulate Tunnel", target: nil, action: nil)

    // Collapsible preferences drawer
    private let settingsDrawer = NSStackView()
    private let targetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let customHostRow = NSStackView()
    private let customHostField = NSTextField()
    private let probeModeControl = NSSegmentedControl(labels: ["Auto", "ICMP", "TCP"], trackingMode: .selectOne, target: nil, action: nil)
    private let intervalControl = NSSegmentedControl(labels: ["0.5s", "1.0s", "2.0s"], trackingMode: .selectOne, target: nil, action: nil)
    private let sensitivityControl = NSSegmentedControl(labels: ["Sensitive", "Balanced", "Relaxed"], trackingMode: .selectOne, target: nil, action: nil)
    private let menuBarStylePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let alertStylePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let soundCheckbox = NSButton(checkboxWithTitle: "Sound", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Launch at Login", target: nil, action: nil)
    private let testAlertButton = NSButton(title: "Test Alert", target: nil, action: nil)

    // Footer
    private let footerMetaLabel = NSTextField(labelWithString: "")
    private let settingsToggleButton = NSButton(title: "Settings", target: nil, action: nil)
    private let quitButton = NSButton(title: "Quit", target: nil, action: nil)

    private var mainStack: NSStackView!

    init(controller: MonitorController) {
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        self.view = effect

        buildUI(inside: effect)
        refreshUI()
    }

    func fittingPopoverSize() -> CGSize {
        view.layoutSubtreeIfNeeded()
        let height = mainStack.fittingSize.height + 28
        return CGSize(width: popoverWidth, height: height)
    }

    func toggleSettingsDrawer(forceOpen: Bool = false) {
        settingsExpanded = forceOpen ? true : !settingsExpanded
        settingsDrawer.isHidden = !settingsExpanded
        settingsToggleButton.title = settingsExpanded ? "Hide Settings" : "Settings"
        onLayoutChange?(fittingPopoverSize())
    }

    func refreshUI() {
        let pred = controller.prediction
        let settings = controller.settings

        // Header
        headerIconView.image = VectorIcons.headerMarkImage(for: pred.state)
        hostSubtitleLabel.stringValue = controller.isSimulatingTunnel
            ? "Metro Demo (\(controller.simulationStep)/\(TunnelSimulator.sequenceRttsMs.count))"
            : settings.targetHost

        if controller.isPaused {
            statePillLabel.stringValue = "Paused"
            statePillLabel.textColor = .secondaryLabelColor
            statePillContainer.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        } else if controller.isSimulatingTunnel && pred.state == .calibrating {
            statePillLabel.stringValue = "Demo"
            statePillLabel.textColor = VectorIcons.statusColor(for: .stable)
            statePillContainer.layer?.backgroundColor = VectorIcons.badgeBackgroundColor(for: .stable).cgColor
        } else {
            statePillLabel.stringValue = pred.state.displayName
            let stateColor = VectorIcons.statusColor(for: pred.state)
            statePillLabel.textColor = pred.state == .calibrating ? .secondaryLabelColor : stateColor
            statePillContainer.layer?.backgroundColor = VectorIcons.badgeBackgroundColor(for: pred.state).cgColor
        }

        let pauseSymbol = controller.isPaused ? "play.fill" : "pause.fill"
        pauseButton.image = NSImage(systemSymbolName: pauseSymbol, accessibilityDescription: controller.isPaused ? "Resume" : "Pause")
        pauseButton.toolTip = controller.isPaused ? "Resume monitoring" : "Pause monitoring"

        // Instruments
        seismographView.update(samples: controller.samples, prediction: pred)
        riskMeterView.update(prediction: pred)

        // Telemetry cards
        if let cur = pred.currentMs {
            currentValueLabel.stringValue = "\(Int(cur.rounded())) ms"
            currentValueLabel.textColor = VectorIcons.statusColor(for: pred.state == .calibrating ? .stable : pred.state)
            currentSubLabel.stringValue = controller.activeMethod.displayName
        } else if pred.state == .offline {
            currentValueLabel.stringValue = "Lost"
            currentValueLabel.textColor = VectorIcons.statusColor(for: .offline)
            currentSubLabel.stringValue = "timeout"
        } else if pred.consecutiveTimeouts > 0 {
            currentValueLabel.stringValue = "Drop"
            currentValueLabel.textColor = VectorIcons.statusColor(for: .dropImminent)
            currentSubLabel.stringValue = "\(pred.consecutiveTimeouts) missed"
        } else {
            currentValueLabel.stringValue = "--"
            currentValueLabel.textColor = .labelColor
            currentSubLabel.stringValue = "waiting"
        }

        if let base = pred.baselineMs {
            baselineValueLabel.stringValue = "\(Int(base.rounded())) ms"
        } else {
            baselineValueLabel.stringValue = "--"
        }

        if let delta = pred.deltaMs {
            let rounded = Int(delta.rounded())
            let sign = rounded >= 0 ? "+" : ""
            baselineDeltaLabel.stringValue = "Δ \(sign)\(rounded) ms"
            baselineDeltaLabel.textColor = rounded >= 25
                ? VectorIcons.statusColor(for: .tremor)
                : .secondaryLabelColor
        } else {
            baselineDeltaLabel.stringValue = "Δ --"
            baselineDeltaLabel.textColor = .secondaryLabelColor
        }

        jitterValueLabel.stringValue = "\(Int(pred.jitterMs.rounded())) ms"
        lossValueLabel.stringValue = "\(Int(pred.lossPercent.rounded()))%"
        lossValueLabel.textColor = pred.lossPercent >= 10
            ? VectorIcons.statusColor(for: .dropImminent)
            : .labelColor

        // Action row
        switch controller.speedTestState {
        case .idle:
            speedButton.title = "Speed Check"
            speedButton.toolTip = "Run a quick 3 MB download speed check"
        case .running:
            speedButton.title = "Testing..."
            speedButton.toolTip = "Click to cancel speed check"
        case .completed(let result):
            let formatted = result.downloadMbps >= 100
                ? String(format: "%.0f", result.downloadMbps)
                : String(format: "%.1f", result.downloadMbps)
            speedButton.title = "↓ \(formatted) Mbps"
            speedButton.toolTip = "Click to test again"
        case .failed(let msg):
            speedButton.title = msg
            speedButton.toolTip = "Click to retry speed check"
        }

        simulateButton.title = controller.isSimulatingTunnel ? "Stop Demo" : "Simulate Tunnel"

        // Preferences controls sync
        syncPreferencesControls()

        // Footer status
        let memString = controller.residentMemoryMB > 0
            ? String(format: "%.0f MB", controller.residentMemoryMB)
            : "-- MB"
        footerMetaLabel.stringValue = "\(controller.activeInterfaceLabel) · \(controller.activeMethod.displayName) · \(memString)"
    }

    // MARK: - UI Construction

    private func buildUI(inside root: NSView) {
        mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 10
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            mainStack.widthAnchor.constraint(equalToConstant: popoverWidth - 28)
        ])

        mainStack.addArrangedSubview(buildHeaderRow())
        seismographView.translatesAutoresizingMaskIntoConstraints = false
        seismographView.heightAnchor.constraint(equalToConstant: 116).isActive = true
        seismographView.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        mainStack.addArrangedSubview(seismographView)

        riskMeterView.translatesAutoresizingMaskIntoConstraints = false
        riskMeterView.heightAnchor.constraint(equalToConstant: 44).isActive = true
        riskMeterView.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        mainStack.addArrangedSubview(riskMeterView)

        mainStack.addArrangedSubview(buildTelemetryStrip())
        mainStack.addArrangedSubview(buildActionsRow())

        buildSettingsDrawer()
        settingsDrawer.isHidden = true
        mainStack.addArrangedSubview(settingsDrawer)

        mainStack.addArrangedSubview(makeSeparator())
        mainStack.addArrangedSubview(buildFooterRow())
    }

    private func buildHeaderRow() -> NSView {
        headerIconView.imageScaling = .scaleProportionallyDown
        headerIconView.translatesAutoresizingMaskIntoConstraints = false
        headerIconView.widthAnchor.constraint(equalToConstant: 18).isActive = true
        headerIconView.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let titleLabel = NSTextField(labelWithString: "Tremor")
        titleLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        titleLabel.textColor = .labelColor

        hostSubtitleLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        hostSubtitleLabel.textColor = .secondaryLabelColor
        hostSubtitleLabel.lineBreakMode = .byTruncatingMiddle

        let titleStack = NSStackView(views: [titleLabel, hostSubtitleLabel])
        titleStack.orientation = .horizontal
        titleStack.alignment = .firstBaseline
        titleStack.spacing = 6

        statePillContainer.wantsLayer = true
        statePillContainer.layer?.cornerRadius = 9
        statePillContainer.translatesAutoresizingMaskIntoConstraints = false
        statePillLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        statePillLabel.translatesAutoresizingMaskIntoConstraints = false
        statePillContainer.addSubview(statePillLabel)
        NSLayoutConstraint.activate([
            statePillLabel.leadingAnchor.constraint(equalTo: statePillContainer.leadingAnchor, constant: 8),
            statePillLabel.trailingAnchor.constraint(equalTo: statePillContainer.trailingAnchor, constant: -8),
            statePillLabel.topAnchor.constraint(equalTo: statePillContainer.topAnchor, constant: 3),
            statePillLabel.bottomAnchor.constraint(equalTo: statePillContainer.bottomAnchor, constant: -3)
        ])

        pauseButton.bezelStyle = .texturedRounded
        pauseButton.controlSize = .small
        pauseButton.target = self
        pauseButton.action = #selector(handlePauseClick)
        pauseButton.translatesAutoresizingMaskIntoConstraints = false
        pauseButton.widthAnchor.constraint(equalToConstant: 26).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [headerIconView, titleStack, spacer, statePillContainer, pauseButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        return row
    }

    private func buildTelemetryStrip() -> NSView {
        let currentCard = makeMetricCard(title: "CURRENT", valueLabel: currentValueLabel, detailLabel: currentSubLabel)
        let baselineCard = makeMetricCard(title: "PAST AVG", valueLabel: baselineValueLabel, detailLabel: baselineDeltaLabel)
        let jitterCard = makeMetricCard(title: "JITTER", valueLabel: jitterValueLabel, detailLabel: nil)
        let lossCard = makeMetricCard(title: "LOSS", valueLabel: lossValueLabel, detailLabel: nil)

        let strip = NSStackView(views: [currentCard, baselineCard, jitterCard, lossCard])
        strip.orientation = .horizontal
        strip.distribution = .fillEqually
        strip.spacing = 6
        strip.translatesAutoresizingMaskIntoConstraints = false
        strip.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        return strip
    }

    private func makeMetricCard(title: String, valueLabel: NSTextField, detailLabel: NSTextField?) -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 7
        box.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false

        let caption = NSTextField(labelWithString: title)
        caption.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        caption.textColor = .tertiaryLabelColor

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        valueLabel.textColor = .labelColor
        valueLabel.lineBreakMode = .byTruncatingTail

        var stackViews: [NSView] = [caption, valueLabel]
        if let detailLabel {
            detailLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
            detailLabel.textColor = .secondaryLabelColor
            detailLabel.lineBreakMode = .byTruncatingTail
            stackViews.append(detailLabel)
        } else {
            let spacerLabel = NSTextField(labelWithString: " ")
            spacerLabel.font = NSFont.systemFont(ofSize: 9.5)
            stackViews.append(spacerLabel)
        }

        let inner = NSStackView(views: stackViews)
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 1.5
        inner.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(inner)

        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: box.topAnchor, constant: 6),
            inner.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -6),
            inner.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 7),
            inner.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6)
        ])
        return box
    }

    private func buildActionsRow() -> NSView {
        speedButton.bezelStyle = .rounded
        speedButton.controlSize = .regular
        speedButton.target = self
        speedButton.action = #selector(handleSpeedTestClick)

        simulateButton.bezelStyle = .rounded
        simulateButton.controlSize = .regular
        simulateButton.target = self
        simulateButton.action = #selector(handleSimulateClick)

        let row = NSStackView(views: [speedButton, simulateButton])
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        return row
    }

    private func buildSettingsDrawer() {
        settingsDrawer.orientation = .vertical
        settingsDrawer.alignment = .leading
        settingsDrawer.spacing = 7
        settingsDrawer.translatesAutoresizingMaskIntoConstraints = false
        settingsDrawer.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true

        settingsDrawer.addArrangedSubview(makeSeparator())

        // Target host preset popup
        targetPopup.controlSize = .small
        for preset in MonitorSettings.presetHosts {
            targetPopup.addItem(withTitle: preset.label)
        }
        targetPopup.addItem(withTitle: "Custom...")
        targetPopup.target = self
        targetPopup.action = #selector(handleTargetPresetChanged)
        settingsDrawer.addArrangedSubview(makeLabeledRow(label: "Target", control: targetPopup))

        // Custom host field
        customHostField.controlSize = .small
        customHostField.placeholderString = "Host or IP (e.g. 1.1.1.1)"
        customHostField.delegate = self
        customHostField.target = self
        customHostField.action = #selector(handleCustomHostCommit)

        let applyHostBtn = NSButton(title: "Set", target: self, action: #selector(handleCustomHostCommit))
        applyHostBtn.bezelStyle = .rounded
        applyHostBtn.controlSize = .small

        customHostRow.orientation = .horizontal
        customHostRow.spacing = 6
        customHostRow.addArrangedSubview(customHostField)
        customHostRow.addArrangedSubview(applyHostBtn)
        customHostRow.translatesAutoresizingMaskIntoConstraints = false
        customHostRow.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        settingsDrawer.addArrangedSubview(customHostRow)

        // Probe Mode
        probeModeControl.controlSize = .small
        probeModeControl.target = self
        probeModeControl.action = #selector(handleProbeModeChanged)
        settingsDrawer.addArrangedSubview(makeLabeledRow(label: "Probe", control: probeModeControl))

        // Interval
        intervalControl.controlSize = .small
        intervalControl.target = self
        intervalControl.action = #selector(handleIntervalChanged)
        settingsDrawer.addArrangedSubview(makeLabeledRow(label: "Cadence", control: intervalControl))

        // Sensitivity
        sensitivityControl.controlSize = .small
        sensitivityControl.target = self
        sensitivityControl.action = #selector(handleSensitivityChanged)
        settingsDrawer.addArrangedSubview(makeLabeledRow(label: "Sensitivity", control: sensitivityControl))

        // Menu bar display mode
        menuBarStylePopup.controlSize = .small
        for mode in MenuBarDisplayMode.allCases {
            menuBarStylePopup.addItem(withTitle: mode.displayName)
        }
        menuBarStylePopup.target = self
        menuBarStylePopup.action = #selector(handleMenuBarStyleChanged)
        settingsDrawer.addArrangedSubview(makeLabeledRow(label: "Menu Bar", control: menuBarStylePopup))

        // Alert style
        alertStylePopup.controlSize = .small
        for style in AlertStyle.allCases {
            alertStylePopup.addItem(withTitle: style.displayName)
        }
        alertStylePopup.target = self
        alertStylePopup.action = #selector(handleAlertStyleChanged)
        settingsDrawer.addArrangedSubview(makeLabeledRow(label: "Alerts", control: alertStylePopup))

        // Bottom toggles + Test Alert
        soundCheckbox.controlSize = .small
        soundCheckbox.target = self
        soundCheckbox.action = #selector(handleSoundToggled)

        launchAtLoginCheckbox.controlSize = .small
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(handleLaunchAtLoginToggled)

        testAlertButton.bezelStyle = .rounded
        testAlertButton.controlSize = .small
        testAlertButton.target = self
        testAlertButton.action = #selector(handleTestAlertClick)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let toggleRow = NSStackView(views: [soundCheckbox, launchAtLoginCheckbox, spacer, testAlertButton])
        toggleRow.orientation = .horizontal
        toggleRow.alignment = .centerY
        toggleRow.spacing = 8
        toggleRow.translatesAutoresizingMaskIntoConstraints = false
        toggleRow.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        settingsDrawer.addArrangedSubview(toggleRow)
    }

    private func makeLabeledRow(label: String, control: NSView) -> NSView {
        let title = NSTextField(labelWithString: label)
        title.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        title.textColor = .secondaryLabelColor
        title.translatesAutoresizingMaskIntoConstraints = false
        title.widthAnchor.constraint(equalToConstant: 72).isActive = true

        control.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [title, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        return row
    }

    private func buildFooterRow() -> NSView {
        footerMetaLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        footerMetaLabel.textColor = .secondaryLabelColor
        footerMetaLabel.lineBreakMode = .byTruncatingTail

        settingsToggleButton.bezelStyle = .inline
        settingsToggleButton.isBordered = false
        settingsToggleButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        settingsToggleButton.contentTintColor = .secondaryLabelColor
        settingsToggleButton.target = self
        settingsToggleButton.action = #selector(handleSettingsToggle)

        quitButton.bezelStyle = .inline
        quitButton.isBordered = false
        quitButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        quitButton.contentTintColor = .secondaryLabelColor
        quitButton.target = self
        quitButton.action = #selector(handleQuitClick)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [footerMetaLabel, spacer, settingsToggleButton, quitButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        return row
    }

    private func makeSeparator() -> NSView {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        return box
    }

    private func syncPreferencesControls() {
        let settings = controller.settings

        if let presetIdx = MonitorSettings.presetHosts.firstIndex(where: { $0.host == settings.targetHost }) {
            targetPopup.selectItem(at: presetIdx)
            customHostRow.isHidden = true
        } else {
            targetPopup.selectItem(at: MonitorSettings.presetHosts.count) // "Custom..."
            customHostRow.isHidden = false
            if customHostField.currentEditor() == nil {
                customHostField.stringValue = settings.targetHost
            }
        }

        if let modeIdx = ProbeMode.allCases.firstIndex(of: settings.probeMode) {
            probeModeControl.selectedSegment = modeIdx
        }

        if settings.intervalSeconds <= 0.6 {
            intervalControl.selectedSegment = 0
        } else if settings.intervalSeconds <= 1.2 {
            intervalControl.selectedSegment = 1
        } else {
            intervalControl.selectedSegment = 2
        }

        if let sensIdx = Sensitivity.allCases.firstIndex(of: settings.sensitivity) {
            sensitivityControl.selectedSegment = sensIdx
        }

        if let barIdx = MenuBarDisplayMode.allCases.firstIndex(of: settings.menuBarDisplayMode) {
            menuBarStylePopup.selectItem(at: barIdx)
        }

        if let alertIdx = AlertStyle.allCases.firstIndex(of: settings.alertStyle) {
            alertStylePopup.selectItem(at: alertIdx)
        }

        soundCheckbox.state = settings.soundEnabled ? .on : .off
        launchAtLoginCheckbox.isEnabled = controller.canConfigureLaunchAtLogin
        launchAtLoginCheckbox.state = controller.isLaunchAtLoginEnabled ? .on : .off
        launchAtLoginCheckbox.toolTip = controller.canConfigureLaunchAtLogin
            ? "Automatically start Tremor when you log in"
            : "Available when running Tremor.app bundle"
    }

    // MARK: - Actions

    @objc private func handlePauseClick() {
        controller.togglePause()
    }

    @objc private func handleSpeedTestClick() {
        controller.runSpeedTest()
    }

    @objc private func handleSimulateClick() {
        controller.toggleTunnelSimulation()
    }

    @objc private func handleSettingsToggle() {
        toggleSettingsDrawer()
    }

    @objc private func handleTargetPresetChanged() {
        let idx = targetPopup.indexOfSelectedItem
        if idx >= 0 && idx < MonitorSettings.presetHosts.count {
            let host = MonitorSettings.presetHosts[idx].host
            customHostRow.isHidden = true
            controller.updateSettings { $0.targetHost = host }
            if settingsExpanded {
                onLayoutChange?(fittingPopoverSize())
            }
        } else {
            customHostRow.isHidden = false
            customHostField.stringValue = controller.settings.targetHost
            if settingsExpanded {
                onLayoutChange?(fittingPopoverSize())
            }
            view.window?.makeFirstResponder(customHostField)
        }
    }

    @objc private func handleCustomHostCommit() {
        let candidate = customHostField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        controller.updateSettings { $0.targetHost = candidate }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if let field = obj.object as? NSTextField, field === customHostField {
            handleCustomHostCommit()
        }
    }

    @objc private func handleProbeModeChanged() {
        let idx = probeModeControl.selectedSegment
        guard idx >= 0, idx < ProbeMode.allCases.count else { return }
        let selected = ProbeMode.allCases[idx]
        controller.updateSettings { $0.probeMode = selected }
    }

    @objc private func handleIntervalChanged() {
        let intervals = [0.5, 1.0, 2.0]
        let idx = intervalControl.selectedSegment
        guard idx >= 0, idx < intervals.count else { return }
        let interval = intervals[idx]
        controller.updateSettings { $0.intervalSeconds = interval }
    }

    @objc private func handleSensitivityChanged() {
        let idx = sensitivityControl.selectedSegment
        guard idx >= 0, idx < Sensitivity.allCases.count else { return }
        let selected = Sensitivity.allCases[idx]
        controller.updateSettings { $0.sensitivity = selected }
    }

    @objc private func handleMenuBarStyleChanged() {
        let idx = menuBarStylePopup.indexOfSelectedItem
        guard idx >= 0, idx < MenuBarDisplayMode.allCases.count else { return }
        let selected = MenuBarDisplayMode.allCases[idx]
        controller.updateSettings { $0.menuBarDisplayMode = selected }
    }

    @objc private func handleAlertStyleChanged() {
        let idx = alertStylePopup.indexOfSelectedItem
        guard idx >= 0, idx < AlertStyle.allCases.count else { return }
        let selected = AlertStyle.allCases[idx]
        controller.updateSettings { $0.alertStyle = selected }
    }

    @objc private func handleSoundToggled() {
        let enabled = soundCheckbox.state == .on
        controller.updateSettings { $0.soundEnabled = enabled }
    }

    @objc private func handleLaunchAtLoginToggled() {
        controller.setLaunchAtLogin(launchAtLoginCheckbox.state == .on)
    }

    @objc private func handleTestAlertClick() {
        controller.triggerTestAlert()
    }

    @objc private func handleQuitClick() {
        NSApp.terminate(nil)
    }
}
