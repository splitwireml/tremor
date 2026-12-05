import AppKit
import TremorCore

@MainActor
final class PopoverViewController: NSViewController, NSTextFieldDelegate {
    private let controller: MonitorController
    var onLayoutChange: ((CGSize) -> Void)?
    var onOpenHeatMap: (() -> Void)?
    var onOpenOnboarding: (() -> Void)?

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

    // Data usage & session timer card
    private let dataUsageCard = NSView()
    private let dataDotView = NSView()
    private let dataTimerLabel = NSTextField(labelWithString: "00:00")
    private let dataTotalLabel = NSTextField(labelWithString: "0 B")
    private let dataBreakdownLabel = NSTextField(labelWithString: "↓ 0 B · ↑ 0 B")
    private let tremorOnlyValueLabel = NSTextField(labelWithString: "0 B · pings")
    private let dataToggleButton = NSButton(title: "Stop", target: nil, action: nil)
    private let dataResetButton = NSButton(title: "", target: nil, action: nil)

    // Ubiquitous opted-in room switcher pill
    private struct PopoverRoomEntry: Equatable {
        let token: String
        let title: String
        let isSeparator: Bool
    }
    private static let popoverAddSpotSentinel = "__tremor_popover_add_spot__"
    private let roomLocationCard = NSView()
    private let roomDotView = NSView()
    private let popoverRoomPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let autoSampleLabel = NSTextField(labelWithString: "Auto · every 2m")
    private var cachedPopoverRoomEntries: [PopoverRoomEntry] = []
    private var isPopoverRoomMenuOpen: Bool = false

    // Actions
    private let speedButton = NSButton(title: "Speed Test", target: nil, action: nil)
    private let simulateButton = NSButton(title: "Simulate Tunnel", target: nil, action: nil)

    // Speed test results & progress panel
    private let speedPanel = NSView()
    private let speedStatusLabel = NSTextField(labelWithString: "")
    private let speedDetailLabel = NSTextField(labelWithString: "")
    private let speedProgressTrack = NSView()
    private let speedProgressFill = NSView()
    private var speedProgressWidthConstraint: NSLayoutConstraint!
    private let speedColumnsStack = NSStackView()
    private let downloadResultLabel = NSTextField(labelWithString: "--")
    private let uploadResultLabel = NSTextField(labelWithString: "--")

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
    private let autoUpdateCheckbox = NSButton(checkboxWithTitle: "Auto-Update", target: nil, action: nil)
    private let checkUpdateButton = NSButton(title: "Check Updates", target: nil, action: nil)
    private let guideButton = NSButton(title: "Guide", target: nil, action: nil)
    private let updateStatusLabel = NSTextField(labelWithString: "")

    // Footer
    private let footerMetaLabel = NSTextField(labelWithString: "")
    private let heatMapButton = NSButton(title: "Room Map", target: nil, action: nil)
    private let settingsToggleButton = NSButton(title: "Settings", target: nil, action: nil)
    private let quitButton = NSButton(title: "Quit", target: nil, action: nil)

    private var mainStack: NSStackView!

    init(controller: MonitorController) {
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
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

        // Action row & Speed test panel
        let wasPanelHidden = speedPanel.isHidden
        let wasProgressHidden = speedProgressTrack.isHidden
        let wasColumnsHidden = speedColumnsStack.isHidden

        switch controller.speedTestState {
        case .idle:
            speedButton.title = "Speed Test"
            speedButton.toolTip = "Run an 8s download & upload speed test"
            speedPanel.isHidden = true

        case .running(let progress):
            speedButton.title = "Cancel Test"
            speedButton.toolTip = "Click to cancel speed test"
            speedPanel.isHidden = false
            speedProgressTrack.isHidden = false
            speedColumnsStack.isHidden = true

            let barMaxWidth = popoverWidth - 48
            let clamped = CGFloat(min(1.0, max(0.03, progress.progress)))
            speedProgressWidthConstraint.constant = barMaxWidth * clamped

            switch progress.phase {
            case .downloading:
                speedStatusLabel.stringValue = "Testing Download..."
                speedStatusLabel.textColor = .labelColor
                speedDetailLabel.stringValue = "↓ \(formatMbps(progress.liveMbps))"
                speedProgressFill.layer?.backgroundColor = VectorIcons.statusColor(for: .stable).cgColor
            case .uploading:
                speedStatusLabel.stringValue = "Testing Upload..."
                speedStatusLabel.textColor = .labelColor
                let dlPart = progress.downloadMbpsSoFar.map { "↓ \(formatMbps($0)) · " } ?? ""
                speedDetailLabel.stringValue = "\(dlPart)↑ \(formatMbps(progress.liveMbps))"
                speedProgressFill.layer?.backgroundColor = NSColor.systemCyan.cgColor
            }

        case .completed(let result):
            speedButton.title = "Retest Speed"
            speedButton.toolTip = "Run another 8s download & upload speed test"
            speedPanel.isHidden = false
            speedProgressTrack.isHidden = true
            speedColumnsStack.isHidden = false

            speedStatusLabel.stringValue = "Speed Test"
            speedStatusLabel.textColor = .secondaryLabelColor
            speedDetailLabel.stringValue = String(format: "%.1fs steady avg", result.durationSeconds)
            downloadResultLabel.stringValue = "↓ \(formatMbps(result.downloadMbps))"
            uploadResultLabel.stringValue = "↑ \(formatMbps(result.uploadMbps))"

        case .failed(let msg):
            speedButton.title = "Speed Test"
            speedButton.toolTip = "Click to retry speed test"
            speedPanel.isHidden = false
            speedProgressTrack.isHidden = true
            speedColumnsStack.isHidden = true

            speedStatusLabel.stringValue = msg
            speedStatusLabel.textColor = VectorIcons.statusColor(for: .dropImminent)
            speedDetailLabel.stringValue = "Check connection"
        }

        // Ubiquitous opted-in room switcher
        let wasRoomCardHidden = roomLocationCard.isHidden
        syncPopoverRoomSwitcher()

        if view.window != nil &&
            (wasPanelHidden != speedPanel.isHidden ||
             wasProgressHidden != speedProgressTrack.isHidden ||
             wasColumnsHidden != speedColumnsStack.isHidden ||
             wasRoomCardHidden != roomLocationCard.isHidden) {
            onLayoutChange?(fittingPopoverSize())
        }

        simulateButton.title = controller.isSimulatingTunnel ? "Stop Demo" : "Simulate Tunnel"

        // Data session tracker
        let usage = controller.dataUsage
        dataDotView.layer?.backgroundColor = (
            usage.isRunning ? VectorIcons.statusColor(for: .stable) : NSColor.tertiaryLabelColor
        ).cgColor
        dataTimerLabel.stringValue = DataUsageFormatter.formatDuration(usage.elapsedSeconds)
        dataTimerLabel.textColor = usage.isRunning ? .labelColor : .secondaryLabelColor
        dataTotalLabel.stringValue = DataUsageFormatter.formatBytes(usage.totalBytes)
        let rxFormatted = DataUsageFormatter.formatBytes(usage.receivedBytes)
        let txFormatted = DataUsageFormatter.formatBytes(usage.sentBytes)
        dataBreakdownLabel.stringValue = "↓ \(rxFormatted) · ↑ \(txFormatted)"

        if usage.appSpeedTestBytes == 0 {
            let probeStr = DataUsageFormatter.formatBytes(usage.appProbeBytes)
            tremorOnlyValueLabel.stringValue = "\(probeStr) · pings"
        } else {
            let totalStr = DataUsageFormatter.formatBytes(usage.appTotalBytes)
            let probeStr = DataUsageFormatter.formatBytes(usage.appProbeBytes)
            tremorOnlyValueLabel.stringValue = "\(totalStr) (pings \(probeStr))"
        }

        dataToggleButton.title = usage.isRunning ? "Stop" : "Start"
        dataToggleButton.toolTip = usage.isRunning ? "Pause session data timer" : "Start session data timer"

        // Preferences controls sync
        syncPreferencesControls()

        // Footer status
        let memString = controller.residentMemoryMB > 0
            ? String(format: "%.0f MB", controller.residentMemoryMB)
            : "-- MB"
        footerMetaLabel.stringValue = "\(controller.activeInterfaceLabel) · \(controller.activeMethod.displayName) · \(memString)"

        if let rating = controller.currentSSIDRating, rating.isRated {
            heatMapButton.title = "Room Map · \(rating.grade.rawValue)"
            heatMapButton.toolTip = "\(rating.ssid): \(rating.overallScore)/100 (\(rating.grade.rawValue)) · \(rating.confidence.rawValue)\n\(rating.summary)"
        } else {
            heatMapButton.title = "Room Map"
            heatMapButton.toolTip = "Open Opt-In Wi-Fi Room Heat Map & Wi-Fi Score"
        }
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
        mainStack.addArrangedSubview(buildDataUsageCard())
        mainStack.addArrangedSubview(buildRoomLocationCard())
        roomLocationCard.isHidden = (controller.currentOptedInProfile == nil)
        mainStack.addArrangedSubview(buildActionsRow())

        buildSpeedPanel()
        speedPanel.isHidden = true
        mainStack.addArrangedSubview(speedPanel)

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

    private func buildDataUsageCard() -> NSView {
        dataUsageCard.wantsLayer = true
        dataUsageCard.layer?.cornerRadius = 8
        dataUsageCard.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
        dataUsageCard.translatesAutoresizingMaskIntoConstraints = false
        dataUsageCard.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true

        dataDotView.wantsLayer = true
        dataDotView.layer?.cornerRadius = 3.5
        dataDotView.translatesAutoresizingMaskIntoConstraints = false
        dataDotView.widthAnchor.constraint(equalToConstant: 7).isActive = true
        dataDotView.heightAnchor.constraint(equalToConstant: 7).isActive = true

        let caption = NSTextField(labelWithString: "DATA SESSION")
        caption.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        caption.textColor = .tertiaryLabelColor

        dataTimerLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        dataTimerLabel.textColor = .labelColor

        let spacerTop = NSView()
        spacerTop.setContentHuggingPriority(.defaultLow, for: .horizontal)

        dataToggleButton.bezelStyle = .rounded
        dataToggleButton.controlSize = .small
        dataToggleButton.target = self
        dataToggleButton.action = #selector(handleDataToggleClick)

        dataResetButton.bezelStyle = .texturedRounded
        dataResetButton.controlSize = .small
        dataResetButton.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: "Reset data session")
        dataResetButton.toolTip = "Reset session bytes and timer"
        dataResetButton.target = self
        dataResetButton.action = #selector(handleDataResetClick)
        dataResetButton.translatesAutoresizingMaskIntoConstraints = false
        dataResetButton.widthAnchor.constraint(equalToConstant: 24).isActive = true

        let topRow = NSStackView(views: [dataDotView, caption, dataTimerLabel, spacerTop, dataToggleButton, dataResetButton])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6

        let systemTag = NSTextField(labelWithString: "This Mac")
        systemTag.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        systemTag.textColor = .secondaryLabelColor

        dataTotalLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        dataTotalLabel.textColor = .labelColor

        let systemLeft = NSStackView(views: [systemTag, dataTotalLabel])
        systemLeft.orientation = .horizontal
        systemLeft.alignment = .firstBaseline
        systemLeft.spacing = 6

        dataBreakdownLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        dataBreakdownLabel.textColor = .secondaryLabelColor
        dataBreakdownLabel.alignment = .right

        let spacerBottom = NSView()
        spacerBottom.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let systemRow = NSStackView(views: [systemLeft, spacerBottom, dataBreakdownLabel])
        systemRow.orientation = .horizontal
        systemRow.alignment = .firstBaseline
        systemRow.spacing = 8

        // Hairline divider separating total Mac traffic from Tremor's own footprint
        let hairline = NSView()
        hairline.wantsLayer = true
        hairline.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.28).cgColor
        hairline.translatesAutoresizingMaskIntoConstraints = false
        hairline.heightAnchor.constraint(equalToConstant: 1).isActive = true

        // Tremor-only self-consumption row
        let tremorOnlyTag = NSTextField(labelWithString: "Tremor only")
        tremorOnlyTag.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        tremorOnlyTag.textColor = .secondaryLabelColor
        tremorOnlyTag.toolTip = "Bytes sent and received by Tremor itself (~80 B per ICMP ping round-trip)"

        tremorOnlyValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        tremorOnlyValueLabel.textColor = VectorIcons.statusColor(for: .stable)
        tremorOnlyValueLabel.alignment = .right
        tremorOnlyValueLabel.toolTip = "Background ping traffic (~288 KB/hr at 1s cadence) plus any manual Speed Tests"

        let spacerTremor = NSView()
        spacerTremor.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let tremorRow = NSStackView(views: [tremorOnlyTag, spacerTremor, tremorOnlyValueLabel])
        tremorRow.orientation = .horizontal
        tremorRow.alignment = .firstBaseline
        tremorRow.spacing = 8

        let inner = NSStackView(views: [topRow, systemRow, hairline, tremorRow])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 6
        inner.translatesAutoresizingMaskIntoConstraints = false
        dataUsageCard.addSubview(inner)

        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: dataUsageCard.topAnchor, constant: 8),
            inner.bottomAnchor.constraint(equalTo: dataUsageCard.bottomAnchor, constant: -8),
            inner.leadingAnchor.constraint(equalTo: dataUsageCard.leadingAnchor, constant: 10),
            inner.trailingAnchor.constraint(equalTo: dataUsageCard.trailingAnchor, constant: -10),
            topRow.widthAnchor.constraint(equalTo: inner.widthAnchor),
            systemRow.widthAnchor.constraint(equalTo: inner.widthAnchor),
            hairline.widthAnchor.constraint(equalTo: inner.widthAnchor),
            tremorRow.widthAnchor.constraint(equalTo: inner.widthAnchor)
        ])

        return dataUsageCard
    }

    private func buildRoomLocationCard() -> NSView {
        roomLocationCard.wantsLayer = true
        roomLocationCard.layer?.cornerRadius = 8
        roomLocationCard.layer?.borderWidth = 1
        roomLocationCard.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.32).cgColor
        roomLocationCard.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.34).cgColor
        roomLocationCard.translatesAutoresizingMaskIntoConstraints = false
        roomLocationCard.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true

        roomDotView.wantsLayer = true
        roomDotView.layer?.cornerRadius = 3
        roomDotView.translatesAutoresizingMaskIntoConstraints = false
        roomDotView.widthAnchor.constraint(equalToConstant: 6).isActive = true
        roomDotView.heightAnchor.constraint(equalToConstant: 6).isActive = true

        popoverRoomPopup.controlSize = .small
        popoverRoomPopup.target = self
        popoverRoomPopup.action = #selector(handlePopoverRoomChanged)
        popoverRoomPopup.setContentHuggingPriority(.defaultLow, for: .horizontal)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePopoverRoomMenuWillOpen),
            name: NSPopUpButton.willPopUpNotification,
            object: popoverRoomPopup
        )
        if let menu = popoverRoomPopup.menu {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handlePopoverRoomMenuDidClose),
                name: NSMenu.didEndTrackingNotification,
                object: menu
            )
        }

        autoSampleLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        autoSampleLabel.textColor = .tertiaryLabelColor
        autoSampleLabel.alignment = .right
        autoSampleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = NSStackView(views: [roomDotView, popoverRoomPopup, autoSampleLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        roomLocationCard.addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: roomLocationCard.topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: roomLocationCard.bottomAnchor, constant: -6),
            row.leadingAnchor.constraint(equalTo: roomLocationCard.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: roomLocationCard.trailingAnchor, constant: -10)
        ])

        return roomLocationCard
    }

    private func syncPopoverRoomSwitcher() {
        guard let profile = controller.currentOptedInProfile else {
            roomLocationCard.isHidden = true
            return
        }

        roomLocationCard.isHidden = false
        roomDotView.layer?.backgroundColor = (
            profile.activeSpotID != nil
                ? VectorIcons.statusColor(for: .stable)
                : NSColor.tertiaryLabelColor
        ).cgColor
        autoSampleLabel.stringValue = profile.activeSpotID != nil
            ? controller.autoSampleStatusText
            : "Pick room"

        guard !isPopoverRoomMenuOpen && RunLoop.current.currentMode != .eventTracking else {
            return
        }

        var entries: [PopoverRoomEntry] = profile.spots.map { spot in
            let suffix: String
            if let score = spot.latestMeasurement?.qualityScore {
                let grade = WiFiGrade.from(score: score).rawValue
                suffix = " · \(grade)"
            } else {
                suffix = ""
            }
            return PopoverRoomEntry(
                token: spot.id.uuidString,
                title: "\(spot.name)\(suffix)",
                isSeparator: false
            )
        }
        if !entries.isEmpty {
            entries.append(PopoverRoomEntry(token: "__sep__", title: "", isSeparator: true))
        }
        entries.append(
            PopoverRoomEntry(
                token: Self.popoverAddSpotSentinel,
                title: entries.isEmpty ? "Add first room…" : "+ Add Spot…",
                isSeparator: false
            )
        )

        if entries != cachedPopoverRoomEntries || popoverRoomPopup.numberOfItems == 0 {
            popoverRoomPopup.removeAllItems()
            for entry in entries {
                if entry.isSeparator {
                    popoverRoomPopup.menu?.addItem(NSMenuItem.separator())
                } else {
                    let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                    item.representedObject = entry.token
                    popoverRoomPopup.menu?.addItem(item)
                }
            }
            cachedPopoverRoomEntries = entries
        }

        if let activeID = profile.activeSpotID,
           let idx = entries.firstIndex(where: { !$0.isSeparator && $0.token == activeID.uuidString }),
           popoverRoomPopup.indexOfSelectedItem != idx {
            popoverRoomPopup.selectItem(at: idx)
        } else if profile.spots.isEmpty && popoverRoomPopup.indexOfSelectedItem != 0 {
            popoverRoomPopup.selectItem(at: 0)
        }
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

    private func buildSpeedPanel() {
        speedPanel.wantsLayer = true
        speedPanel.layer?.cornerRadius = 8
        speedPanel.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
        speedPanel.translatesAutoresizingMaskIntoConstraints = false
        speedPanel.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true

        speedStatusLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        speedStatusLabel.textColor = .labelColor

        speedDetailLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        speedDetailLabel.textColor = .secondaryLabelColor
        speedDetailLabel.alignment = .right

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let headerRow = NSStackView(views: [speedStatusLabel, spacer, speedDetailLabel])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        // Progress bar
        speedProgressTrack.wantsLayer = true
        speedProgressTrack.layer?.cornerRadius = 2.5
        speedProgressTrack.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
        speedProgressTrack.translatesAutoresizingMaskIntoConstraints = false

        speedProgressFill.wantsLayer = true
        speedProgressFill.layer?.cornerRadius = 2.5
        speedProgressFill.layer?.backgroundColor = VectorIcons.statusColor(for: .stable).cgColor
        speedProgressFill.translatesAutoresizingMaskIntoConstraints = false
        speedProgressTrack.addSubview(speedProgressFill)

        speedProgressWidthConstraint = speedProgressFill.widthAnchor.constraint(equalToConstant: 12)
        NSLayoutConstraint.activate([
            speedProgressTrack.heightAnchor.constraint(equalToConstant: 5),
            speedProgressTrack.widthAnchor.constraint(equalToConstant: popoverWidth - 48),
            speedProgressFill.leadingAnchor.constraint(equalTo: speedProgressTrack.leadingAnchor),
            speedProgressFill.topAnchor.constraint(equalTo: speedProgressTrack.topAnchor),
            speedProgressFill.bottomAnchor.constraint(equalTo: speedProgressTrack.bottomAnchor),
            speedProgressWidthConstraint
        ])

        // Download / Upload side-by-side results
        let dlCaption = NSTextField(labelWithString: "DOWNLOAD")
        dlCaption.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        dlCaption.textColor = .tertiaryLabelColor

        downloadResultLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        downloadResultLabel.textColor = VectorIcons.statusColor(for: .stable)

        let dlStack = NSStackView(views: [dlCaption, downloadResultLabel])
        dlStack.orientation = .vertical
        dlStack.alignment = .leading
        dlStack.spacing = 1.5

        let ulCaption = NSTextField(labelWithString: "UPLOAD")
        ulCaption.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        ulCaption.textColor = .tertiaryLabelColor

        uploadResultLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        uploadResultLabel.textColor = .systemCyan

        let ulStack = NSStackView(views: [ulCaption, uploadResultLabel])
        ulStack.orientation = .vertical
        ulStack.alignment = .leading
        ulStack.spacing = 1.5

        speedColumnsStack.orientation = .horizontal
        speedColumnsStack.distribution = .fillEqually
        speedColumnsStack.spacing = 10
        speedColumnsStack.addArrangedSubview(dlStack)
        speedColumnsStack.addArrangedSubview(ulStack)

        let inner = NSStackView(views: [headerRow, speedProgressTrack, speedColumnsStack])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 6
        inner.translatesAutoresizingMaskIntoConstraints = false
        speedPanel.addSubview(inner)

        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: speedPanel.topAnchor, constant: 8),
            inner.bottomAnchor.constraint(equalTo: speedPanel.bottomAnchor, constant: -8),
            inner.leadingAnchor.constraint(equalTo: speedPanel.leadingAnchor, constant: 10),
            inner.trailingAnchor.constraint(equalTo: speedPanel.trailingAnchor, constant: -10)
        ])
    }

    private func formatMbps(_ mbps: Double) -> String {
        if mbps >= 100 {
            return String(format: "%.0f Mbps", mbps)
        }
        return String(format: "%.1f Mbps", mbps)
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

        // Updates row
        autoUpdateCheckbox.controlSize = .small
        autoUpdateCheckbox.target = self
        autoUpdateCheckbox.action = #selector(handleAutoUpdateToggled)
        autoUpdateCheckbox.toolTip = "Quietly check GitHub Releases, verify SHA-256 + signature, and auto-restart when idle"

        checkUpdateButton.bezelStyle = .rounded
        checkUpdateButton.controlSize = .small
        checkUpdateButton.target = self
        checkUpdateButton.action = #selector(handleCheckUpdateClick)

        guideButton.bezelStyle = .rounded
        guideButton.controlSize = .small
        guideButton.target = self
        guideButton.action = #selector(handleOpenGuideClick)
        guideButton.toolTip = "Reopen Tremor Welcome & Setup Guide"

        let updateSpacer = NSView()
        updateSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let updateRow = NSStackView(views: [autoUpdateCheckbox, updateSpacer, guideButton, checkUpdateButton])
        updateRow.orientation = .horizontal
        updateRow.alignment = .centerY
        updateRow.spacing = 8
        updateRow.translatesAutoresizingMaskIntoConstraints = false
        updateRow.widthAnchor.constraint(equalToConstant: popoverWidth - 28).isActive = true
        settingsDrawer.addArrangedSubview(updateRow)

        updateStatusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        updateStatusLabel.textColor = .tertiaryLabelColor
        updateStatusLabel.lineBreakMode = .byTruncatingTail
        settingsDrawer.addArrangedSubview(updateStatusLabel)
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

        heatMapButton.bezelStyle = .inline
        heatMapButton.isBordered = false
        heatMapButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        heatMapButton.contentTintColor = .secondaryLabelColor
        heatMapButton.target = self
        heatMapButton.action = #selector(handleHeatMapClick)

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

        let row = NSStackView(views: [footerMetaLabel, spacer, heatMapButton, settingsToggleButton, quitButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 9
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

        autoUpdateCheckbox.state = settings.autoUpdateEnabled ? .on : .off
        let ver = controller.currentAppVersion
        switch controller.updateStatus {
        case .idle:
            checkUpdateButton.title = "Check Updates"
            checkUpdateButton.isEnabled = true
            updateStatusLabel.stringValue = "v\(ver) · Auto-check every 6h"
            updateStatusLabel.textColor = .tertiaryLabelColor
        case .checking:
            checkUpdateButton.title = "Checking..."
            checkUpdateButton.isEnabled = false
            updateStatusLabel.stringValue = "v\(ver) · Checking GitHub Releases..."
            updateStatusLabel.textColor = .secondaryLabelColor
        case .upToDate:
            checkUpdateButton.title = "Check Updates"
            checkUpdateButton.isEnabled = true
            updateStatusLabel.stringValue = "v\(ver) · Up to date"
            updateStatusLabel.textColor = VectorIcons.statusColor(for: .stable)
        case .noReleaseYet:
            checkUpdateButton.title = "Check Updates"
            checkUpdateButton.isEnabled = true
            updateStatusLabel.stringValue = "v\(ver) · No published GitHub Release yet"
            updateStatusLabel.textColor = .tertiaryLabelColor
        case .downloading(let newVer):
            checkUpdateButton.title = "Updating..."
            checkUpdateButton.isEnabled = false
            updateStatusLabel.stringValue = "Downloading & verifying v\(newVer)..."
            updateStatusLabel.textColor = .secondaryLabelColor
        case .readyToRestart(let newVer, _):
            checkUpdateButton.title = "Restart to v\(newVer)"
            checkUpdateButton.isEnabled = true
            updateStatusLabel.stringValue = "v\(newVer) verified · ready to restart"
            updateStatusLabel.textColor = VectorIcons.statusColor(for: .stable)
        case .manualUpdateAvailable(let newVer, _):
            checkUpdateButton.title = "Download v\(newVer)"
            checkUpdateButton.isEnabled = true
            updateStatusLabel.stringValue = "v\(newVer) available on GitHub"
            updateStatusLabel.textColor = VectorIcons.statusColor(for: .stable)
        case .failed(let msg):
            checkUpdateButton.title = "Retry Check"
            checkUpdateButton.isEnabled = true
            updateStatusLabel.stringValue = "v\(ver) · \(msg)"
            updateStatusLabel.textColor = VectorIcons.statusColor(for: .tremor)
        }
    }

    // MARK: - Actions

    @objc private func handlePauseClick() {
        controller.togglePause()
    }

    @objc private func handleDataToggleClick() {
        controller.toggleDataSession()
    }

    @objc private func handleDataResetClick() {
        controller.resetDataSession()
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

    @objc private func handleHeatMapClick() {
        onOpenHeatMap?()
    }

    @objc private func handleOpenGuideClick() {
        onOpenOnboarding?()
    }

    @objc private func handlePopoverRoomMenuWillOpen() {
        isPopoverRoomMenuOpen = true
    }

    @objc private func handlePopoverRoomMenuDidClose() {
        isPopoverRoomMenuOpen = false
        DispatchQueue.main.async { [weak self] in
            self?.refreshUI()
        }
    }

    @objc private func handlePopoverRoomChanged() {
        let token: String?
        if let rep = popoverRoomPopup.selectedItem?.representedObject as? String {
            token = rep
        } else {
            let idx = popoverRoomPopup.indexOfSelectedItem
            token = (idx >= 0 && idx < cachedPopoverRoomEntries.count && !cachedPopoverRoomEntries[idx].isSeparator)
                ? cachedPopoverRoomEntries[idx].token
                : nil
        }
        guard let token else { return }

        if token == Self.popoverAddSpotSentinel {
            refreshUI()
            onOpenHeatMap?()
            return
        }

        guard let spotID = UUID(uuidString: token),
              let ssid = controller.currentOptedInProfile?.ssid else {
            return
        }
        controller.selectRoomSpotAndSample(ssid: ssid, spotID: spotID)
        refreshUI()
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

    @objc private func handleAutoUpdateToggled() {
        let enabled = autoUpdateCheckbox.state == .on
        controller.updateSettings { $0.autoUpdateEnabled = enabled }
    }

    @objc private func handleCheckUpdateClick() {
        controller.checkForUpdatesManual()
    }

    @objc private func handleQuitClick() {
        NSApp.terminate(nil)
    }
}
