import AppKit
import CoreGraphics
import TremorCore

@MainActor
final class HeatMapWindowController: NSWindowController {
    private static let manualAddSentinel = "__tremor_manual_add_ssid__"
    private static let presetRoomNames = ["Living Room", "Office", "Bedroom", "Kitchen", "Router"]

    private struct PopupEntry: Equatable {
        let token: String
        let title: String
        let isSeparator: Bool
    }

    private let controller: MonitorController

    // Top bar & live radio
    private let ssidPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let optInCheckbox = NSButton(checkboxWithTitle: "Track Wi-Fi", target: nil, action: nil)
    private let modeSegment = NSSegmentedControl(labels: ["Rooms", "Floor Map"], trackingMode: .selectOne, target: nil, action: nil)
    private let liveRadioLabel = NSTextField(labelWithString: "Wi-Fi: --")
    private let detectButton = NSButton(title: "Unlock Wi-Fi Name", target: nil, action: nil)

    // Opt-out prompt view
    private let optInPromptCard = OptInPromptCardView()

    // Opted-in content stack
    private let optedInStack = NSStackView()
    private let ratingCardView = WiFiRatingCardView()
    private let scoreBreakdownBox = ScoreBreakdownView()

    // Quick-add room bar (Rooms mode)
    private let quickAddStack = NSStackView()
    private let presetChipsRow = NSStackView()
    private let customRoomField = NSTextField()
    private let customAddButton = NSButton(title: "+ Add & Sample", target: nil, action: nil)

    // Default Rooms mode (2-col Heat Tiles inside scroll view)
    private let tilesScrollView = NSScrollView()
    private let tilesContainerView = RoomTilesGridView()

    // Optional Floor Map mode (Spatial canvas + pin controls)
    private let floorMapContainer = NSStackView()
    private let canvasView = HeatMapCanvasView()
    private let floorRoomNameField = NSTextField()
    private let floorPinButton = NSButton(title: "Pin & Sample", target: nil, action: nil)

    // Selected room inspector bar
    private let inspectorCard = NSView()
    private let inspectorTitleLabel = NSTextField(labelWithString: "")
    private let inspectorMetricsLabel = NSTextField(labelWithString: "")
    private let addSubSpotButton = NSButton(title: "+ Spot", target: nil, action: nil)
    private let sampleNowButton = NSButton(title: "Sample Now", target: nil, action: nil)
    private let speedTestRoomButton = NSButton(title: "Speed Test", target: nil, action: nil)
    private let removeSpotButton = NSButton(title: "Remove", target: nil, action: nil)

    private var pendingPosition: CGPoint = CGPoint(x: 0.5, y: 0.5)
    private var cachedPopupEntries: [PopupEntry] = []
    private var isSSIDMenuOpen: Bool = false
    private var isScoreDetailsExpanded: Bool = false
    private var isFloorMapMode: Bool { modeSegment.selectedSegment == 1 }

    init(controller: MonitorController) {
        self.controller = controller
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 580),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Tremor · Home Wi-Fi Heat Map"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()

        super.init(window: window)
        buildUI(in: window)
        refreshUI()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showWindowAndRefresh() {
        controller.refreshWiFiState()
        refreshUI()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refreshUI() {
        let store = controller.heatMapStore
        let liveSSID = controller.currentWiFi?.ssid
        let profiles = orderedProfiles(store.sortedProfiles, liveSSID: liveSSID)
        let activeSSID = controller.selectedHeatMapSSID

        syncSSIDPopup(profiles: profiles, liveSSID: liveSSID, activeSSID: activeSSID)

        let currentProfile = activeSSID.flatMap { store.profiles[$0] }
        let isOptedIn = currentProfile?.isOptedIn ?? false

        optInCheckbox.isEnabled = (currentProfile != nil)
        optInCheckbox.state = isOptedIn ? .on : .off
        modeSegment.isEnabled = isOptedIn

        // Live Wi-Fi radio summary
        if let wifi = controller.currentWiFi {
            let ssidDisplay = wifi.ssid ?? "SSID hidden by macOS"
            let rateStr = wifi.linkRateMbps > 0 ? " · \(Int(wifi.linkRateMbps.rounded())) Mbps" : ""
            let autoStr = (isOptedIn && currentProfile?.activeSpotID != nil) ? " · \(controller.autoSampleStatusText)" : ""
            liveRadioLabel.stringValue = "\(ssidDisplay) · \(wifi.rssiDbm) dBm · \(wifi.bandLabel)\(rateStr)\(autoStr)"
            detectButton.isHidden = (wifi.ssid != nil)
            detectButton.title = "Unlock Wi-Fi Name"
        } else {
            liveRadioLabel.stringValue = "No active Wi-Fi interface detected"
            detectButton.isHidden = !controller.canRequestLocationForSSID
            detectButton.title = "Unlock Wi-Fi Name"
        }

        // Switch between Opted-Out guide card and Opted-In Rooms / Floor Map view
        optInPromptCard.isHidden = isOptedIn
        optedInStack.isHidden = !isOptedIn

        if !isOptedIn {
            optInPromptCard.update(
                ssid: currentProfile?.ssid,
                hasAnySSID: !profiles.isEmpty
            )
            return
        }

        guard let profile = currentProfile else { return }

        // Wi-Fi Score Card & optional Breakdown
        let rating = controller.wifiRating(for: profile.ssid)
        ratingCardView.update(
            rating: rating,
            ssid: profile.ssid,
            isOptedIn: true,
            isExpanded: isScoreDetailsExpanded
        )
        scoreBreakdownBox.isHidden = !isScoreDetailsExpanded
        if isScoreDetailsExpanded {
            scoreBreakdownBox.update(rating: rating)
        }

        // Toggle Rooms vs Floor Map
        let showFloor = isFloorMapMode
        quickAddStack.isHidden = showFloor
        tilesScrollView.isHidden = showFloor
        floorMapContainer.isHidden = !showFloor

        if showFloor {
            canvasView.update(
                profile: profile,
                store: store,
                pendingPoint: pendingPosition
            )
        } else {
            rebuildPresetChips(existingSpots: profile.spots)
            tilesContainerView.update(
                profile: profile,
                store: store,
                liveBSSID: WiFiHeatMapStore.normalizeBSSID(controller.currentWiFi?.bssid),
                containerWidth: max(460, tilesScrollView.contentSize.width)
            )
        }

        // Selected Room Inspector
        updateInspector(profile: profile, store: store)
    }

    // MARK: - Helpers

    private func orderedProfiles(_ sorted: [SSIDHeatMapProfile], liveSSID: String?) -> [SSIDHeatMapProfile] {
        guard let liveSSID, !liveSSID.isEmpty else { return sorted }
        var result: [SSIDHeatMapProfile] = []
        if let current = sorted.first(where: { $0.ssid == liveSSID }) {
            result.append(current)
        }
        result.append(contentsOf: sorted.filter { $0.ssid != liveSSID })
        return result
    }

    private func syncSSIDPopup(profiles: [SSIDHeatMapProfile], liveSSID: String?, activeSSID: String?) {
        guard !isSSIDMenuOpen && RunLoop.current.currentMode != .eventTracking else {
            return
        }

        var desiredEntries: [PopupEntry] = profiles.map { profile in
            let checkPrefix = profile.isOptedIn ? "✓ " : ""
            let isCurrent = (profile.ssid == liveSSID)
            let livePrefix = isCurrent ? "● " : ""
            let currentSuffix = isCurrent ? " (Current)" : ""
            return PopupEntry(
                token: profile.ssid,
                title: "\(checkPrefix)\(livePrefix)\(profile.ssid)\(currentSuffix)",
                isSeparator: false
            )
        }

        if !desiredEntries.isEmpty {
            desiredEntries.append(PopupEntry(token: "__sep__", title: "", isSeparator: true))
        }
        desiredEntries.append(PopupEntry(token: Self.manualAddSentinel, title: "Add network manually…", isSeparator: false))

        if desiredEntries != cachedPopupEntries || ssidPopup.numberOfItems == 0 {
            ssidPopup.removeAllItems()
            ssidPopup.isEnabled = true
            for entry in desiredEntries {
                if entry.isSeparator {
                    ssidPopup.menu?.addItem(NSMenuItem.separator())
                } else {
                    let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                    item.representedObject = entry.token
                    ssidPopup.menu?.addItem(item)
                }
            }
            cachedPopupEntries = desiredEntries
        }

        if let activeSSID,
           let idx = desiredEntries.firstIndex(where: { !$0.isSeparator && $0.token == activeSSID }),
           ssidPopup.indexOfSelectedItem != idx {
            ssidPopup.selectItem(at: idx)
        } else if profiles.isEmpty {
            if ssidPopup.numberOfItems > 0 && ssidPopup.indexOfSelectedItem != 0 {
                ssidPopup.selectItem(at: 0)
            }
        } else if ssidPopup.indexOfSelectedItem < 0 {
            ssidPopup.selectItem(at: 0)
        }
    }

    private func rebuildPresetChips(existingSpots: [RoomSpot]) {
        for view in presetChipsRow.arrangedSubviews {
            presetChipsRow.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        presetChipsRow.isHidden = false
        let quickLabel = NSTextField(labelWithString: "Quick add:")
        quickLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        quickLabel.textColor = .secondaryLabelColor
        presetChipsRow.addArrangedSubview(quickLabel)

        for name in Self.presetRoomNames {
            let existingCount = existingSpots.filter {
                let lower = $0.name.lowercased()
                let pLower = name.lowercased()
                return lower == pLower || lower.hasPrefix("\(pLower) ·")
            }.count
            let btn = NSButton(title: "+ \(name)", target: self, action: #selector(handleQuickPresetTap(_:)))
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.identifier = NSUserInterfaceItemIdentifier(name)
            btn.toolTip = existingCount == 0
                ? "Add \(name) and log live signal"
                : "Log another spot inside \(name) (\(existingCount) saved)"
            presetChipsRow.addArrangedSubview(btn)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        presetChipsRow.addArrangedSubview(spacer)
    }

    private func updateInspector(profile: SSIDHeatMapProfile, store: WiFiHeatMapStore) {
        let hasSelection: Bool
        if let activeID = profile.activeSpotID,
           let spot = profile.spots.first(where: { $0.id == activeID }) {
            hasSelection = true
            let base = store.baseline(for: spot)
            let grade = base.sampleCount > 0
                ? WiFiGrade.from(score: Int(base.medianQuality.rounded())).rawValue
                : "--"
            inspectorTitleLabel.stringValue = base.sampleCount > 0
                ? "\(spot.name) · Grade \(grade) (\(Int(base.medianQuality.rounded()))%)"
                : "\(spot.name) · Not sampled yet"

            if base.sampleCount > 0 {
                var parts: [String] = []
                if let rssi = base.medianRssiDbm {
                    parts.append("\(Int(rssi.rounded())) dBm")
                }
                if let rtt = base.medianLatencyMs {
                    parts.append("\(Int(rtt.rounded())) ms")
                }
                if let dl = base.medianDownloadMbps {
                    parts.append(String(format: "%.1f Mbps", dl))
                }
                parts.append("\(base.sampleCount) sample\(base.sampleCount == 1 ? "" : "s")")
                if !base.isMature {
                    parts.append("\(6 - base.sampleCount) more for anomaly alerts")
                } else {
                    parts.append("14d anomaly alerts active")
                }
                inspectorMetricsLabel.stringValue = parts.joined(separator: " · ")
            } else {
                inspectorMetricsLabel.stringValue = "Click Sample Now to record this room's signal"
            }
        } else {
            hasSelection = false
            inspectorTitleLabel.stringValue = profile.spots.isEmpty
                ? "No rooms added yet"
                : "Select a room above to inspect or sample"
            inspectorMetricsLabel.stringValue = profile.spots.isEmpty
                ? "Click a Quick Add chip above (like Living Room or Office) to log your first spot"
                : "Walking around? Select a room and click Sample Now to update its 14-day baseline"
        }

        addSubSpotButton.isEnabled = hasSelection
        sampleNowButton.isEnabled = hasSelection
        removeSpotButton.isEnabled = hasSelection
        if case .running = controller.speedTestState {
            speedTestRoomButton.isEnabled = false
            speedTestRoomButton.title = "Testing…"
        } else {
            speedTestRoomButton.isEnabled = hasSelection
            speedTestRoomButton.title = "Speed Test"
        }
    }

    // MARK: - UI Construction

    private func buildUI(in window: NSWindow) {
        let effect = NSVisualEffectView()
        effect.material = .windowBackground
        effect.state = .active
        effect.blendingMode = .behindWindow
        window.contentView = effect

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSSIDMenuWillOpen),
            name: NSPopUpButton.willPopUpNotification,
            object: ssidPopup
        )
        if let menu = ssidPopup.menu {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleSSIDMenuDidClose),
                name: NSMenu.didEndTrackingNotification,
                object: menu
            )
        }

        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 10
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: effect.topAnchor, constant: 14),
            rootStack.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -14),
            rootStack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 14),
            rootStack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -14)
        ])

        // Row 1: Single SSID Dropdown + Track Wi-Fi + Rooms/Floor Map Mode
        ssidPopup.controlSize = .small
        ssidPopup.target = self
        ssidPopup.action = #selector(handleSSIDChanged)
        ssidPopup.setContentHuggingPriority(.defaultLow, for: .horizontal)

        optInCheckbox.controlSize = .small
        optInCheckbox.target = self
        optInCheckbox.action = #selector(handleOptInToggled)
        optInCheckbox.toolTip = "Only opted-in SSIDs record room spots and 14-day baselines"

        modeSegment.controlSize = .small
        modeSegment.selectedSegment = 0
        modeSegment.target = self
        modeSegment.action = #selector(handleModeChanged)

        let topSpacer = NSView()
        topSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let topRow = NSStackView(views: [ssidPopup, optInCheckbox, topSpacer, modeSegment])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8
        topRow.translatesAutoresizingMaskIntoConstraints = false

        // Row 2: Live Wi-Fi radio + Unlock button
        liveRadioLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        liveRadioLabel.textColor = .secondaryLabelColor
        liveRadioLabel.lineBreakMode = .byTruncatingTail

        detectButton.bezelStyle = .rounded
        detectButton.controlSize = .small
        detectButton.target = self
        detectButton.action = #selector(handleDetectSSIDClick)

        let radioSpacer = NSView()
        radioSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let radioRow = NSStackView(views: [liveRadioLabel, radioSpacer, detectButton])
        radioRow.orientation = .horizontal
        radioRow.alignment = .centerY
        radioRow.spacing = 8
        radioRow.translatesAutoresizingMaskIntoConstraints = false

        // Opt-out prompt card
        optInPromptCard.translatesAutoresizingMaskIntoConstraints = false
        optInPromptCard.setContentHuggingPriority(.defaultLow, for: .vertical)
        optInPromptCard.onEnableTapped = { [weak self] in
            guard let self, let ssid = self.controller.selectedHeatMapSSID else { return }
            self.controller.setSSIDOptIn(ssid: ssid, enabled: true)
            self.refreshUI()
        }
        optInPromptCard.onManualAddTapped = { [weak self] in
            self?.promptManualSSID()
        }

        // Opted-in stack
        optedInStack.orientation = .vertical
        optedInStack.alignment = .leading
        optedInStack.spacing = 10
        optedInStack.translatesAutoresizingMaskIntoConstraints = false

        ratingCardView.translatesAutoresizingMaskIntoConstraints = false
        ratingCardView.heightAnchor.constraint(equalToConstant: 80).isActive = true
        ratingCardView.onToggleDetails = { [weak self] in
            guard let self else { return }
            self.isScoreDetailsExpanded.toggle()
            self.refreshUI()
        }

        scoreBreakdownBox.translatesAutoresizingMaskIntoConstraints = false
        scoreBreakdownBox.heightAnchor.constraint(equalToConstant: 78).isActive = true
        scoreBreakdownBox.isHidden = true

        // Quick-Add Room Bar (Rooms mode)
        quickAddStack.orientation = .vertical
        quickAddStack.alignment = .leading
        quickAddStack.spacing = 6
        quickAddStack.translatesAutoresizingMaskIntoConstraints = false

        presetChipsRow.orientation = .horizontal
        presetChipsRow.alignment = .centerY
        presetChipsRow.spacing = 6

        customRoomField.controlSize = .small
        customRoomField.placeholderString = "Custom room name (e.g. Guest Room)"
        customRoomField.target = self
        customRoomField.action = #selector(handleCustomAddTapped)

        customAddButton.bezelStyle = .rounded
        customAddButton.controlSize = .small
        customAddButton.target = self
        customAddButton.action = #selector(handleCustomAddTapped)

        let customRow = NSStackView(views: [customRoomField, customAddButton])
        customRow.orientation = .horizontal
        customRow.alignment = .centerY
        customRow.spacing = 6
        customRow.translatesAutoresizingMaskIntoConstraints = false

        quickAddStack.addArrangedSubview(presetChipsRow)
        quickAddStack.addArrangedSubview(customRow)

        // Room Heat Tiles Scroll View
        tilesScrollView.hasVerticalScroller = true
        tilesScrollView.autohidesScrollers = true
        tilesScrollView.drawsBackground = false
        tilesScrollView.borderType = .noBorder
        tilesScrollView.translatesAutoresizingMaskIntoConstraints = false
        tilesScrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        tilesScrollView.setContentHuggingPriority(.defaultLow, for: .vertical)

        tilesContainerView.onSelectSpot = { [weak self] spotID in
            guard let self, let ssid = self.controller.selectedHeatMapSSID else { return }
            self.controller.selectRoomSpot(ssid: ssid, spotID: spotID)
            self.refreshUI()
        }
        tilesScrollView.documentView = tilesContainerView

        // Floor Map Container
        floorMapContainer.orientation = .vertical
        floorMapContainer.alignment = .leading
        floorMapContainer.spacing = 8
        floorMapContainer.translatesAutoresizingMaskIntoConstraints = false
        floorMapContainer.isHidden = true

        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.heightAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        canvasView.setContentHuggingPriority(.defaultLow, for: .vertical)
        canvasView.onSelectPoint = { [weak self] pt in
            self?.pendingPosition = pt
            self?.refreshUI()
        }
        canvasView.onSelectSpot = { [weak self] spotID in
            guard let self, let ssid = self.controller.selectedHeatMapSSID else { return }
            self.controller.selectRoomSpot(ssid: ssid, spotID: spotID)
            self.refreshUI()
        }
        canvasView.onMoveSpot = { [weak self] spotID, pt in
            guard let self, let ssid = self.controller.selectedHeatMapSSID else { return }
            self.controller.moveRoomSpot(ssid: ssid, spotID: spotID, x: pt.x, y: pt.y)
        }

        floorRoomNameField.controlSize = .small
        floorRoomNameField.placeholderString = "Click floor map, name room (e.g. Study)"
        floorPinButton.bezelStyle = .rounded
        floorPinButton.controlSize = .small
        floorPinButton.target = self
        floorPinButton.action = #selector(handleFloorPinAndSample)

        let floorControlsRow = NSStackView(views: [floorRoomNameField, floorPinButton])
        floorControlsRow.orientation = .horizontal
        floorControlsRow.alignment = .centerY
        floorControlsRow.spacing = 6
        floorControlsRow.translatesAutoresizingMaskIntoConstraints = false

        floorMapContainer.addArrangedSubview(canvasView)
        floorMapContainer.addArrangedSubview(floorControlsRow)

        // Bottom Selected Room Inspector Card
        buildInspectorCard()

        optedInStack.addArrangedSubview(ratingCardView)
        optedInStack.addArrangedSubview(scoreBreakdownBox)
        optedInStack.addArrangedSubview(quickAddStack)
        optedInStack.addArrangedSubview(tilesScrollView)
        optedInStack.addArrangedSubview(floorMapContainer)
        optedInStack.addArrangedSubview(inspectorCard)

        rootStack.addArrangedSubview(topRow)
        rootStack.addArrangedSubview(radioRow)
        rootStack.addArrangedSubview(optInPromptCard)
        rootStack.addArrangedSubview(optedInStack)

        NSLayoutConstraint.activate([
            topRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            radioRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            optInPromptCard.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            optInPromptCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 440),
            optedInStack.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            ratingCardView.widthAnchor.constraint(equalTo: optedInStack.widthAnchor),
            scoreBreakdownBox.widthAnchor.constraint(equalTo: optedInStack.widthAnchor),
            quickAddStack.widthAnchor.constraint(equalTo: optedInStack.widthAnchor),
            presetChipsRow.widthAnchor.constraint(equalTo: quickAddStack.widthAnchor),
            customRow.widthAnchor.constraint(equalTo: quickAddStack.widthAnchor),
            tilesScrollView.widthAnchor.constraint(equalTo: optedInStack.widthAnchor),
            floorMapContainer.widthAnchor.constraint(equalTo: optedInStack.widthAnchor),
            canvasView.widthAnchor.constraint(equalTo: floorMapContainer.widthAnchor),
            floorControlsRow.widthAnchor.constraint(equalTo: floorMapContainer.widthAnchor),
            inspectorCard.widthAnchor.constraint(equalTo: optedInStack.widthAnchor)
        ])
    }

    private func buildInspectorCard() {
        inspectorCard.wantsLayer = true
        inspectorCard.layer?.cornerRadius = 8
        inspectorCard.layer?.borderWidth = 1
        inspectorCard.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        inspectorCard.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.45).cgColor
        inspectorCard.translatesAutoresizingMaskIntoConstraints = false

        inspectorTitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        inspectorTitleLabel.textColor = .labelColor
        inspectorTitleLabel.lineBreakMode = .byTruncatingTail

        inspectorMetricsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        inspectorMetricsLabel.textColor = .secondaryLabelColor
        inspectorMetricsLabel.lineBreakMode = .byTruncatingTail

        let textCol = NSStackView(views: [inspectorTitleLabel, inspectorMetricsLabel])
        textCol.orientation = .vertical
        textCol.alignment = .leading
        textCol.spacing = 2
        textCol.setContentHuggingPriority(.defaultLow, for: .horizontal)

        addSubSpotButton.bezelStyle = .rounded
        addSubSpotButton.controlSize = .small
        addSubSpotButton.target = self
        addSubSpotButton.action = #selector(handleAddSubSpot)
        addSubSpotButton.toolTip = "Add another spot in this same room (e.g. Couch, Window, Desk)"

        sampleNowButton.bezelStyle = .rounded
        sampleNowButton.controlSize = .small
        sampleNowButton.target = self
        sampleNowButton.action = #selector(handleSampleSelected)

        speedTestRoomButton.bezelStyle = .rounded
        speedTestRoomButton.controlSize = .small
        speedTestRoomButton.target = self
        speedTestRoomButton.action = #selector(handleSpeedTestRoom)
        speedTestRoomButton.toolTip = "Run Speed Test (~8s) and save throughput into this room"

        removeSpotButton.bezelStyle = .rounded
        removeSpotButton.controlSize = .small
        removeSpotButton.target = self
        removeSpotButton.action = #selector(handleRemoveSelected)

        let row = NSStackView(views: [textCol, addSubSpotButton, sampleNowButton, speedTestRoomButton, removeSpotButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        inspectorCard.addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: inspectorCard.topAnchor, constant: 9),
            row.bottomAnchor.constraint(equalTo: inspectorCard.bottomAnchor, constant: -9),
            row.leadingAnchor.constraint(equalTo: inspectorCard.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: inspectorCard.trailingAnchor, constant: -10)
        ])
    }

    // MARK: - Actions

    @objc private func handleSSIDMenuWillOpen() {
        isSSIDMenuOpen = true
    }

    @objc private func handleSSIDMenuDidClose() {
        isSSIDMenuOpen = false
        DispatchQueue.main.async { [weak self] in
            self?.refreshUI()
        }
    }

    @objc private func handleSSIDChanged() {
        let token: String?
        if let rep = ssidPopup.selectedItem?.representedObject as? String {
            token = rep
        } else {
            let idx = ssidPopup.indexOfSelectedItem
            token = (idx >= 0 && idx < cachedPopupEntries.count && !cachedPopupEntries[idx].isSeparator)
                ? cachedPopupEntries[idx].token
                : nil
        }

        guard let token else { return }
        if token == Self.manualAddSentinel {
            refreshUI()
            promptManualSSID()
            return
        }

        controller.selectHeatMapSSID(token)
        refreshUI()
    }

    private func promptManualSSID() {
        let alert = NSAlert()
        alert.messageText = "Add Wi-Fi Network Manually"
        alert.informativeText = "Enter your home Wi-Fi SSID name exactly as it appears in Wi-Fi settings."
        alert.addButton(withTitle: "Add Network")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.placeholderString = "e.g. HomeFiber_5G"
        alert.accessoryView = input

        if let hostWindow = window {
            alert.beginSheetModal(for: hostWindow) { [weak self] response in
                guard response == .alertFirstButtonReturn else { return }
                let clean = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { return }
                Task { @MainActor [weak self] in
                    self?.controller.addAndSelectSSID(clean)
                    self?.refreshUI()
                }
            }
        }
    }

    @objc private func handleOptInToggled() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        controller.setSSIDOptIn(ssid: ssid, enabled: optInCheckbox.state == .on)
        refreshUI()
    }

    @objc private func handleModeChanged() {
        refreshUI()
    }

    @objc private func handleDetectSSIDClick() {
        controller.requestLocationAndSSIDAccess()
        refreshUI()
    }

    @objc private func handleQuickPresetTap(_ sender: NSButton) {
        guard let ssid = controller.selectedHeatMapSSID,
              let name = sender.identifier?.rawValue else { return }
        controller.addAnotherSpotInRoom(ssid: ssid, baseName: name)
        refreshUI()
    }

    @objc private func handleAddSubSpot() {
        guard let ssid = controller.selectedHeatMapSSID,
              let profile = controller.heatMapStore.profiles[ssid],
              let activeID = profile.activeSpotID,
              let spot = profile.spots.first(where: { $0.id == activeID }) else {
            return
        }

        let baseRoom = spot.name.components(separatedBy: " · ").first ?? spot.name
        let alert = NSAlert()
        alert.messageText = "Add Spot in \(baseRoom)"
        alert.informativeText = "Enter a corner or sub-spot name (e.g. Desk, Couch, Window), or leave blank to auto-number."
        alert.addButton(withTitle: "Add & Sample")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.placeholderString = "\(baseRoom) · Couch"
        alert.accessoryView = input

        if let hostWindow = window {
            alert.beginSheetModal(for: hostWindow) { [weak self] response in
                guard response == .alertFirstButtonReturn else { return }
                let detail = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if detail.isEmpty {
                        self.controller.addAnotherSpotInRoom(ssid: ssid, baseName: baseRoom)
                    } else {
                        let fullName = detail.localizedCaseInsensitiveContains(baseRoom)
                            ? detail
                            : "\(baseRoom) · \(detail)"
                        self.controller.addQuickRoomAndSample(ssid: ssid, name: fullName)
                    }
                    self.refreshUI()
                }
            }
        }
    }

    @objc private func handleCustomAddTapped() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        let name = customRoomField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        controller.addQuickRoomAndSample(ssid: ssid, name: name)
        customRoomField.stringValue = ""
        refreshUI()
    }

    @objc private func handleFloorPinAndSample() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        let name = floorRoomNameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        controller.addAndSampleRoomSpot(
            ssid: ssid,
            name: name,
            x: pendingPosition.x,
            y: pendingPosition.y
        )
        floorRoomNameField.stringValue = ""
        refreshUI()
    }

    @objc private func handleSampleSelected() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        controller.sampleActiveRoomSpot(ssid: ssid)
        refreshUI()
    }

    @objc private func handleSpeedTestRoom() {
        controller.runSpeedTest()
        refreshUI()
    }

    @objc private func handleRemoveSelected() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        controller.deleteActiveRoomSpot(ssid: ssid)
        refreshUI()
    }
}

// MARK: - Opt-In Empty Card

@MainActor
private final class OptInPromptCardView: NSView {
    var onEnableTapped: (() -> Void)?
    var onManualAddTapped: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let enableButton = NSButton(title: "Enable Room Tracking", target: nil, action: nil)
    private let manualButton = NSButton(title: "Add Network Manually", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.40).cgColor

        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.alignment = .center

        bodyLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        bodyLabel.textColor = .secondaryLabelColor
        bodyLabel.alignment = .center

        enableButton.bezelStyle = .rounded
        enableButton.keyEquivalent = "\r"
        enableButton.target = self
        enableButton.action = #selector(handleEnable)

        manualButton.bezelStyle = .rounded
        manualButton.target = self
        manualButton.action = #selector(handleManual)

        let stack = NSStackView(views: [titleLabel, bodyLabel, enableButton, manualButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 400)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(ssid: String?, hasAnySSID: Bool) {
        if let ssid {
            titleLabel.stringValue = "Track Room Wi-Fi for '\(ssid)'?"
            bodyLabel.stringValue = "Only opted-in home routers build room heat tiles, 14-day baselines, and a Wi-Fi Score. Mobile hotspots and public Wi-Fi stay excluded unless you enable them."
            enableButton.isHidden = false
            manualButton.isHidden = true
        } else {
            titleLabel.stringValue = "No Wi-Fi Network Selected"
            bodyLabel.stringValue = hasAnySSID
                ? "Choose a Wi-Fi network from the dropdown above to opt in."
                : "Click 'Unlock Wi-Fi Name' above or add your home router manually to start scoring your rooms."
            enableButton.isHidden = true
            manualButton.isHidden = false
        }
    }

    @objc private func handleEnable() { onEnableTapped?() }
    @objc private func handleManual() { onManualAddTapped?() }
}

// MARK: - Room Heat Tiles Grid

@MainActor
private final class RoomTilesGridView: NSView {
    var onSelectSpot: ((UUID) -> Void)?

    private var profile: SSIDHeatMapProfile?
    private var store: WiFiHeatMapStore = WiFiHeatMapStore()

    override var isFlipped: Bool { true }

    func update(profile: SSIDHeatMapProfile, store: WiFiHeatMapStore, liveBSSID: String?, containerWidth: CGFloat) {
        self.profile = profile
        self.store = store

        for sub in subviews {
            sub.removeFromSuperview()
        }

        let width = max(400, containerWidth)

        if profile.spots.isEmpty {
            frame = NSRect(x: 0, y: 0, width: width, height: 190)
            let emptyCard = NSView(frame: NSRect(x: 0, y: 12, width: width, height: 150))
            emptyCard.wantsLayer = true
            emptyCard.layer?.cornerRadius = 10
            emptyCard.layer?.borderWidth = 1
            emptyCard.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.30).cgColor
            emptyCard.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35).cgColor

            let title = NSTextField(labelWithString: "Walk & Tap a Room to Start")
            title.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
            title.alignment = .center

            let desc = NSTextField(wrappingLabelWithString: "Click a Quick Add chip above (like Living Room or Office) from where you're sitting to log your live Wi-Fi strength, latency, and speed. Move to other rooms to compare them side by side.")
            desc.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
            desc.textColor = .secondaryLabelColor
            desc.alignment = .center

            let stack = NSStackView(views: [title, desc])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 6
            stack.translatesAutoresizingMaskIntoConstraints = false
            emptyCard.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: emptyCard.centerYAnchor),
                stack.widthAnchor.constraint(lessThanOrEqualToConstant: 390)
            ])
            addSubview(emptyCard)
            return
        }

        let cols = 2
        let gap: CGFloat = 10
        let tileW = floor((width - gap * CGFloat(cols - 1)) / CGFloat(cols))
        let tileH: CGFloat = 94

        for (index, spot) in profile.spots.enumerated() {
            let row = index / cols
            let col = index % cols
            let x = CGFloat(col) * (tileW + gap)
            let y = CGFloat(row) * (tileH + gap)
            let tile = RoomTileView(frame: NSRect(x: x, y: y, width: tileW, height: tileH))
            let base = store.baseline(for: spot)
            let isSelected = (profile.activeSpotID == spot.id)
            tile.configure(spot: spot, baseline: base, liveBSSID: liveBSSID, isSelected: isSelected)
            tile.onSelect = { [weak self] spotID in
                self?.onSelectSpot?(spotID)
            }
            addSubview(tile)
        }

        let rows = Int(ceil(Double(profile.spots.count) / Double(cols)))
        let totalH = max(180, CGFloat(rows) * tileH + CGFloat(max(0, rows - 1)) * gap)
        frame = NSRect(x: 0, y: 0, width: width, height: totalH)
    }
}

@MainActor
private final class RoomTileView: NSView {
    var onSelect: ((UUID) -> Void)?

    private var spot: RoomSpot?
    private var baseline: RoomBaseline?
    private var liveBSSID: String?
    private var isSelected: Bool = false

    override var isFlipped: Bool { true }

    func configure(spot: RoomSpot, baseline: RoomBaseline, liveBSSID: String?, isSelected: Bool) {
        self.spot = spot
        self.baseline = baseline
        self.liveBSSID = liveBSSID
        self.isSelected = isSelected
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if let id = spot?.id {
            onSelect?(id)
        }
    }

    private func heatColor(for score: Int?) -> NSColor {
        guard let score else { return .secondaryLabelColor }
        if score >= 70 { return VectorIcons.statusColor(for: .stable) }
        if score >= 45 { return VectorIcons.statusColor(for: .tremor) }
        return VectorIcons.statusColor(for: .dropImminent)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let spot, let baseline else { return }

        let latest = spot.latestMeasurement
        let displayScore = baseline.sampleCount > 0 ? Int(baseline.medianQuality.rounded()) : latest?.qualityScore
        let accent = heatColor(for: displayScore)
        let isAnomalous = baseline.isMature && latest != nil &&
            Double(latest!.qualityScore) <= baseline.medianQuality - 25.0

        let cardRect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: cardRect, xRadius: 9, yRadius: 9)

        accent.withAlphaComponent(isSelected ? 0.16 : 0.09).setFill()
        path.fill()

        if isSelected {
            accent.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 1.8
        } else {
            accent.withAlphaComponent(0.30).setStroke()
            path.lineWidth = 1.0
        }
        path.stroke()

        // Title (top-left)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        spot.name.draw(
            in: CGRect(x: 12, y: 10, width: bounds.width - 78, height: 18),
            withAttributes: titleAttrs
        )

        // Grade Pill (top-right)
        let gradeStr = displayScore.map { WiFiGrade.from(score: $0).rawValue } ?? "--"
        let pctStr = displayScore.map { "\($0)%" } ?? ""
        let pillLabel = pctStr.isEmpty ? gradeStr : "\(gradeStr) · \(pctStr)"
        let pillAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold),
            .foregroundColor: accent
        ]
        let pillSize = pillLabel.size(withAttributes: pillAttrs)
        let pillRect = CGRect(
            x: bounds.width - pillSize.width - 20,
            y: 9,
            width: pillSize.width + 10,
            height: pillSize.height + 4
        )
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
        accent.withAlphaComponent(0.18).setFill()
        pillPath.fill()
        pillLabel.draw(at: CGPoint(x: pillRect.minX + 5, y: pillRect.minY + 2), withAttributes: pillAttrs)

        // Middle telemetry line
        var metricParts: [String] = []
        if let rssi = baseline.medianRssiDbm ?? latest?.rssiDbm.map(Double.init) {
            metricParts.append("\(Int(rssi.rounded())) dBm")
        }
        if let rtt = baseline.medianLatencyMs ?? latest?.latencyMs {
            metricParts.append("\(Int(rtt.rounded())) ms")
        }
        if let dl = baseline.medianDownloadMbps ?? latest?.downloadMbps {
            metricParts.append(String(format: "%.0f Mbps", dl))
        }
        let metricsStr = metricParts.isEmpty ? "No signal metrics yet" : metricParts.joined(separator: "  ·  ")
        let metricsAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        metricsStr.draw(
            in: CGRect(x: 12, y: 38, width: bounds.width - 24, height: 16),
            withAttributes: metricsAttrs
        )

        // Bottom status line
        let footerText: String
        let footerColor: NSColor
        if isAnomalous {
            footerText = "⚠ Unusual drop vs 14d baseline"
            footerColor = VectorIcons.statusColor(for: .dropImminent)
        } else {
            let count = baseline.sampleCount
            let maturity = baseline.isMature ? "14d baseline ready" : "\(count)/6 toward alerts"
            let apMatched = liveBSSID.map { spot.knownBSSIDs.contains($0) } ?? false
            let apSuffix = apMatched ? " · AP matched" : ""
            footerText = "\(count) sample\(count == 1 ? "" : "s") · \(maturity)\(apSuffix)"
            footerColor = apMatched ? VectorIcons.statusColor(for: .stable) : NSColor.tertiaryLabelColor
        }
        let footerAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: isAnomalous ? .semibold : .regular),
            .foregroundColor: footerColor
        ]
        footerText.draw(at: CGPoint(x: 12, y: bounds.height - 22), withAttributes: footerAttrs)
    }
}

// MARK: - Optional Floor Map Canvas

@MainActor
private final class HeatMapCanvasView: NSView {
    var onSelectPoint: ((CGPoint) -> Void)?
    var onSelectSpot: ((UUID) -> Void)?
    var onMoveSpot: ((UUID, CGPoint) -> Void)?

    private var profile: SSIDHeatMapProfile?
    private var store: WiFiHeatMapStore = WiFiHeatMapStore()
    private var pendingPoint: CGPoint?
    private var draggingSpotID: UUID?

    override var isFlipped: Bool { true }

    func update(profile: SSIDHeatMapProfile?, store: WiFiHeatMapStore, pendingPoint: CGPoint?) {
        self.profile = profile
        self.store = store
        self.pendingPoint = pendingPoint
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard let profile, profile.isOptedIn else { return }
        let local = convert(event.locationInWindow, from: nil)
        let norm = normalizedPoint(from: local)

        if let hitID = hitTestSpot(at: local, spots: profile.spots) {
            draggingSpotID = hitID
            onSelectSpot?(hitID)
        } else {
            draggingSpotID = nil
            pendingPoint = norm
            onSelectPoint?(norm)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let spotID = draggingSpotID, let profile, profile.isOptedIn else { return }
        let local = convert(event.locationInWindow, from: nil)
        let norm = normalizedPoint(from: local)
        onMoveSpot?(spotID, norm)
        if var updated = self.profile,
           let idx = updated.spots.firstIndex(where: { $0.id == spotID }) {
            updated.spots[idx].x = norm.x
            updated.spots[idx].y = norm.y
            self.profile = updated
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        draggingSpotID = nil
    }

    private func normalizedPoint(from local: CGPoint) -> CGPoint {
        let inset = bounds.insetBy(dx: 18, dy: 18)
        guard inset.width > 1, inset.height > 1 else { return CGPoint(x: 0.5, y: 0.5) }
        let nx = max(0.05, min(0.95, (local.x - inset.minX) / inset.width))
        let ny = max(0.08, min(0.92, (local.y - inset.minY) / inset.height))
        return CGPoint(x: nx, y: ny)
    }

    private func viewPoint(for spot: RoomSpot) -> CGPoint {
        let inset = bounds.insetBy(dx: 18, dy: 18)
        return CGPoint(
            x: inset.minX + CGFloat(spot.x) * inset.width,
            y: inset.minY + CGFloat(spot.y) * inset.height
        )
    }

    private func hitTestSpot(at local: CGPoint, spots: [RoomSpot]) -> UUID? {
        for spot in spots.reversed() {
            let pt = viewPoint(for: spot)
            if hypot(local.x - pt.x, local.y - pt.y) <= 18 {
                return spot.id
            }
        }
        return nil
    }

    private func colorForQuality(_ score: Int?) -> NSColor {
        guard let score else { return NSColor.secondaryLabelColor }
        if score >= 70 { return VectorIcons.statusColor(for: .stable) }
        if score >= 45 { return VectorIcons.statusColor(for: .tremor) }
        return VectorIcons.statusColor(for: .dropImminent)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let bgFill = isDark
            ? NSColor(white: 0.10, alpha: 0.65)
            : NSColor(white: 0.96, alpha: 0.85)
        let cardPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        bgFill.setFill()
        cardPath.fill()
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        cardPath.lineWidth = 1.0
        cardPath.stroke()

        ctx.saveGState()
        cardPath.addClip()

        // Subtle dotted floor grid
        let cols = 4
        let rows = 3
        let gridPath = NSBezierPath()
        for c in 1..<cols {
            let x = bounds.width * CGFloat(c) / CGFloat(cols)
            gridPath.move(to: CGPoint(x: x, y: 12))
            gridPath.line(to: CGPoint(x: x, y: bounds.height - 12))
        }
        for r in 1..<rows {
            let y = bounds.height * CGFloat(r) / CGFloat(rows)
            gridPath.move(to: CGPoint(x: 12, y: y))
            gridPath.line(to: CGPoint(x: bounds.width - 12, y: y))
        }
        NSColor.separatorColor.withAlphaComponent(0.18).setStroke()
        gridPath.setLineDash([2, 3], count: 2, phase: 0)
        gridPath.lineWidth = 0.75
        gridPath.stroke()

        let spots = profile?.spots ?? []
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for spot in spots {
            let center = viewPoint(for: spot)
            let score = spot.latestMeasurement?.qualityScore
            let color = colorForQuality(score)
            let radius: CGFloat = 78
            let colors = [
                color.withAlphaComponent(0.32).cgColor,
                color.withAlphaComponent(0.0).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
                ctx.drawRadialGradient(
                    gradient,
                    startCenter: center,
                    startRadius: 2,
                    endCenter: center,
                    endRadius: radius,
                    options: []
                )
            }
        }

        if let pending = pendingPoint {
            let inset = bounds.insetBy(dx: 18, dy: 18)
            let px = inset.minX + pending.x * inset.width
            let py = inset.minY + pending.y * inset.height
            let cross = NSBezierPath()
            cross.lineWidth = 1.2
            cross.move(to: CGPoint(x: px - 8, y: py))
            cross.line(to: CGPoint(x: px + 8, y: py))
            cross.move(to: CGPoint(x: px, y: py - 8))
            cross.line(to: CGPoint(x: px, y: py + 8))
            NSColor.labelColor.withAlphaComponent(0.45).setStroke()
            cross.stroke()
        }

        for spot in spots {
            let pt = viewPoint(for: spot)
            let latest = spot.latestMeasurement
            let color = colorForQuality(latest?.qualityScore)
            let isSelected = (profile?.activeSpotID == spot.id)
            let base = store.baseline(for: spot)
            let isAnomalous = base.isMature && latest != nil &&
                Double(latest!.qualityScore) <= base.medianQuality - 25.0

            if isAnomalous {
                let alertRing = NSBezierPath(ovalIn: CGRect(x: pt.x - 11, y: pt.y - 11, width: 22, height: 22))
                VectorIcons.statusColor(for: .dropImminent).withAlphaComponent(0.65).setStroke()
                alertRing.lineWidth = 1.8
                alertRing.stroke()
            }

            if isSelected {
                let selRing = NSBezierPath(ovalIn: CGRect(x: pt.x - 9, y: pt.y - 9, width: 18, height: 18))
                NSColor.labelColor.withAlphaComponent(0.75).setStroke()
                selRing.lineWidth = 1.6
                selRing.stroke()
            }

            let dotRect = CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)
            color.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            NSColor.controlBackgroundColor.setStroke()
            let dotStroke = NSBezierPath(ovalIn: dotRect)
            dotStroke.lineWidth = 1.5
            dotStroke.stroke()

            var tagText = spot.name
            if base.sampleCount > 0 {
                let spotGrade = WiFiGrade.from(score: Int(base.medianQuality.rounded())).rawValue
                if let m = latest {
                    tagText += " · \(spotGrade) · \(m.qualityScore)%"
                } else {
                    tagText += " · \(spotGrade)"
                }
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: isSelected ? .semibold : .medium),
                .foregroundColor: NSColor.labelColor
            ]
            let size = tagText.size(withAttributes: attrs)
            let pillW = size.width + 10
            let pillH = size.height + 4
            let pillX = max(6, min(bounds.width - pillW - 6, pt.x - pillW / 2))
            let pillY = (pt.y + 10 + pillH < bounds.height - 6) ? (pt.y + 10) : (pt.y - pillH - 10)
            let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
            NSColor.controlBackgroundColor.withAlphaComponent(0.88).setFill()
            pillPath.fill()
            NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
            pillPath.lineWidth = 0.7
            pillPath.stroke()
            tagText.draw(at: CGPoint(x: pillRect.minX + 5, y: pillRect.minY + 2), withAttributes: attrs)
        }

        let hint = "Optional spatial view — click to aim, drag pins to match your home layout"
        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        hint.draw(at: CGPoint(x: 10, y: bounds.height - 17), withAttributes: hintAttrs)

        ctx.restoreGState()
    }
}

// MARK: - Wi-Fi Score Card & Expandable Drill-Down

@MainActor
private final class WiFiRatingCardView: NSView {
    var onToggleDetails: (() -> Void)?

    private var rating: WiFiRating?
    private var ssid: String?
    private var isOptedIn: Bool = false
    private var isExpanded: Bool = false

    override var isFlipped: Bool { true }

    func update(rating: WiFiRating?, ssid: String?, isOptedIn: Bool, isExpanded: Bool) {
        self.rating = rating
        self.ssid = ssid
        self.isOptedIn = isOptedIn
        self.isExpanded = isExpanded
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if isOptedIn, rating != nil {
            onToggleDetails?()
        }
    }

    private func colorForScore(_ score: Int) -> NSColor {
        if score >= 80 { return VectorIcons.statusColor(for: .stable) }
        if score >= 63 { return VectorIcons.statusColor(for: .tremor) }
        return VectorIcons.statusColor(for: .dropImminent)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let cardRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.withAlphaComponent(0.55).setFill()
        cardPath.fill()
        NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
        cardPath.lineWidth = 1
        cardPath.stroke()

        guard isOptedIn, let rating else { return }

        let accent = rating.isRated ? colorForScore(rating.overallScore) : NSColor.secondaryLabelColor

        // Left: Grade badge
        let badgeRect = CGRect(x: 10, y: 10, width: 52, height: 60)
        let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8)
        accent.withAlphaComponent(0.14).setFill()
        badgePath.fill()
        accent.withAlphaComponent(0.40).setStroke()
        badgePath.lineWidth = 1
        badgePath.stroke()

        let gradeText = rating.isRated ? rating.grade.rawValue : "--"
        let gradeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20, weight: .bold),
            .foregroundColor: accent
        ]
        let gradeSize = gradeText.size(withAttributes: gradeAttrs)
        gradeText.draw(
            at: CGPoint(x: badgeRect.midX - gradeSize.width / 2, y: badgeRect.minY + 9),
            withAttributes: gradeAttrs
        )

        let scoreText = rating.isRated ? "\(rating.overallScore)/100" : "Not Rated"
        let scoreAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let scoreSize = scoreText.size(withAttributes: scoreAttrs)
        scoreText.draw(
            at: CGPoint(x: badgeRect.midX - scoreSize.width / 2, y: badgeRect.maxY - scoreSize.height - 7),
            withAttributes: scoreAttrs
        )

        // Top right row: Confidence & Trend + Details toggle
        let contentX: CGFloat = 72
        let daysText = rating.trackedDays >= 1.0 ? String(format: "%.1fd", rating.trackedDays) : "<1d"
        let headerText = "Confidence: \(rating.confidence.rawValue) (\(daysText) · \(rating.totalSamples) samples)"
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        headerText.draw(at: CGPoint(x: contentX, y: 10), withAttributes: headerAttrs)

        let detailsLabel = isExpanded ? "Details ▴" : "Details ▾"
        let detailsAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let detailsSize = detailsLabel.size(withAttributes: detailsAttrs)
        detailsLabel.draw(
            at: CGPoint(x: bounds.width - detailsSize.width - 12, y: 10),
            withAttributes: detailsAttrs
        )

        let trendText = rating.trend.badgeText
        let trendColor: NSColor
        switch rating.trend {
        case .improving: trendColor = VectorIcons.statusColor(for: .stable)
        case .declining: trendColor = VectorIcons.statusColor(for: .dropImminent)
        case .steady: trendColor = NSColor.secondaryLabelColor
        case .building: trendColor = VectorIcons.statusColor(for: .tremor)
        }
        let trendAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: trendColor
        ]
        let trendSize = trendText.size(withAttributes: trendAttrs)
        let trendRect = CGRect(
            x: bounds.width - detailsSize.width - trendSize.width - 28,
            y: 9,
            width: trendSize.width + 10,
            height: trendSize.height + 3
        )
        let trendPath = NSBezierPath(roundedRect: trendRect, xRadius: 4, yRadius: 4)
        trendColor.withAlphaComponent(0.14).setFill()
        trendPath.fill()
        trendText.draw(at: CGPoint(x: trendRect.minX + 5, y: trendRect.minY + 1.5), withAttributes: trendAttrs)

        // Middle row: 4 pillar progress bars
        let pillars: [(String, Int, Bool)] = [
            ("Coverage", rating.coverageScore, rating.isRated),
            ("Stability", rating.stabilityScore, true),
            ("Signal", rating.signalScore, rating.isRated),
            ("Speed/RTT", rating.speedLatencyScore, rating.isRated)
        ]
        let availWidth = bounds.width - contentX - 12
        let colGap: CGFloat = 8
        let colWidth = (availWidth - colGap * 3) / 4.0
        let barLabelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]

        for (index, pillar) in pillars.enumerated() {
            let x = contentX + CGFloat(index) * (colWidth + colGap)
            pillar.0.draw(at: CGPoint(x: x, y: 30), withAttributes: barLabelAttrs)

            let valStr = pillar.2 ? "\(pillar.1)" : "--"
            let valAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
                .foregroundColor: pillar.2 ? NSColor.labelColor : NSColor.tertiaryLabelColor
            ]
            let valSize = valStr.size(withAttributes: valAttrs)
            valStr.draw(at: CGPoint(x: x + colWidth - valSize.width, y: 30), withAttributes: valAttrs)

            let trackRect = CGRect(x: x, y: 45, width: colWidth, height: 4)
            NSColor.separatorColor.withAlphaComponent(0.30).setFill()
            NSBezierPath(roundedRect: trackRect, xRadius: 2, yRadius: 2).fill()

            if pillar.2 {
                let fillWidth = max(2, colWidth * CGFloat(pillar.1) / 100.0)
                let fillRect = CGRect(x: x, y: 45, width: fillWidth, height: 4)
                colorForScore(pillar.1).setFill()
                NSBezierPath(roundedRect: fillRect, xRadius: 2, yRadius: 2).fill()
            }
        }

        // Bottom line: summary
        let summaryAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        (rating.summary as NSString).draw(
            in: CGRect(x: contentX, y: 56, width: availWidth, height: 15),
            withAttributes: summaryAttrs
        )
    }
}

@MainActor
private final class ScoreBreakdownView: NSView {
    private let textLabel = NSTextField(wrappingLabelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.30).cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35).cgColor

        textLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        textLabel.textColor = .secondaryLabelColor
        textLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textLabel)

        NSLayoutConstraint.activate([
            textLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            textLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            textLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            textLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(rating: WiFiRating?) {
        let confText = rating?.confidence.rawValue ?? "New"
        textLabel.stringValue =
            "How your 14-day Wi-Fi Score is weighted:\n" +
            "• Coverage (30%): Average vs weakest room baseline quality across your home.\n" +
            "• Stability (30%): Hourly link health buckets recorded passively as Tremor runs.\n" +
            "• Signal (20%) & Speed/RTT (20%): Room RSSI dBm, ping latency, and Speed Test throughput.\n" +
            "Confidence (\(confText)) matures automatically: New → Learning → Reliable (3d, 2+ rooms) → Established (7d, 3+ rooms)."
    }
}
