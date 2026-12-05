import AppKit
import CoreGraphics
import TremorCore

@MainActor
final class HeatMapWindowController: NSWindowController {
    private let controller: MonitorController

    private let ssidPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let optInCheckbox = NSButton(checkboxWithTitle: "Opt in for this SSID", target: nil, action: nil)
    private let detectButton = NSButton(title: "Detect SSID", target: nil, action: nil)
    private let addSSIDButton = NSButton(title: "+ Add SSID", target: nil, action: nil)

    private let addSSIDRow = NSStackView()
    private let newSSIDField = NSTextField()

    private let liveRadioLabel = NSTextField(labelWithString: "Wi-Fi: --")
    private let ratingCardView = WiFiRatingCardView()
    private let canvasView = HeatMapCanvasView()

    private let roomNameField = NSTextField()
    private let pinSampleButton = NSButton(title: "Pin & Sample", target: nil, action: nil)
    private let sampleNowButton = NSButton(title: "Sample Selected", target: nil, action: nil)
    private let removeSpotButton = NSButton(title: "Remove", target: nil, action: nil)
    private let baselineDetailLabel = NSTextField(labelWithString: "")

    private struct PopupEntry: Equatable {
        let ssid: String
        let title: String
    }

    private var pendingPosition: CGPoint = CGPoint(x: 0.5, y: 0.5)
    private var cachedPopupEntries: [PopupEntry] = []
    private var isSSIDMenuOpen: Bool = false

    init(controller: MonitorController) {
        self.controller = controller
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 540),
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
        let profiles = store.sortedProfiles
        let activeSSID = controller.selectedHeatMapSSID

        // Sync SSID popup only when menu is not open and items/selection actually changed
        if !isSSIDMenuOpen && RunLoop.current.currentMode != .eventTracking {
            let desiredEntries = profiles.map {
                PopupEntry(ssid: $0.ssid, title: ($0.isOptedIn ? "✓ " : "") + $0.ssid)
            }
            if desiredEntries != cachedPopupEntries || (desiredEntries.isEmpty && ssidPopup.numberOfItems == 0) {
                ssidPopup.removeAllItems()
                if desiredEntries.isEmpty {
                    ssidPopup.addItem(withTitle: "No Wi-Fi SSID detected yet")
                    ssidPopup.isEnabled = false
                } else {
                    ssidPopup.isEnabled = true
                    for entry in desiredEntries {
                        let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                        item.representedObject = entry.ssid
                        ssidPopup.menu?.addItem(item)
                    }
                }
                cachedPopupEntries = desiredEntries
            }

            if !desiredEntries.isEmpty {
                if let activeSSID,
                   let idx = profiles.firstIndex(where: { $0.ssid == activeSSID }),
                   ssidPopup.indexOfSelectedItem != idx {
                    ssidPopup.selectItem(at: idx)
                } else if ssidPopup.indexOfSelectedItem < 0 {
                    ssidPopup.selectItem(at: 0)
                }
            }
        }

        let currentProfile = activeSSID.flatMap { store.profiles[$0] }
        let isOptedIn = currentProfile?.isOptedIn ?? false

        optInCheckbox.isEnabled = (currentProfile != nil)
        optInCheckbox.state = isOptedIn ? .on : .off

        // Live Wi-Fi radio summary
        if let wifi = controller.currentWiFi {
            let ssidDisplay = wifi.ssid ?? "SSID hidden by macOS"
            let rateStr = wifi.linkRateMbps > 0 ? " · \(Int(wifi.linkRateMbps.rounded())) Mbps" : ""
            var coordStr = ""
            if let lat = wifi.latitude, let lon = wifi.longitude {
                coordStr = String(format: " · %.4f, %.4f", lat, lon)
            }
            liveRadioLabel.stringValue = "\(ssidDisplay) · \(wifi.rssiDbm) dBm · \(wifi.bandLabel)\(rateStr)\(coordStr)"
            detectButton.isHidden = (wifi.ssid != nil && wifi.latitude != nil)
            if wifi.ssid == nil {
                detectButton.title = "Unlock SSID"
            } else if wifi.latitude == nil {
                detectButton.title = "Save GPS"
            }
        } else {
            liveRadioLabel.stringValue = "No active Wi-Fi interface detected"
            detectButton.isHidden = !controller.canRequestLocationForSSID
            detectButton.title = "Unlock SSID"
        }

        // Update Wi-Fi rating card
        let activeRating = currentProfile.flatMap { controller.wifiRating(for: $0.ssid) }
        ratingCardView.update(rating: activeRating, ssid: currentProfile?.ssid, isOptedIn: isOptedIn)

        // Update canvas
        canvasView.update(
            profile: currentProfile,
            store: store,
            pendingPoint: isOptedIn ? pendingPosition : nil
        )

        // Controls enablement
        let hasSelection = (currentProfile?.activeSpotID != nil)
        roomNameField.isEnabled = isOptedIn
        pinSampleButton.isEnabled = isOptedIn
        sampleNowButton.isEnabled = isOptedIn && hasSelection
        removeSpotButton.isEnabled = isOptedIn && hasSelection

        // Baseline summary for selected room
        if !isOptedIn {
            baselineDetailLabel.stringValue = currentProfile == nil
                ? "Add or detect a Wi-Fi SSID to start mapping rooms (always opt-in; hotspots stay excluded)."
                : "Opt-in is OFF for '\(currentProfile!.ssid)'. Check 'Opt in for this SSID' above to track rooms & 14-day baselines."
        } else if let profile = currentProfile,
                  let activeID = profile.activeSpotID,
                  let spot = profile.spots.first(where: { $0.id == activeID }) {
            let base = store.baseline(for: spot)
            var parts: [String] = ["\(spot.name)"]
            if base.sampleCount > 0 {
                parts.append("14d median: \(Int(base.medianQuality.rounded()))%")
                if let rssi = base.medianRssiDbm {
                    parts.append("\(Int(rssi.rounded())) dBm")
                }
                if let rtt = base.medianLatencyMs {
                    parts.append("\(Int(rtt.rounded())) ms")
                }
                if let dl = base.medianDownloadMbps {
                    parts.append(String(format: "%.1f Mbps", dl))
                }
                parts.append("\(base.sampleCount) samples")
                if !base.isMature {
                    parts.append("(needs \(6 - base.sampleCount) more for anomaly alerts)")
                }
            } else {
                parts.append("No samples yet — click Sample Selected")
            }
            if let lat = spot.latitude, let lon = spot.longitude {
                parts.append(String(format: "%.4f, %.4f", lat, lon))
            }
            baselineDetailLabel.stringValue = parts.joined(separator: " · ")
        } else {
            baselineDetailLabel.stringValue = "Click anywhere on the floor grid, name a room (e.g. Living Room), and click Pin & Sample."
        }
    }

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

        // Row 1: SSID Selector + Opt-in + Add SSID
        ssidPopup.controlSize = .small
        ssidPopup.target = self
        ssidPopup.action = #selector(handleSSIDChanged)
        ssidPopup.setContentHuggingPriority(.defaultLow, for: .horizontal)

        optInCheckbox.controlSize = .small
        optInCheckbox.target = self
        optInCheckbox.action = #selector(handleOptInToggled)
        optInCheckbox.toolTip = "Only opted-in SSIDs record room spots and 14-day baselines"

        addSSIDButton.bezelStyle = .rounded
        addSSIDButton.controlSize = .small
        addSSIDButton.target = self
        addSSIDButton.action = #selector(handleToggleAddSSID)

        let topRow = NSStackView(views: [ssidPopup, optInCheckbox, addSSIDButton])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8
        topRow.translatesAutoresizingMaskIntoConstraints = false

        // Optional add SSID input row
        newSSIDField.controlSize = .small
        newSSIDField.placeholderString = "Enter Wi-Fi SSID (e.g. HomeFiber_5G)"
        newSSIDField.target = self
        newSSIDField.action = #selector(handleCommitNewSSID)

        let addConfirmBtn = NSButton(title: "Add", target: self, action: #selector(handleCommitNewSSID))
        addConfirmBtn.bezelStyle = .rounded
        addConfirmBtn.controlSize = .small

        addSSIDRow.orientation = .horizontal
        addSSIDRow.spacing = 6
        addSSIDRow.addArrangedSubview(newSSIDField)
        addSSIDRow.addArrangedSubview(addConfirmBtn)
        addSSIDRow.isHidden = true

        // Row 2: Live Wi-Fi radio + Detect button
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

        // Rating summary card
        ratingCardView.translatesAutoresizingMaskIntoConstraints = false
        ratingCardView.heightAnchor.constraint(equalToConstant: 78).isActive = true

        // Center floor-plan heat map canvas
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.heightAnchor.constraint(equalToConstant: 248).isActive = true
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

        // Bottom controls row
        roomNameField.controlSize = .small
        roomNameField.placeholderString = "Room name (e.g. Living Room)"

        pinSampleButton.bezelStyle = .rounded
        pinSampleButton.controlSize = .small
        pinSampleButton.target = self
        pinSampleButton.action = #selector(handlePinAndSample)

        sampleNowButton.bezelStyle = .rounded
        sampleNowButton.controlSize = .small
        sampleNowButton.target = self
        sampleNowButton.action = #selector(handleSampleSelected)

        removeSpotButton.bezelStyle = .rounded
        removeSpotButton.controlSize = .small
        removeSpotButton.target = self
        removeSpotButton.action = #selector(handleRemoveSelected)

        let controlsRow = NSStackView(views: [roomNameField, pinSampleButton, sampleNowButton, removeSpotButton])
        controlsRow.orientation = .horizontal
        controlsRow.alignment = .centerY
        controlsRow.spacing = 6

        baselineDetailLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        baselineDetailLabel.textColor = .secondaryLabelColor
        baselineDetailLabel.lineBreakMode = .byTruncatingTail

        rootStack.addArrangedSubview(topRow)
        rootStack.addArrangedSubview(addSSIDRow)
        rootStack.addArrangedSubview(radioRow)
        rootStack.addArrangedSubview(ratingCardView)
        rootStack.addArrangedSubview(canvasView)
        rootStack.addArrangedSubview(controlsRow)
        rootStack.addArrangedSubview(baselineDetailLabel)

        NSLayoutConstraint.activate([
            topRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            addSSIDRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            radioRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            ratingCardView.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            canvasView.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            controlsRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            baselineDetailLabel.widthAnchor.constraint(equalTo: rootStack.widthAnchor)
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
        let resolvedSSID: String?
        if let rep = ssidPopup.selectedItem?.representedObject as? String {
            resolvedSSID = rep
        } else {
            let idx = ssidPopup.indexOfSelectedItem
            resolvedSSID = (idx >= 0 && idx < cachedPopupEntries.count) ? cachedPopupEntries[idx].ssid : nil
        }

        if let ssid = resolvedSSID {
            controller.selectHeatMapSSID(ssid)
            refreshUI()
        }
    }

    @objc private func handleOptInToggled() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        controller.setSSIDOptIn(ssid: ssid, enabled: optInCheckbox.state == .on)
        refreshUI()
    }

    @objc private func handleToggleAddSSID() {
        let willShow = addSSIDRow.isHidden
        setAddSSIDRowVisible(willShow)
        if willShow {
            window?.makeFirstResponder(newSSIDField)
        }
    }

    @objc private func handleCommitNewSSID() {
        let name = newSSIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        controller.addAndSelectSSID(name)
        newSSIDField.stringValue = ""
        setAddSSIDRowVisible(false)
        refreshUI()
    }

    private func setAddSSIDRowVisible(_ visible: Bool) {
        guard addSSIDRow.isHidden == visible else { return }
        addSSIDRow.isHidden = !visible
        guard let window else { return }
        var frame = window.frame
        let delta: CGFloat = visible ? 30 : -30
        frame.origin.y -= delta
        frame.size.height += delta
        window.setFrame(frame, display: true, animate: false)
    }

    @objc private func handleDetectSSIDClick() {
        controller.requestLocationAndSSIDAccess()
        refreshUI()
    }

    @objc private func handlePinAndSample() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        let name = roomNameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        controller.addAndSampleRoomSpot(
            ssid: ssid,
            name: name,
            x: pendingPosition.x,
            y: pendingPosition.y
        )
        roomNameField.stringValue = ""
        refreshUI()
    }

    @objc private func handleSampleSelected() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        controller.sampleActiveRoomSpot(ssid: ssid)
        refreshUI()
    }

    @objc private func handleRemoveSelected() {
        guard let ssid = controller.selectedHeatMapSSID else { return }
        controller.deleteActiveRoomSpot(ssid: ssid)
        refreshUI()
    }
}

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
            let dist = hypot(local.x - pt.x, local.y - pt.y)
            if dist <= 18 {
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
        let wellPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        let bgColor = isDark ? NSColor(white: 0.08, alpha: 0.72) : NSColor(white: 0.96, alpha: 0.90)
        bgColor.setFill()
        wellPath.fill()
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        wellPath.lineWidth = 1.0
        wellPath.stroke()

        ctx.saveGState()
        wellPath.addClip()

        // Architectural room grid
        let cols = 6
        let rows = 4
        NSColor.separatorColor.withAlphaComponent(isDark ? 0.16 : 0.22).setStroke()
        for c in 1..<cols {
            let x = bounds.width * CGFloat(c) / CGFloat(cols)
            let line = NSBezierPath()
            line.move(to: CGPoint(x: x, y: 0))
            line.line(to: CGPoint(x: x, y: bounds.height))
            line.lineWidth = 0.75
            line.stroke()
        }
        for r in 1..<rows {
            let y = bounds.height * CGFloat(r) / CGFloat(rows)
            let line = NSBezierPath()
            line.move(to: CGPoint(x: 0, y: y))
            line.line(to: CGPoint(x: bounds.width, y: y))
            line.lineWidth = 0.75
            line.stroke()
        }

        let isOptedIn = profile?.isOptedIn ?? false
        let spots = profile?.spots ?? []
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        // Radial heat zones
        for spot in spots {
            let center = viewPoint(for: spot)
            let score = spot.latestMeasurement?.qualityScore
            let color = colorForQuality(score)
            let radius: CGFloat = 78
            let colors = [
                color.withAlphaComponent(isOptedIn ? 0.34 : 0.12).cgColor,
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

        // Pending target crosshair when opted in
        if isOptedIn, let pending = pendingPoint {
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

        // Room pins and labels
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
                    if let rssi = m.rssiDbm {
                        tagText += " · \(spotGrade) · \(m.qualityScore)% (\(rssi) dBm)"
                    } else {
                        tagText += " · \(spotGrade) · \(m.qualityScore)%"
                    }
                } else {
                    tagText += " · \(spotGrade)"
                }
            } else if let m = latest {
                if let rssi = m.rssiDbm {
                    tagText += " · \(m.qualityScore)% (\(rssi) dBm)"
                } else {
                    tagText += " · \(m.qualityScore)%"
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
            NSColor.controlBackgroundColor.withAlphaComponent(0.86).setFill()
            pillPath.fill()
            NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
            pillPath.lineWidth = 0.7
            pillPath.stroke()
            tagText.draw(at: CGPoint(x: pillRect.minX + 5, y: pillRect.minY + 2), withAttributes: attrs)
        }

        // Bottom hint or opt-out overlay
        if !isOptedIn {
            NSColor.windowBackgroundColor.withAlphaComponent(0.60).setFill()
            bounds.fill()

            let message = profile == nil
                ? "Add or select a Wi-Fi SSID above to map rooms"
                : "Tracking is OFF for '\(profile!.ssid)'\nCheck 'Opt in for this SSID' above to map rooms & 14-day baselines."
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
            let textSize = (message as NSString).boundingRect(
                with: CGSize(width: bounds.width - 40, height: 80),
                options: [.usesLineFragmentOrigin],
                attributes: attrs
            )
            (message as NSString).draw(
                in: CGRect(
                    x: 20,
                    y: bounds.midY - textSize.height / 2,
                    width: bounds.width - 40,
                    height: textSize.height + 4
                ),
                withAttributes: attrs
            )
        } else {
            let hint = "Click grid to place target · Drag pins to rearrange"
            let hintAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.5, weight: .regular),
                .foregroundColor: NSColor.tertiaryLabelColor
            ]
            hint.draw(at: CGPoint(x: 10, y: bounds.height - 18), withAttributes: hintAttrs)
        }

        ctx.restoreGState()
    }
}

@MainActor
private final class WiFiRatingCardView: NSView {
    private var rating: WiFiRating?
    private var ssid: String?
    private var isOptedIn: Bool = false

    override var isFlipped: Bool { true }

    func update(rating: WiFiRating?, ssid: String?, isOptedIn: Bool) {
        self.rating = rating
        self.ssid = ssid
        self.isOptedIn = isOptedIn
        needsDisplay = true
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

        guard isOptedIn, let rating else {
            let title: String
            if let ssid {
                title = "Wi-Fi Score is paused for '\(ssid)' — opt in above to build a 14-day home rating"
            } else {
                title = "Select or add a Wi-Fi SSID to build an evolving 14-day Wi-Fi Score"
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            let size = title.size(withAttributes: attrs)
            title.draw(
                at: CGPoint(x: max(12, (bounds.width - size.width) / 2), y: (bounds.height - size.height) / 2),
                withAttributes: attrs
            )
            return
        }

        let accent = colorForScore(rating.overallScore)

        // Left: Grade badge
        let badgeRect = CGRect(x: 10, y: 10, width: 48, height: 58)
        let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8)
        accent.withAlphaComponent(0.16).setFill()
        badgePath.fill()
        accent.withAlphaComponent(0.45).setStroke()
        badgePath.lineWidth = 1
        badgePath.stroke()

        let gradeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20, weight: .bold),
            .foregroundColor: accent
        ]
        let gradeText = rating.grade.rawValue
        let gradeSize = gradeText.size(withAttributes: gradeAttrs)
        gradeText.draw(
            at: CGPoint(x: badgeRect.midX - gradeSize.width / 2, y: badgeRect.minY + 8),
            withAttributes: gradeAttrs
        )

        let scoreText = "\(rating.overallScore)/100"
        let scoreAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let scoreSize = scoreText.size(withAttributes: scoreAttrs)
        scoreText.draw(
            at: CGPoint(x: badgeRect.midX - scoreSize.width / 2, y: badgeRect.maxY - scoreSize.height - 7),
            withAttributes: scoreAttrs
        )

        // Top right row: Confidence & Trend chips
        let contentX: CGFloat = 68
        let daysText = rating.trackedDays >= 1.0
            ? String(format: "%.1fd", rating.trackedDays)
            : "<1d"
        let headerText = "Confidence: \(rating.confidence.rawValue) (\(daysText) · \(rating.totalSamples) samples)"
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]
        headerText.draw(at: CGPoint(x: contentX, y: 10), withAttributes: headerAttrs)

        let trendText = rating.trend.badgeText
        let trendColor: NSColor
        switch rating.trend {
        case .improving: trendColor = VectorIcons.statusColor(for: .stable)
        case .declining: trendColor = VectorIcons.statusColor(for: .dropImminent)
        case .steady: trendColor = NSColor.secondaryLabelColor
        case .building: trendColor = VectorIcons.statusColor(for: .tremor)
        }
        let trendAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: trendColor
        ]
        let trendSize = trendText.size(withAttributes: trendAttrs)
        let trendRect = CGRect(
            x: bounds.width - trendSize.width - 20,
            y: 9,
            width: trendSize.width + 10,
            height: trendSize.height + 3
        )
        let trendPath = NSBezierPath(roundedRect: trendRect, xRadius: 4, yRadius: 4)
        trendColor.withAlphaComponent(0.14).setFill()
        trendPath.fill()
        trendText.draw(at: CGPoint(x: trendRect.minX + 5, y: trendRect.minY + 1.5), withAttributes: trendAttrs)

        // Middle row: 4 pillar progress bars
        let pillars: [(String, Int)] = [
            ("Coverage", rating.coverageScore),
            ("Stability", rating.stabilityScore),
            ("Signal", rating.signalScore),
            ("Speed/RTT", rating.speedLatencyScore)
        ]
        let availWidth = bounds.width - contentX - 12
        let colGap: CGFloat = 8
        let colWidth = (availWidth - colGap * 3) / 4.0
        let barLabelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let barValAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]

        for (index, pillar) in pillars.enumerated() {
            let x = contentX + CGFloat(index) * (colWidth + colGap)
            pillar.0.draw(at: CGPoint(x: x, y: 29), withAttributes: barLabelAttrs)

            let valStr = "\(pillar.1)"
            let valSize = valStr.size(withAttributes: barValAttrs)
            valStr.draw(at: CGPoint(x: x + colWidth - valSize.width, y: 29), withAttributes: barValAttrs)

            let trackRect = CGRect(x: x, y: 44, width: colWidth, height: 4)
            NSColor.separatorColor.withAlphaComponent(0.30).setFill()
            NSBezierPath(roundedRect: trackRect, xRadius: 2, yRadius: 2).fill()

            let fillWidth = max(2, colWidth * CGFloat(pillar.1) / 100.0)
            let fillRect = CGRect(x: x, y: 44, width: fillWidth, height: 4)
            colorForScore(pillar.1).setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: 2, yRadius: 2).fill()
        }

        // Bottom line: summary
        let summaryAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let summaryRect = CGRect(x: contentX, y: 54, width: availWidth, height: 15)
        (rating.summary as NSString).draw(
            in: summaryRect,
            withAttributes: summaryAttrs
        )
    }
}
