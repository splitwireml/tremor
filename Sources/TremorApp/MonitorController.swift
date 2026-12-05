import AppKit
import Darwin
import Foundation
import Network
import ServiceManagement
import TremorCore

enum SpeedTestState: Equatable {
    case idle
    case running(SpeedTestProgress)
    case completed(SpeedTestResult)
    case failed(String)
}

@MainActor
final class MonitorController {
    private static let defaultsKey = "com.tremor.network-seismograph.settings"

    var onUpdate: (() -> Void)?

    private(set) var settings: MonitorSettings
    private(set) var prediction: DropPrediction = .initial
    private(set) var samples: [ProbeSample] = []
    private(set) var isPaused: Bool = false
    private(set) var isSimulatingTunnel: Bool = false
    private(set) var simulationStep: Int = 0
    private(set) var activeInterfaceLabel: String = "Checking"
    private(set) var pathSatisfied: Bool = true
    private(set) var activeMethod: ProbeMethod = .icmp
    private(set) var speedTestState: SpeedTestState = .idle
    private(set) var dataUsage: DataUsageSnapshot = DataUsageSnapshot()
    private(set) var currentWiFi: WiFiSignalReading?
    private(set) var heatMapStore: WiFiHeatMapStore
    private(set) var selectedHeatMapSSID: String?
    private(set) var residentMemoryMB: Double = 0
    var isUserInteracting: Bool = false {
        didSet {
            if !isUserInteracting {
                updater.attemptDeferredRestartIfReady(isSafeToRestartNow: isSafeToAutoRestart)
            }
        }
    }

    var updateStatus: AppUpdateStatus { updater.status }
    var currentAppVersion: String { AppUpdater.currentVersion.description }
    var canAutoInstallUpdates: Bool { AppUpdater.canAutoInstallInPlace }

    private let prober = NetworkProber()
    private let speedTester = SpeedTester()
    private let wifiMonitor = WiFiMonitor()
    private let updater = AppUpdater()
    private let notificationManager = NotificationManager()
    private let hudToastController = HUDToastController()

    private var analyzer: SeismographAnalyzer
    private var dataTracker = DataUsageTracker()
    private var pathMonitor: NWPathMonitor?
    private let pathQueue = DispatchQueue(label: "com.tremor.path-monitor", qos: .utility)

    private var monitorTask: Task<Void, Never>?
    private var simulationTask: Task<Void, Never>?
    private var speedTestTask: Task<Void, Never>?
    private var dataTimerTask: Task<Void, Never>?
    private var wifiPollTask: Task<Void, Never>?
    private var updateLoopTask: Task<Void, Never>?
    private(set) var lastAutoRoomSampleDate: Date?
    private var sleepObservers: [NSObjectProtocol] = []
    private var suspendedForSleep: Bool = false
    private var sequence: UInt16 = 0
    private var memoryTickCounter: Int = 0
    private var healthBucketTickCounter: Int = 0
    private var heatMapDirtyFromTicks: Bool = false
    private var lastDetectedLiveSSID: String?
    private var lastObservedBSSID: String?

    private static let autoRoomSampleIntervalSeconds: TimeInterval = 120

    init() {
        let loadedSettings = Self.loadSettings()
        self.settings = loadedSettings
        let loadedHeatMap = Self.loadHeatMapStore()
        self.heatMapStore = loadedHeatMap
        self.selectedHeatMapSSID = loadedHeatMap.sortedProfiles.first?.ssid
        self.analyzer = SeismographAnalyzer(
            capacity: 120,
            sensitivity: loadedSettings.sensitivity,
            alertCooldownSeconds: loadedSettings.alertCooldownSeconds
        )
        self.residentMemoryMB = Self.readResidentMemoryMB()
    }

    func start() {
        if settings.alertStyle == .systemNotification {
            notificationManager.requestAuthorizationIfAvailable()
        }
        wifiMonitor.onUpdate = { [weak self] in
            self?.refreshWiFiState()
            self?.onUpdate?()
        }
        updater.onStatusChange = { [weak self] in
            self?.onUpdate?()
        }
        updater.onAlert = { [weak self] event in
            self?.dispatchAlert(event, isTestPreview: false)
        }
        if let newVersion = updater.consumeJustUpdatedVersion() {
            dispatchAlert(.appUpdated(version: newVersion), isTestPreview: false)
        }
        for savedSSID in wifiMonitor.savedNetworkSSIDs() {
            heatMapStore.registerSeenSSID(savedSSID)
        }
        refreshWiFiState()

        dataTracker.start(counters: InterfaceByteReader.readCounters())
        dataUsage = dataTracker.snapshot()
        startSleepObservers()
        startDataTimerLoop()
        startWiFiPollLoop()
        startUpdateLoop()
        startPathMonitor()
        startProbeLoop()
        onUpdate?()
    }

    func stop() {
        for observer in sleepObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        sleepObservers.removeAll()

        monitorTask?.cancel()
        monitorTask = nil
        simulationTask?.cancel()
        simulationTask = nil
        speedTestTask?.cancel()
        speedTestTask = nil
        dataTimerTask?.cancel()
        dataTimerTask = nil
        wifiPollTask?.cancel()
        wifiPollTask = nil
        updateLoopTask?.cancel()
        if heatMapDirtyFromTicks {
            Self.saveHeatMapStore(heatMapStore)
            heatMapDirtyFromTicks = false
        }
        updateLoopTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    func toggleDataSession() {
        let counters = InterfaceByteReader.readCounters()
        if dataTracker.isRunning {
            dataTracker.stop(counters: counters)
            dataTimerTask?.cancel()
            dataTimerTask = nil
        } else {
            dataTracker.start(counters: counters)
            startDataTimerLoop()
        }
        dataUsage = dataTracker.snapshot()
        onUpdate?()
    }

    func resetDataSession() {
        let counters = InterfaceByteReader.readCounters()
        dataTracker.reset(counters: counters)
        dataUsage = dataTracker.snapshot()
        onUpdate?()
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused {
            monitorTask?.cancel()
            monitorTask = nil
            if isSimulatingTunnel {
                stopTunnelSimulation(resetToLive: false)
            }
        } else {
            startProbeLoop()
        }
        onUpdate?()
    }

    func toggleTunnelSimulation() {
        if isSimulatingTunnel {
            stopTunnelSimulation(resetToLive: true)
        } else {
            startTunnelSimulation()
        }
    }

    func runSpeedTest() {
        if case .running = speedTestState {
            speedTestTask?.cancel()
            speedTestTask = nil
            speedTestState = .idle
            onUpdate?()
            return
        }

        speedTestState = .running(SpeedTestProgress(phase: .downloading, liveMbps: 0, progress: 0))
        onUpdate?()

        speedTestTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.speedTester.runFullTest(
                    onProgress: { [weak self] progress in
                        Task { @MainActor in
                            guard let self, case .running = self.speedTestState else { return }
                            self.speedTestState = .running(progress)
                            self.onUpdate?()
                        }
                    },
                    onStageBytes: { [weak self] received, sent in
                        Task { @MainActor in
                            guard let self else { return }
                            self.dataTracker.recordAppSpeedTest(downloadBytes: received, uploadBytes: sent)
                            self.dataUsage = self.dataTracker.snapshot()
                            self.onUpdate?()
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                self.speedTestState = .completed(result)
                self.recordSpeedResultIntoActiveRoomIfOptedIn(result)
            } catch is CancellationError {
                self.speedTestState = .idle
            } catch {
                guard !Task.isCancelled else { return }
                self.speedTestState = .failed("Check failed")
            }
            self.onUpdate?()
        }
    }

    func triggerTestAlert() {
        let preview = DropPrediction(
            state: .dropImminent,
            riskScore: 86,
            currentMs: 184,
            baselineMs: 24,
            deltaMs: 160,
            jitterMs: 42,
            slopeMsPerSample: 28,
            lossPercent: 10,
            consecutiveTimeouts: 0,
            reasons: ["RTT +160 ms above baseline", "Climbing +28 ms/sample"]
        )
        dispatchAlert(.dropImminent(preview), isTestPreview: true)
    }

    func updateSettings(_ transform: (inout MonitorSettings) -> Void) {
        let oldHost = settings.targetHost
        let oldMode = settings.probeMode
        let oldInterval = settings.intervalSeconds

        transform(&settings)
        Self.saveSettings(settings)

        if settings.alertStyle == .systemNotification {
            notificationManager.requestAuthorizationIfAvailable()
        }

        analyzer.updateSensitivity(settings.sensitivity)
        analyzer.updateAlertCooldown(settings.alertCooldownSeconds)

        if settings.targetHost != oldHost || settings.probeMode != oldMode {
            prober.resetAutoFallback()
            if !isSimulatingTunnel {
                analyzer.reset()
                samples.removeAll()
                prediction = .initial
            }
        }

        if settings.intervalSeconds != oldInterval && !isPaused && !isSimulatingTunnel {
            startProbeLoop()
        }

        if settings.autoUpdateEnabled && updateLoopTask == nil {
            startUpdateLoop()
        } else if !settings.autoUpdateEnabled {
            updateLoopTask?.cancel()
            updateLoopTask = nil
        }

        onUpdate?()
    }

    var isSafeToAutoRestart: Bool {
        if isUserInteracting || isSimulatingTunnel { return false }
        if case .running = speedTestState { return false }
        if prediction.state == .dropImminent || prediction.state == .tremor { return false }
        return true
    }

    func checkForUpdatesManual() {
        Task { [weak self] in
            guard let self else { return }
            await self.updater.performPrimaryUpdateAction(
                autoInstall: self.settings.autoUpdateEnabled
            ) { [weak self] in
                self?.isSafeToAutoRestart ?? false
            }
        }
    }

    private func startUpdateLoop() {
        updateLoopTask?.cancel()
        guard settings.autoUpdateEnabled else { return }

        updateLoopTask = Task { [weak self] in
            // Wait 30s after launch before initial silent check, then check every 6 hours via ETag/304.
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            while !Task.isCancelled {
                guard let self else { break }
                if self.settings.autoUpdateEnabled && self.pathSatisfied && !self.suspendedForSleep {
                    await self.updater.checkForUpdates(
                        manual: false,
                        autoInstall: true
                    ) { [weak self] in
                        self?.isSafeToAutoRestart ?? false
                    }
                }
                try? await Task.sleep(nanoseconds: 6 * 3600 * 1_000_000_000)
            }
        }
    }

    var canConfigureLaunchAtLogin: Bool {
        NotificationManager.isAppBundle
    }

    var isLaunchAtLoginEnabled: Bool {
        guard NotificationManager.isAppBundle else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard NotificationManager.isAppBundle else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Silently ignore if user denied or OS rejected registration outside /Applications.
        }
        onUpdate?()
    }

    // MARK: - Private Loops

    private func startSleepObservers() {
        guard sleepObservers.isEmpty else { return }
        let wsCenter = NSWorkspace.shared.notificationCenter

        let willSleep = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.suspendedForSleep = true
                self.monitorTask?.cancel()
                self.monitorTask = nil
                self.dataTimerTask?.cancel()
                self.dataTimerTask = nil
                self.wifiPollTask?.cancel()
                self.wifiPollTask = nil
                if self.heatMapDirtyFromTicks {
                    Self.saveHeatMapStore(self.heatMapStore)
                    self.heatMapDirtyFromTicks = false
                }
            }
        }

        let didWake = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.suspendedForSleep = false
                self.lastAutoRoomSampleDate = nil
                self.lastObservedBSSID = nil
                if !self.isPaused && !self.isSimulatingTunnel {
                    self.startProbeLoop()
                }
                if self.dataTracker.isRunning {
                    self.startDataTimerLoop()
                }
                self.startWiFiPollLoop()
                self.onUpdate?()
            }
        }

        sleepObservers = [willSleep, didWake]
    }

    // MARK: - Opt-In Wi-Fi Room Heat Map

    var currentOptedInProfile: SSIDHeatMapProfile? {
        guard let ssid = currentWiFi?.ssid, !ssid.isEmpty,
              let profile = heatMapStore.profiles[ssid],
              profile.isOptedIn else {
            return nil
        }
        return profile
    }

    var autoSampleStatusText: String {
        guard let last = lastAutoRoomSampleDate else {
            return "Auto · every 2m"
        }
        let elapsed = max(0, Int(Date().timeIntervalSince(last)))
        if elapsed < 5 {
            return "Auto · just now"
        }
        if elapsed < 60 {
            return "Auto · \(elapsed)s ago"
        }
        let mins = elapsed / 60
        return "Auto · \(mins)m ago"
    }

    var currentSSIDRating: WiFiRating? {
        guard let ssid = currentWiFi?.ssid, !ssid.isEmpty else { return nil }
        return wifiRating(for: ssid)
    }

    func wifiRating(for ssid: String) -> WiFiRating? {
        guard let profile = heatMapStore.profiles[ssid], profile.isOptedIn else {
            return nil
        }
        return WiFiRatingEngine.evaluate(profile: profile, store: heatMapStore)
    }

    var canRequestLocationForSSID: Bool {
        wifiMonitor.canRequestLocation
    }

    func requestLocationAndSSIDAccess() {
        wifiMonitor.requestLocationAndSSIDAccess()
        refreshWiFiState()
        onUpdate?()
    }

    func refreshWiFiState() {
        let reading = wifiMonitor.readCurrentSignal()
        currentWiFi = reading

        if let reading, let ssid = reading.ssid, !ssid.isEmpty {
            let wasKnown = (heatMapStore.profiles[ssid] != nil)
            heatMapStore.registerSeenSSID(ssid)
            if ssid != lastDetectedLiveSSID {
                lastDetectedLiveSSID = ssid
                selectedHeatMapSSID = ssid
                lastObservedBSSID = nil
            } else if selectedHeatMapSSID == nil {
                selectedHeatMapSSID = ssid
            }

            if heatMapStore.profiles[ssid]?.isOptedIn == true,
               let normalizedBSSID = WiFiHeatMapStore.normalizeBSSID(reading.bssid),
               normalizedBSSID != lastObservedBSSID {
                lastObservedBSSID = normalizedBSSID
                if heatMapStore.autoMatchActiveSpot(ssid: ssid, bssid: normalizedBSSID) != nil {
                    Self.saveHeatMapStore(heatMapStore)
                    lastAutoRoomSampleDate = nil
                }
            }

            if !wasKnown {
                Self.saveHeatMapStore(heatMapStore)
            }
            maybeAutoSampleActiveRoom(reading: reading)
        } else if selectedHeatMapSSID == nil {
            selectedHeatMapSSID = heatMapStore.sortedProfiles.first?.ssid
        }
    }

    func completeOnboarding() {
        updateSettings { $0.hasCompletedOnboarding = true }
    }

    func selectHeatMapSSID(_ ssid: String) {
        selectedHeatMapSSID = ssid
        onUpdate?()
    }

    func addAndSelectSSID(_ ssid: String) {
        let clean = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        heatMapStore.registerSeenSSID(clean)
        selectedHeatMapSSID = clean
        Self.saveHeatMapStore(heatMapStore)
        onUpdate?()
    }

    func setSSIDOptIn(ssid: String, enabled: Bool) {
        heatMapStore.setOptIn(ssid: ssid, enabled: enabled)
        Self.saveHeatMapStore(heatMapStore)
        onUpdate?()
    }

    func addQuickRoomAndSample(ssid: String, name: String) {
        let slots: [(Double, Double)] = [
            (0.24, 0.28), (0.76, 0.28), (0.24, 0.72), (0.76, 0.72),
            (0.50, 0.50), (0.50, 0.22), (0.50, 0.78), (0.18, 0.50), (0.82, 0.50)
        ]
        let existingCount = heatMapStore.profiles[ssid]?.spots.count ?? 0
        let slot = slots[existingCount % slots.count]
        addAndSampleRoomSpot(ssid: ssid, name: name, x: slot.0, y: slot.1)
    }

    func addAnotherSpotInRoom(ssid: String, baseName: String) {
        let existing = heatMapStore.profiles[ssid]?.spots.map(\.name) ?? []
        let uniqueName = WiFiHeatMapStore.nextSpotName(baseName: baseName, existingNames: existing)
        addQuickRoomAndSample(ssid: ssid, name: uniqueName)
    }

    func selectRoomSpotAndSample(ssid: String, spotID: UUID) {
        heatMapStore.setActiveSpot(ssid: ssid, spotID: spotID)
        Self.saveHeatMapStore(heatMapStore)
        sampleActiveRoomSpot(ssid: ssid)
    }

    func addAndSampleRoomSpot(ssid: String, name: String, x: Double, y: Double) {
        guard heatMapStore.profiles[ssid]?.isOptedIn == true else { return }
        wifiMonitor.refreshCoordinateOnceIfAuthorized()
        let reading = wifiMonitor.readCurrentSignal()
        currentWiFi = reading

        let spot = heatMapStore.addSpot(
            ssid: ssid,
            name: name,
            x: x,
            y: y,
            latitude: reading?.latitude,
            longitude: reading?.longitude,
            bssid: reading?.bssid
        )
        lastAutoRoomSampleDate = Date()
        recordMeasurement(ssid: ssid, spotID: spot.id, reading: reading, downloadMbps: nil)
    }

    func sampleActiveRoomSpot(ssid: String) {
        guard let profile = heatMapStore.profiles[ssid],
              profile.isOptedIn,
              let spotID = profile.activeSpotID else {
            return
        }
        wifiMonitor.refreshCoordinateOnceIfAuthorized()
        let reading = wifiMonitor.readCurrentSignal()
        currentWiFi = reading
        lastAutoRoomSampleDate = Date()
        recordMeasurement(ssid: ssid, spotID: spotID, reading: reading, downloadMbps: nil)
    }

    func moveRoomSpot(ssid: String, spotID: UUID, x: Double, y: Double) {
        heatMapStore.moveSpot(ssid: ssid, spotID: spotID, x: x, y: y)
        Self.saveHeatMapStore(heatMapStore)
    }

    func selectRoomSpot(ssid: String, spotID: UUID) {
        heatMapStore.setActiveSpot(ssid: ssid, spotID: spotID)
        Self.saveHeatMapStore(heatMapStore)
        onUpdate?()
    }

    func deleteActiveRoomSpot(ssid: String) {
        guard let spotID = heatMapStore.profiles[ssid]?.activeSpotID else { return }
        heatMapStore.deleteSpot(ssid: ssid, spotID: spotID)
        Self.saveHeatMapStore(heatMapStore)
        onUpdate?()
    }

    private func startWiFiPollLoop() {
        wifiPollTask?.cancel()
        wifiPollTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled, !self.suspendedForSleep else { break }
                self.refreshWiFiState()
                self.onUpdate?()
            }
        }
    }

    private func maybeAutoSampleActiveRoom(reading: WiFiSignalReading) {
        guard let ssid = reading.ssid,
              let profile = heatMapStore.profiles[ssid],
              profile.isOptedIn,
              let spotID = profile.activeSpotID else {
            return
        }
        let now = Date()
        if let last = lastAutoRoomSampleDate,
           now.timeIntervalSince(last) < Self.autoRoomSampleIntervalSeconds {
            return
        }
        lastAutoRoomSampleDate = now
        recordMeasurement(ssid: ssid, spotID: spotID, reading: reading, downloadMbps: nil, now: now)
    }

    private func recordSpeedResultIntoActiveRoomIfOptedIn(_ result: SpeedTestResult) {
        guard let reading = wifiMonitor.readCurrentSignal(),
              let ssid = reading.ssid,
              let profile = heatMapStore.profiles[ssid],
              profile.isOptedIn,
              let spotID = profile.activeSpotID else {
            return
        }
        recordMeasurement(ssid: ssid, spotID: spotID, reading: reading, downloadMbps: result.downloadMbps)
    }

    private func recordMeasurement(
        ssid: String,
        spotID: UUID,
        reading: WiFiSignalReading?,
        downloadMbps: Double?,
        now: Date = Date()
    ) {
        let rssi = reading?.rssiDbm
        let linkRate = reading?.linkRateMbps
        let rtt = prediction.currentMs
        let quality = WiFiHeatMapStore.computeQualityScore(
            rssiDbm: rssi,
            latencyMs: rtt,
            downloadMbps: downloadMbps,
            linkRateMbps: linkRate
        )
        let measurement = RoomMeasurement(
            timestamp: now,
            rssiDbm: rssi,
            latencyMs: rtt,
            downloadMbps: downloadMbps,
            linkRateMbps: linkRate,
            qualityScore: quality
        )
        let anomaly = heatMapStore.recordMeasurement(
            ssid: ssid,
            spotID: spotID,
            measurement: measurement,
            latitude: reading?.latitude,
            longitude: reading?.longitude,
            bssid: reading?.bssid,
            now: now
        )
        Self.saveHeatMapStore(heatMapStore)
        if let anomaly {
            dispatchAlert(.roomAnomaly(anomaly), isTestPreview: false)
        }
        onUpdate?()
    }

    private func startDataTimerLoop() {
        dataTimerTask?.cancel()
        guard dataTracker.isRunning else { return }

        dataTimerTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, self.dataTracker.isRunning else { break }
                self.dataTracker.sample(counters: InterfaceByteReader.readCounters())
                self.dataUsage = self.dataTracker.snapshot()
                self.onUpdate?()
            }
        }
    }

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            let iface: String
            if !satisfied {
                iface = "Offline"
            } else if path.usesInterfaceType(.wifi) {
                iface = "Wi-Fi"
            } else if path.usesInterfaceType(.wiredEthernet) {
                iface = "Ethernet"
            } else if path.usesInterfaceType(.cellular) {
                iface = "Cellular"
            } else {
                iface = "Online"
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                let changed = self.pathSatisfied != satisfied
                self.pathSatisfied = satisfied
                self.activeInterfaceLabel = iface
                if changed && !self.isPaused && !self.isSimulatingTunnel {
                    self.startProbeLoop()
                }
                self.onUpdate?()
            }
        }
        monitor.start(queue: pathQueue)
        pathMonitor = monitor
    }

    private func startProbeLoop() {
        monitorTask?.cancel()
        guard !isPaused, !isSimulatingTunnel, !suspendedForSleep else { return }

        monitorTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let currentSettings = self.settings
                let satisfied = self.pathSatisfied
                self.sequence &+= 1
                let seq = self.sequence
                let timeoutMs = min(1200, max(450, Int(currentSettings.intervalSeconds * 850)))

                let sample = await self.prober.probe(
                    host: currentSettings.targetHost,
                    mode: currentSettings.probeMode,
                    timeoutMs: timeoutMs,
                    sequence: seq,
                    pathSatisfied: satisfied
                )
                guard !Task.isCancelled else { break }

                self.activeMethod = sample.method
                self.ingestSample(sample, pathSatisfied: satisfied, bypassCooldown: false)

                let delayNs = UInt64(max(0.25, currentSettings.intervalSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: delayNs)
            }
        }
    }

    private func startTunnelSimulation() {
        monitorTask?.cancel()
        monitorTask = nil
        simulationTask?.cancel()

        isPaused = false
        isSimulatingTunnel = true
        simulationStep = 0
        analyzer.reset()
        samples.removeAll()
        prediction = .initial
        activeMethod = .simulated
        onUpdate?()

        simulationTask = Task { [weak self] in
            guard let self else { return }
            let startDate = Date()
            let total = TunnelSimulator.sequenceRttsMs.count

            for idx in 0..<total {
                guard !Task.isCancelled else { return }
                self.simulationStep = idx + 1
                let sample = TunnelSimulator.sample(at: idx, startDate: startDate, interval: 1.0)
                let simulatedPathOK = sample.rttMs != nil || idx < 11
                self.ingestSample(sample, pathSatisfied: simulatedPathOK, bypassCooldown: true)

                if idx < total - 1 {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                }
            }

            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self.stopTunnelSimulation(resetToLive: true)
        }
    }

    private func stopTunnelSimulation(resetToLive: Bool) {
        simulationTask?.cancel()
        simulationTask = nil
        isSimulatingTunnel = false
        simulationStep = 0

        if resetToLive {
            analyzer.reset()
            samples.removeAll()
            prediction = .initial
            if !isPaused {
                startProbeLoop()
            }
        }
        onUpdate?()
    }

    private func ingestSample(_ sample: ProbeSample, pathSatisfied: Bool, bypassCooldown: Bool) {
        let outcome = analyzer.ingest(
            sample,
            networkPathSatisfied: pathSatisfied,
            bypassCooldown: bypassCooldown
        )
        samples = analyzer.history.elements
        prediction = outcome.prediction

        if sample.method != .simulated {
            dataTracker.recordAppProbe(bytesSent: sample.bytesSent, bytesReceived: sample.bytesReceived)
            dataUsage = dataTracker.snapshot()

            if let ssid = currentWiFi?.ssid, !ssid.isEmpty,
               heatMapStore.recordNetworkHealthTick(ssid: ssid, state: outcome.prediction.state) {
                heatMapDirtyFromTicks = true
                healthBucketTickCounter += 1
                if healthBucketTickCounter >= 60 {
                    healthBucketTickCounter = 0
                    Self.saveHeatMapStore(heatMapStore)
                    heatMapDirtyFromTicks = false
                }
            }
        }

        memoryTickCounter += 1
        if memoryTickCounter >= 5 || residentMemoryMB == 0 {
            memoryTickCounter = 0
            residentMemoryMB = Self.readResidentMemoryMB()
        }

        if let alert = outcome.alert {
            dispatchAlert(alert, isTestPreview: false)
        }

        if isSafeToAutoRestart {
            updater.attemptDeferredRestartIfReady(isSafeToRestartNow: true)
        }

        onUpdate?()
    }

    private func dispatchAlert(_ event: AlertEvent, isTestPreview: Bool) {
        let style = settings.alertStyle
        let sound = settings.soundEnabled

        switch style {
        case .floatingToast:
            hudToastController.show(event: event, soundEnabled: sound)
        case .systemNotification:
            notificationManager.deliverIfAuthorized(event, soundEnabled: sound) { [weak self] in
                self?.hudToastController.show(event: event, soundEnabled: sound)
            }
        case .silent:
            if isTestPreview {
                hudToastController.show(event: event, soundEnabled: sound)
            }
        }
    }

    // MARK: - Persistence & Telemetry

    private static func loadSettings() -> MonitorSettings {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(MonitorSettings.self, from: data) else {
            return .default
        }
        return decoded
    }

    private static func saveSettings(_ settings: MonitorSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private static var heatMapFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Tremor", isDirectory: true).appendingPathComponent("wifi-heatmap.json")
    }

    private static func loadHeatMapStore() -> WiFiHeatMapStore {
        let url = heatMapFileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(WiFiHeatMapStore.self, from: data) else {
            return WiFiHeatMapStore()
        }
        return decoded
    }

    private static func saveHeatMapStore(_ store: WiFiHeatMapStore) {
        let url = heatMapFileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(store) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func readResidentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(task_self_trap(), task_flavor_t(MACH_TASK_BASIC_INFO), intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / (1024.0 * 1024.0)
    }
}
