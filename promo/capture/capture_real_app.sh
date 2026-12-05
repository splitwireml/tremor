#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="$REPO_ROOT/promo/assets/shots"
TMP_PKG="/tmp/tremor-promo-snapshot"

rm -rf "$TMP_PKG"
mkdir -p "$TMP_PKG/Sources/PromoSnap" "$OUT_DIR"

cp "$REPO_ROOT/Sources/TremorApp/"*.swift "$TMP_PKG/Sources/PromoSnap/"
rm -f "$TMP_PKG/Sources/PromoSnap/main.swift"

cat > "$TMP_PKG/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PromoSnap",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "$REPO_ROOT")
    ],
    targets: [
        .executableTarget(
            name: "PromoSnap",
            dependencies: [
                .product(name: "TremorCore", package: "network-tool")
            ]
        )
    ]
)
EOF

cat >> "$TMP_PKG/Sources/PromoSnap/MonitorController.swift" <<'EOF'

extension MonitorController {
    func applyPromoFixture(
        settings: MonitorSettings? = nil,
        samples: [ProbeSample],
        prediction: DropPrediction,
        isSimulatingTunnel: Bool = false,
        simulationStep: Int = 0,
        activeInterfaceLabel: String = "Wi-Fi",
        activeMethod: ProbeMethod = .icmp,
        speedTestState: SpeedTestState = .idle,
        dataUsage: DataUsageSnapshot,
        currentWiFi: WiFiSignalReading?,
        heatMapStore: WiFiHeatMapStore,
        selectedHeatMapSSID: String?,
        residentMemoryMB: Double = 18.4,
        lastAutoRoomSampleDate: Date? = Date().addingTimeInterval(-18)
    ) {
        if let settings {
            self.settings = settings
        }
        self.samples = samples
        self.prediction = prediction
        self.isPaused = false
        self.isSimulatingTunnel = isSimulatingTunnel
        self.simulationStep = simulationStep
        self.activeInterfaceLabel = activeInterfaceLabel
        self.pathSatisfied = true
        self.activeMethod = activeMethod
        self.speedTestState = speedTestState
        self.dataUsage = dataUsage
        self.currentWiFi = currentWiFi
        self.heatMapStore = heatMapStore
        self.selectedHeatMapSSID = selectedHeatMapSSID
        self.residentMemoryMB = residentMemoryMB
        self.lastAutoRoomSampleDate = lastAutoRoomSampleDate
    }
}
EOF

cat >> "$TMP_PKG/Sources/PromoSnap/HeatMapWindowController.swift" <<'EOF'

extension HeatMapWindowController {
    func configurePromoMode(floorMap: Bool, scoreExpanded: Bool, windowSize: NSSize) -> NSView? {
        modeSegment.selectedSegment = floorMap ? 1 : 0
        isScoreDetailsExpanded = scoreExpanded
        if let win = window {
            win.appearance = NSAppearance(named: .darkAqua)
            win.backgroundColor = NSColor(srgbRed: 0.115, green: 0.128, blue: 0.160, alpha: 1.0)
            win.setContentSize(windowSize)
        }
        window?.contentView?.layoutSubtreeIfNeeded()
        refreshUI()
        if let effect = window?.contentView as? NSVisualEffectView {
            effect.material = .popover
            effect.appearance = NSAppearance(named: .darkAqua)
        }
        window?.contentView?.layoutSubtreeIfNeeded()
        return window?.contentView
    }
}
EOF

cat >> "$TMP_PKG/Sources/PromoSnap/HUDToastController.swift" <<'EOF'

extension HUDToastController {
    func makePromoSnapshotView(event: AlertEvent) -> NSView {
        let title: String
        let subtitle: String
        let state: SignalState
        switch event {
        case .dropImminent(let prediction):
            title = "Heads up — signal fading"
            let reason = prediction.reasons.first ?? "Latency rising fast"
            subtitle = "\(reason) · save your work before drop"
            state = .dropImminent
        case .connectionLost:
            title = "Signal dropped"
            subtitle = "You're offline · Tremor will watch for recovery"
            state = .offline
        case .connectionRestored(let currentMs):
            title = "Back online!"
            subtitle = "Connection settled at \(Int(currentMs.rounded())) ms"
            state = .stable
        case .roomAnomaly(let alert):
            title = "Unusual drop in \(alert.roomName)"
            subtitle = alert.summary
            state = .tremor
        case .appUpdated(let version):
            title = "Updated to Tremor v\(version)"
            subtitle = "Restarted cleanly with the latest release"
            state = .stable
        case .updateAvailable(let version):
            title = "Tremor v\(version) ready"
            subtitle = "Will restart when idle or click Restart in Settings"
            state = .stable
        }

        let width: CGFloat = 356
        let minHeight: CGFloat = 64
        let p = ensurePanel(width: width, height: minHeight)
        let finalHeight = rebuildContent(
            panel: p,
            title: title,
            subtitle: subtitle,
            state: state,
            width: width,
            minHeight: minHeight
        )
        let view = p.contentView!
        if let effect = view as? NSVisualEffectView {
            effect.material = .underWindowBackground
            effect.appearance = NSAppearance(named: .darkAqua)
        }
        view.frame = NSRect(x: 0, y: 0, width: width, height: finalHeight)
        return view
    }
}
EOF

cat > "$TMP_PKG/Sources/PromoSnap/main.swift" <<'EOF'
import AppKit
import CoreGraphics
import Foundation
import TremorCore

@MainActor
private func savePNG(_ imageRep: NSBitmapImageRep, to path: String) throws {
    guard let data = imageRep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "PromoSnap", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
}

@MainActor
private func renderViewToRetinaPNG(
    _ contentView: NSView,
    size: NSSize,
    backingColor: NSColor,
    cornerRadius: CGFloat,
    borderColor: NSColor?,
    scale: Int = 2,
    to path: String
) throws {
    let container = NSView(frame: NSRect(origin: .zero, size: size))
    container.appearance = NSAppearance(named: .darkAqua)
    container.wantsLayer = true
    container.layer?.backgroundColor = backingColor.cgColor
    container.layer?.cornerRadius = cornerRadius
    container.layer?.masksToBounds = cornerRadius > 0
    if let borderColor {
        container.layer?.borderWidth = 1.0
        container.layer?.borderColor = borderColor.cgColor
    }

    contentView.frame = container.bounds
    contentView.autoresizingMask = [.width, .height]
    container.addSubview(contentView)

    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = backingColor
    window.isOpaque = false
    window.contentView = container

    container.layoutSubtreeIfNeeded()
    container.displayIfNeeded()

    let pxW = Int(ceil(size.width)) * scale
    let pxH = Int(ceil(size.height)) * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "PromoSnap", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create bitmap"])
    }
    rep.size = size
    container.cacheDisplay(in: container.bounds, to: rep)
    try savePNG(rep, to: path)
}

@MainActor
private func renderMenuBarPill(
    samples: [ProbeSample],
    state: SignalState,
    label: String,
    scale: Int = 3,
    to path: String
) throws {
    let size = NSSize(width: 126, height: 28)
    let pxW = Int(size.width) * scale
    let pxH = Int(size.height) * scale

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "PromoSnap", code: 3)
    }
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "PromoSnap", code: 4)
    }
    NSGraphicsContext.current = ctx
    NSAppearance.current = NSAppearance(named: .darkAqua)

    let bounds = NSRect(origin: .zero, size: size)
    let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
    NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 0.96).setFill()
    bg.fill()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    bg.lineWidth = 1.0
    bg.stroke()

    let sparkImg = VectorIcons.menuBarImage(samples: samples, state: state, mode: .sparklineAndMs)
    let drawImg: NSImage
    if sparkImg.isTemplate {
        let tinted = NSImage(size: sparkImg.size, flipped: false) { r in
            sparkImg.draw(in: r)
            NSColor.white.withAlphaComponent(0.95).set()
            r.fill(using: .sourceAtop)
            return true
        }
        drawImg = tinted
    } else {
        drawImg = sparkImg
    }

    let imgRect = NSRect(x: 11, y: (size.height - 18) / 2, width: 34, height: 18)
    drawImg.draw(in: imgRect)

    let textColor: NSColor = (state == .stable || state == .calibrating)
        ? NSColor.white.withAlphaComponent(0.95)
        : VectorIcons.statusColor(for: state)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold),
        .foregroundColor: textColor
    ]
    let str = NSAttributedString(string: label, attributes: attrs)
    let strSize = str.size()
    str.draw(at: NSPoint(x: imgRect.maxX + 6, y: (size.height - strSize.height) / 2 + 0.5))

    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    try savePNG(rep, to: path)
}

@MainActor
private func buildHeatMapFixture(now: Date) -> WiFiHeatMapStore {
    var store = WiFiHeatMapStore()
    let ssid = "HomeFiber-5G"
    store.registerSeenSSID(ssid, at: now.addingTimeInterval(-10 * 86_400))
    store.setOptIn(ssid: ssid, enabled: true, at: now.addingTimeInterval(-10 * 86_400))

    struct RoomSeed {
        let name: String
        let x: Double
        let y: Double
        let bssid: String
        let rssi: Int
        let rtt: Double
        let dl: Double
        let link: Double
        let count: Int
    }

    let seeds: [RoomSeed] = [
        RoomSeed(name: "Office", x: 0.24, y: 0.28, bssid: "AA:BB:CC:11:22:01", rssi: -46, rtt: 14, dl: 438, link: 1200, count: 22),
        RoomSeed(name: "Living Room", x: 0.72, y: 0.30, bssid: "AA:BB:CC:11:22:01", rssi: -52, rtt: 18, dl: 362, link: 1040, count: 18),
        RoomSeed(name: "Kitchen", x: 0.30, y: 0.74, bssid: "AA:BB:CC:11:22:02", rssi: -62, rtt: 24, dl: 245, link: 720, count: 16),
        RoomSeed(name: "Bedroom", x: 0.76, y: 0.76, bssid: "AA:BB:CC:11:22:02", rssi: -70, rtt: 34, dl: 138, link: 433, count: 14)
    ]

    var officeID: UUID?
    for seed in seeds {
        let spot = store.addSpot(
            ssid: ssid,
            name: seed.name,
            x: seed.x,
            y: seed.y,
            bssid: seed.bssid,
            at: now.addingTimeInterval(-10 * 86_400)
        )
        if seed.name == "Office" { officeID = spot.id }

        for i in 0..<seed.count {
            let progress = Double(i) / Double(max(1, seed.count - 1))
            let ts = now.addingTimeInterval(-(10.0 * (1.0 - progress)) * 86_400 - 180)
            let rssiJitter = ((i % 3) - 1)
            let rttJitter = Double((i % 4) - 1) * 1.2
            let dlJitter = Double((i % 5) - 2) * 4.0
            let rssi = seed.rssi + rssiJitter
            let rtt = max(8.0, seed.rtt + rttJitter)
            let dl = max(20.0, seed.dl + dlJitter)
            let q = WiFiHeatMapStore.computeQualityScore(
                rssiDbm: rssi,
                latencyMs: rtt,
                downloadMbps: dl,
                linkRateMbps: seed.link
            )
            let m = RoomMeasurement(
                timestamp: ts,
                rssiDbm: rssi,
                latencyMs: rtt,
                downloadMbps: dl,
                linkRateMbps: seed.link,
                qualityScore: q
            )
            store.recordMeasurement(
                ssid: ssid,
                spotID: spot.id,
                measurement: m,
                bssid: seed.bssid,
                now: ts
            )
        }
    }

    if let officeID {
        store.setActiveSpot(ssid: ssid, spotID: officeID)
    }

    // Populate 10 days of calm hourly health buckets (~97% stable)
    for hourOffset in 0..<180 {
        let tickDate = now.addingTimeInterval(-Double(hourOffset) * 3600)
        for t in 0..<12 {
            let state: SignalState = (hourOffset % 47 == 0 && t == 0) ? .tremor : .stable
            store.recordNetworkHealthTick(ssid: ssid, state: state, at: tickDate)
        }
    }

    return store
}

@MainActor
private func runPromoCapture(outputDir: String) throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.appearance = NSAppearance(named: .darkAqua)

    let now = Date()
    let baseSettings = MonitorSettings(
        targetHost: "1.1.1.1",
        probeMode: .auto,
        intervalSeconds: 1.0,
        sensitivity: .balanced,
        menuBarDisplayMode: .sparklineAndMs,
        alertStyle: .floatingToast,
        soundEnabled: false,
        alertCooldownSeconds: 45.0,
        autoUpdateEnabled: true,
        hasCompletedOnboarding: true
    )

    let liveWiFi = WiFiSignalReading(
        ssid: "HomeFiber-5G",
        bssid: "AA:BB:CC:11:22:01",
        rssiDbm: -46,
        noiseDbm: -92,
        linkRateMbps: 1200,
        bandLabel: "5 GHz"
    )
    let heatMap = buildHeatMapFixture(now: now)

    // 1. Calm baseline trace (48 samples)
    var calmAnalyzer = SeismographAnalyzer(capacity: 120, sensitivity: .balanced, alertCooldownSeconds: 45)
    let calmRtts: [Double] = [
        18, 19, 17, 18, 20, 18, 17, 19, 18, 18, 19, 17,
        18, 21, 19, 18, 17, 18, 19, 18, 17, 19, 18, 18,
        20, 18, 17, 19, 18, 17, 18, 19, 18, 17, 18, 20,
        19, 18, 17, 18, 19, 18, 17, 18, 19, 18, 17, 18
    ]
    var calmPrediction = DropPrediction.initial
    for (idx, rtt) in calmRtts.enumerated() {
        let s = ProbeSample(
            timestamp: now.addingTimeInterval(-Double(calmRtts.count - idx)),
            rttMs: rtt,
            sequence: UInt16(idx + 1),
            method: .icmp,
            bytesSent: 28,
            bytesReceived: 48
        )
        calmPrediction = calmAnalyzer.ingest(s, networkPathSatisfied: true, bypassCooldown: false).prediction
    }
    let calmSamples = calmAnalyzer.history.elements

    let stableUsage = DataUsageSnapshot(
        receivedBytes: 1_180_000_000,
        sentBytes: 240_000_000,
        appProbeBytes: 64_200,
        appSpeedTestBytes: 0,
        elapsedSeconds: 872,
        isRunning: true
    )

    let controller = MonitorController()
    controller.applyPromoFixture(
        settings: baseSettings,
        samples: calmSamples,
        prediction: calmPrediction,
        dataUsage: stableUsage,
        currentWiFi: liveWiFi,
        heatMapStore: heatMap,
        selectedHeatMapSSID: "HomeFiber-5G"
    )

    let popoverBacking = NSColor(srgbRed: 0.115, green: 0.128, blue: 0.160, alpha: 1.0)
    let popoverBorder = NSColor.white.withAlphaComponent(0.11)

    // Capture menubar_stable.png
    try renderMenuBarPill(
        samples: calmSamples,
        state: .stable,
        label: "18ms",
        to: "\(outputDir)/menubar_stable.png"
    )

    // Capture popover_stable.png
    let popoverVC = PopoverViewController(controller: controller)
    _ = popoverVC.view
    popoverVC.refreshUI()
    try renderViewToRetinaPNG(
        popoverVC.view,
        size: popoverVC.fittingPopoverSize(),
        backingColor: popoverBacking,
        cornerRadius: 14,
        borderColor: popoverBorder,
        to: "\(outputDir)/popover_stable.png"
    )

    // 2. Tunnel simulation -> Tremor (step 7: up to 136 ms)
    var tunnelAnalyzer = calmAnalyzer
    var tremorPred = calmPrediction
    for stepIdx in 0..<7 {
        let rtt = TunnelSimulator.sequenceRttsMs[stepIdx]
        let s = ProbeSample(
            timestamp: now.addingTimeInterval(Double(stepIdx + 1)),
            rttMs: rtt,
            sequence: UInt16(100 + stepIdx),
            method: .simulated
        )
        tremorPred = tunnelAnalyzer.ingest(s, networkPathSatisfied: true, bypassCooldown: true).prediction
    }
    controller.applyPromoFixture(
        samples: tunnelAnalyzer.history.elements,
        prediction: tremorPred,
        isSimulatingTunnel: false,
        simulationStep: 7,
        activeMethod: .icmp,
        dataUsage: stableUsage,
        currentWiFi: liveWiFi,
        heatMapStore: heatMap,
        selectedHeatMapSSID: "HomeFiber-5G"
    )
    popoverVC.refreshUI()
    try renderViewToRetinaPNG(
        popoverVC.view,
        size: popoverVC.fittingPopoverSize(),
        backingColor: popoverBacking,
        cornerRadius: 14,
        borderColor: VectorIcons.statusColor(for: .tremor).withAlphaComponent(0.28),
        to: "\(outputDir)/popover_tremor.png"
    )

    // 3. Tunnel simulation -> Drop Imminent (step 8..9: 194 ms, 250 ms)
    var dropPred = tremorPred
    for stepIdx in 7..<9 {
        let rtt = TunnelSimulator.sequenceRttsMs[stepIdx]
        let s = ProbeSample(
            timestamp: now.addingTimeInterval(Double(stepIdx + 1)),
            rttMs: rtt,
            sequence: UInt16(100 + stepIdx),
            method: .icmp
        )
        dropPred = tunnelAnalyzer.ingest(s, networkPathSatisfied: true, bypassCooldown: true).prediction
    }
    let dropSamples = tunnelAnalyzer.history.elements
    controller.applyPromoFixture(
        samples: dropSamples,
        prediction: dropPred,
        isSimulatingTunnel: false,
        simulationStep: 9,
        activeMethod: .icmp,
        dataUsage: stableUsage,
        currentWiFi: liveWiFi,
        heatMapStore: heatMap,
        selectedHeatMapSSID: "HomeFiber-5G"
    )
    popoverVC.refreshUI()
    try renderViewToRetinaPNG(
        popoverVC.view,
        size: popoverVC.fittingPopoverSize(),
        backingColor: popoverBacking,
        cornerRadius: 14,
        borderColor: VectorIcons.statusColor(for: .dropImminent).withAlphaComponent(0.35),
        to: "\(outputDir)/popover_drop.png"
    )

    // Capture menubar_drop.png
    try renderMenuBarPill(
        samples: dropSamples,
        state: .dropImminent,
        label: "250ms",
        to: "\(outputDir)/menubar_drop.png"
    )

    // 4. Speed test completed state
    let speedUsage = DataUsageSnapshot(
        receivedBytes: 1_386_000_000,
        sentBytes: 334_000_000,
        appProbeBytes: 64_800,
        appSpeedTestBytes: 83_200,
        elapsedSeconds: 908,
        isRunning: true
    )
    let speedResult = SpeedTestResult(
        downloadMbps: 412.4,
        uploadMbps: 186.8,
        downloadBytes: 206_000_000,
        uploadBytes: 93_400_000,
        durationSeconds: 8.1
    )
    controller.applyPromoFixture(
        samples: calmSamples,
        prediction: calmPrediction,
        activeMethod: .icmp,
        speedTestState: .completed(speedResult),
        dataUsage: speedUsage,
        currentWiFi: liveWiFi,
        heatMapStore: heatMap,
        selectedHeatMapSSID: "HomeFiber-5G"
    )
    popoverVC.refreshUI()
    try renderViewToRetinaPNG(
        popoverVC.view,
        size: popoverVC.fittingPopoverSize(),
        backingColor: popoverBacking,
        cornerRadius: 14,
        borderColor: popoverBorder,
        to: "\(outputDir)/popover_speed.png"
    )

    // 5. Real HUD Toast banner
    let hudController = HUDToastController()
    let hudPreview = DropPrediction(
        state: .dropImminent,
        riskScore: 88,
        currentMs: 250,
        baselineMs: 18,
        deltaMs: 232,
        jitterMs: 38,
        slopeMsPerSample: 46,
        lossPercent: 0,
        consecutiveTimeouts: 0,
        reasons: ["RTT +232 ms above baseline"]
    )
    let hudView = hudController.makePromoSnapshotView(event: .dropImminent(hudPreview))
    try renderViewToRetinaPNG(
        hudView,
        size: hudView.frame.size,
        backingColor: NSColor(srgbRed: 0.09, green: 0.11, blue: 0.14, alpha: 1.0),
        cornerRadius: 14,
        borderColor: VectorIcons.statusColor(for: .dropImminent).withAlphaComponent(0.45),
        to: "\(outputDir)/hud_drop.png"
    )

    // 6. Real HeatMapWindowController — Rooms Mode & Floor Map Mode
    controller.applyPromoFixture(
        samples: calmSamples,
        prediction: calmPrediction,
        speedTestState: .idle,
        dataUsage: stableUsage,
        currentWiFi: liveWiFi,
        heatMapStore: heatMap,
        selectedHeatMapSSID: "HomeFiber-5G"
    )
    let roomsSize = NSSize(width: 680, height: 560)
    let heatMapRoomsWC = HeatMapWindowController(controller: controller)
    let windowBacking = NSColor(srgbRed: 0.115, green: 0.128, blue: 0.160, alpha: 1.0)

    if let content = heatMapRoomsWC.configurePromoMode(floorMap: false, scoreExpanded: false, windowSize: roomsSize) {
        try renderViewToRetinaPNG(
            content,
            size: roomsSize,
            backingColor: windowBacking,
            cornerRadius: 0,
            borderColor: nil,
            to: "\(outputDir)/heatmap_rooms.png"
        )
    }

    let floorSize = NSSize(width: 680, height: 630)
    let heatMapFloorWC = HeatMapWindowController(controller: controller)
    if let content = heatMapFloorWC.configurePromoMode(floorMap: true, scoreExpanded: true, windowSize: floorSize) {
        try renderViewToRetinaPNG(
            content,
            size: floorSize,
            backingColor: windowBacking,
            cornerRadius: 0,
            borderColor: nil,
            to: "\(outputDir)/heatmap_floor.png"
        )
    }

    print("Captured all 9 Retina screenshots to \(outputDir)")
}

@MainActor
private func mainEntry() {
    let args = CommandLine.arguments
    guard args.count >= 2 else {
        fputs("Usage: PromoSnap <output_dir>\n", stderr)
        exit(1)
    }
    do {
        try runPromoCapture(outputDir: args[1])
    } catch {
        fputs("PromoSnap error: \(error)\n", stderr)
        exit(1)
    }
}

mainEntry()
EOF

cd "$TMP_PKG"
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/PromoSnap"
"$BIN_PATH" "$OUT_DIR"
ls -lh "$OUT_DIR"
