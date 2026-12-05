import Foundation

public enum ProbeMethod: String, Codable, Sendable, Equatable {
    case icmp
    case tcp
    case simulated

    public var displayName: String {
        switch self {
        case .icmp: return "ICMP"
        case .tcp: return "TCP"
        case .simulated: return "SIM"
        }
    }
}

public enum ProbeMode: String, CaseIterable, Codable, Sendable, Equatable {
    case auto
    case icmp
    case tcp

    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .icmp: return "ICMP"
        case .tcp: return "TCP"
        }
    }
}

public enum SignalState: String, Codable, Sendable, Equatable {
    case calibrating
    case stable
    case tremor
    case dropImminent
    case offline

    public var displayName: String {
        switch self {
        case .calibrating: return "Calibrating"
        case .stable: return "Stable"
        case .tremor: return "Tremor"
        case .dropImminent: return "Drop Imminent"
        case .offline: return "Offline"
        }
    }
}

public enum Sensitivity: String, CaseIterable, Codable, Sendable, Equatable {
    case sensitive
    case balanced
    case relaxed

    public var displayName: String {
        switch self {
        case .sensitive: return "Sensitive"
        case .balanced: return "Balanced"
        case .relaxed: return "Relaxed"
        }
    }

    public var multiplier: Double {
        switch self {
        case .sensitive: return 1.25
        case .balanced: return 1.0
        case .relaxed: return 0.80
        }
    }
}

public enum MenuBarDisplayMode: String, CaseIterable, Codable, Sendable, Equatable {
    case sparklineAndMs
    case iconAndMs
    case iconOnly

    public var displayName: String {
        switch self {
        case .sparklineAndMs: return "Sparkline + ms"
        case .iconAndMs: return "Icon + ms"
        case .iconOnly: return "Icon Only"
        }
    }
}

public enum AlertStyle: String, CaseIterable, Codable, Sendable, Equatable {
    case floatingToast
    case systemNotification
    case silent

    public var displayName: String {
        switch self {
        case .floatingToast: return "Tremor HUD"
        case .systemNotification: return "macOS Banner"
        case .silent: return "Silent"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? Self.floatingToast.rawValue
        // Migrate legacy dual-delivery "both" setting to single-channel Tremor HUD.
        if raw == "both" {
            self = .floatingToast
        } else {
            self = AlertStyle(rawValue: raw) ?? .floatingToast
        }
    }
}

public struct ProbeSample: Sendable, Equatable {
    public let timestamp: Date
    public let rttMs: Double?
    public let sequence: UInt16
    public let method: ProbeMethod
    public let bytesSent: UInt64
    public let bytesReceived: UInt64

    public init(
        timestamp: Date = Date(),
        rttMs: Double?,
        sequence: UInt16,
        method: ProbeMethod,
        bytesSent: UInt64 = 0,
        bytesReceived: UInt64 = 0
    ) {
        self.timestamp = timestamp
        self.rttMs = rttMs
        self.sequence = sequence
        self.method = method
        self.bytesSent = bytesSent
        self.bytesReceived = bytesReceived
    }
}

public struct DropPrediction: Sendable, Equatable {
    public let state: SignalState
    public let riskScore: Int
    public let currentMs: Double?
    public let baselineMs: Double?
    public let deltaMs: Double?
    public let jitterMs: Double
    public let slopeMsPerSample: Double
    public let lossPercent: Double
    public let consecutiveTimeouts: Int
    public let reasons: [String]

    public init(
        state: SignalState,
        riskScore: Int,
        currentMs: Double?,
        baselineMs: Double?,
        deltaMs: Double?,
        jitterMs: Double,
        slopeMsPerSample: Double,
        lossPercent: Double,
        consecutiveTimeouts: Int,
        reasons: [String]
    ) {
        self.state = state
        self.riskScore = riskScore
        self.currentMs = currentMs
        self.baselineMs = baselineMs
        self.deltaMs = deltaMs
        self.jitterMs = jitterMs
        self.slopeMsPerSample = slopeMsPerSample
        self.lossPercent = lossPercent
        self.consecutiveTimeouts = consecutiveTimeouts
        self.reasons = reasons
    }

    public static let initial = DropPrediction(
        state: .calibrating,
        riskScore: 0,
        currentMs: nil,
        baselineMs: nil,
        deltaMs: nil,
        jitterMs: 0,
        slopeMsPerSample: 0,
        lossPercent: 0,
        consecutiveTimeouts: 0,
        reasons: ["Calibrating baseline..."]
    )
}

public enum AlertEvent: Sendable, Equatable {
    case dropImminent(DropPrediction)
    case connectionLost(DropPrediction)
    case connectionRestored(currentMs: Double)
    case roomAnomaly(RoomAnomalyAlert)
    case appUpdated(version: String)
    case updateAvailable(version: String)
}

public struct HostPreset: Sendable, Equatable {
    public let label: String
    public let host: String

    public init(label: String, host: String) {
        self.label = label
        self.host = host
    }
}

public struct MonitorSettings: Codable, Sendable, Equatable {
    public var targetHost: String
    public var probeMode: ProbeMode
    public var intervalSeconds: Double
    public var sensitivity: Sensitivity
    public var menuBarDisplayMode: MenuBarDisplayMode
    public var alertStyle: AlertStyle
    public var soundEnabled: Bool
    public var alertCooldownSeconds: Double
    public var autoUpdateEnabled: Bool
    public var hasCompletedOnboarding: Bool

    public static let presetHosts: [HostPreset] = [
        HostPreset(label: "1.1.1.1 (Cloudflare)", host: "1.1.1.1"),
        HostPreset(label: "8.8.8.8 (Google)", host: "8.8.8.8"),
        HostPreset(label: "9.9.9.9 (Quad9)", host: "9.9.9.9")
    ]

    public static let `default` = MonitorSettings(
        targetHost: "1.1.1.1",
        probeMode: .auto,
        intervalSeconds: 1.0,
        sensitivity: .balanced,
        menuBarDisplayMode: .sparklineAndMs,
        alertStyle: .floatingToast,
        soundEnabled: true,
        alertCooldownSeconds: 45.0,
        autoUpdateEnabled: true,
        hasCompletedOnboarding: false
    )

    public init(
        targetHost: String,
        probeMode: ProbeMode,
        intervalSeconds: Double,
        sensitivity: Sensitivity,
        menuBarDisplayMode: MenuBarDisplayMode,
        alertStyle: AlertStyle,
        soundEnabled: Bool,
        alertCooldownSeconds: Double,
        autoUpdateEnabled: Bool = true,
        hasCompletedOnboarding: Bool = false
    ) {
        self.targetHost = targetHost
        self.probeMode = probeMode
        self.intervalSeconds = intervalSeconds
        self.sensitivity = sensitivity
        self.menuBarDisplayMode = menuBarDisplayMode
        self.alertStyle = alertStyle
        self.soundEnabled = soundEnabled
        self.alertCooldownSeconds = alertCooldownSeconds
        self.autoUpdateEnabled = autoUpdateEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default
        self.targetHost = try container.decodeIfPresent(String.self, forKey: .targetHost) ?? defaults.targetHost
        self.probeMode = try container.decodeIfPresent(ProbeMode.self, forKey: .probeMode) ?? defaults.probeMode
        self.intervalSeconds = try container.decodeIfPresent(Double.self, forKey: .intervalSeconds) ?? defaults.intervalSeconds
        self.sensitivity = try container.decodeIfPresent(Sensitivity.self, forKey: .sensitivity) ?? defaults.sensitivity
        self.menuBarDisplayMode = try container.decodeIfPresent(MenuBarDisplayMode.self, forKey: .menuBarDisplayMode) ?? defaults.menuBarDisplayMode
        self.alertStyle = try container.decodeIfPresent(AlertStyle.self, forKey: .alertStyle) ?? defaults.alertStyle
        self.soundEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? defaults.soundEnabled
        self.alertCooldownSeconds = try container.decodeIfPresent(Double.self, forKey: .alertCooldownSeconds) ?? defaults.alertCooldownSeconds
        self.autoUpdateEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoUpdateEnabled) ?? defaults.autoUpdateEnabled
        self.hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? defaults.hasCompletedOnboarding
    }
}

public enum SpeedTestPhase: String, Sendable, Equatable {
    case downloading
    case uploading
}

public struct SpeedTestProgress: Sendable, Equatable {
    public let phase: SpeedTestPhase
    public let liveMbps: Double
    public let progress: Double
    public let downloadMbpsSoFar: Double?

    public init(
        phase: SpeedTestPhase,
        liveMbps: Double,
        progress: Double,
        downloadMbpsSoFar: Double? = nil
    ) {
        self.phase = phase
        self.liveMbps = liveMbps
        self.progress = progress
        self.downloadMbpsSoFar = downloadMbpsSoFar
    }
}

public struct SpeedTestResult: Sendable, Equatable {
    public let downloadMbps: Double
    public let uploadMbps: Double
    public let downloadBytes: Int
    public let uploadBytes: Int
    public let durationSeconds: Double
    public let timestamp: Date

    public init(
        downloadMbps: Double,
        uploadMbps: Double,
        downloadBytes: Int,
        uploadBytes: Int,
        durationSeconds: Double,
        timestamp: Date = Date()
    ) {
        self.downloadMbps = downloadMbps
        self.uploadMbps = uploadMbps
        self.downloadBytes = downloadBytes
        self.uploadBytes = uploadBytes
        self.durationSeconds = durationSeconds
        self.timestamp = timestamp
    }
}
