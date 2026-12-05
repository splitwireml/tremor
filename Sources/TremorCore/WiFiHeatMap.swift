import Foundation

public struct WiFiSignalReading: Sendable, Codable, Equatable {
    public let ssid: String?
    public let bssid: String?
    public let rssiDbm: Int
    public let noiseDbm: Int
    public let linkRateMbps: Double
    public let bandLabel: String
    public let latitude: Double?
    public let longitude: Double?

    public var snrDb: Int {
        rssiDbm - noiseDbm
    }

    public init(
        ssid: String?,
        bssid: String?,
        rssiDbm: Int,
        noiseDbm: Int,
        linkRateMbps: Double,
        bandLabel: String,
        latitude: Double? = nil,
        longitude: Double? = nil
    ) {
        self.ssid = ssid
        self.bssid = bssid
        self.rssiDbm = rssiDbm
        self.noiseDbm = noiseDbm
        self.linkRateMbps = linkRateMbps
        self.bandLabel = bandLabel
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct RoomMeasurement: Sendable, Codable, Equatable {
    public let timestamp: Date
    public let rssiDbm: Int?
    public let latencyMs: Double?
    public let downloadMbps: Double?
    public let linkRateMbps: Double?
    public let qualityScore: Int

    public init(
        timestamp: Date = Date(),
        rssiDbm: Int?,
        latencyMs: Double?,
        downloadMbps: Double?,
        linkRateMbps: Double?,
        qualityScore: Int
    ) {
        self.timestamp = timestamp
        self.rssiDbm = rssiDbm
        self.latencyMs = latencyMs
        self.downloadMbps = downloadMbps
        self.linkRateMbps = linkRateMbps
        self.qualityScore = max(0, min(100, qualityScore))
    }
}

public struct RoomSpot: Sendable, Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var x: Double
    public var y: Double
    public var latitude: Double?
    public var longitude: Double?
    public var knownBSSIDs: [String]
    public var samples: [RoomMeasurement]
    public var lastAnomalyAlertAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case x
        case y
        case latitude
        case longitude
        case knownBSSIDs
        case samples
        case lastAnomalyAlertAt
    }

    public var latestMeasurement: RoomMeasurement? {
        samples.last
    }

    public init(
        id: UUID = UUID(),
        name: String,
        x: Double,
        y: Double,
        latitude: Double? = nil,
        longitude: Double? = nil,
        knownBSSIDs: [String] = [],
        samples: [RoomMeasurement] = [],
        lastAnomalyAlertAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.x = max(0.0, min(1.0, x))
        self.y = max(0.0, min(1.0, y))
        self.latitude = latitude
        self.longitude = longitude
        self.knownBSSIDs = knownBSSIDs
        self.samples = samples
        self.lastAnomalyAlertAt = lastAnomalyAlertAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        x = max(0.0, min(1.0, try container.decode(Double.self, forKey: .x)))
        y = max(0.0, min(1.0, try container.decode(Double.self, forKey: .y)))
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
        knownBSSIDs = try container.decodeIfPresent([String].self, forKey: .knownBSSIDs) ?? []
        samples = try container.decodeIfPresent([RoomMeasurement].self, forKey: .samples) ?? []
        lastAnomalyAlertAt = try container.decodeIfPresent(Date.self, forKey: .lastAnomalyAlertAt)
    }
}

public struct SSIDHealthBucket: Sendable, Codable, Equatable {
    public let hourStart: Date
    public var stableTicks: Int
    public var tremorTicks: Int
    public var dropTicks: Int

    public var totalTicks: Int {
        stableTicks + tremorTicks + dropTicks
    }

    public init(
        hourStart: Date,
        stableTicks: Int = 0,
        tremorTicks: Int = 0,
        dropTicks: Int = 0
    ) {
        self.hourStart = hourStart
        self.stableTicks = max(0, stableTicks)
        self.tremorTicks = max(0, tremorTicks)
        self.dropTicks = max(0, dropTicks)
    }
}

public struct SSIDHeatMapProfile: Sendable, Codable, Equatable, Identifiable {
    public var id: String { ssid }
    public let ssid: String
    public var isOptedIn: Bool
    public let firstSeenAt: Date
    public var lastSeenAt: Date
    public var spots: [RoomSpot]
    public var activeSpotID: UUID?
    public var healthBuckets: [SSIDHealthBucket]

    enum CodingKeys: String, CodingKey {
        case ssid
        case isOptedIn
        case firstSeenAt
        case lastSeenAt
        case spots
        case activeSpotID
        case healthBuckets
    }

    public init(
        ssid: String,
        isOptedIn: Bool = false,
        firstSeenAt: Date = Date(),
        lastSeenAt: Date = Date(),
        spots: [RoomSpot] = [],
        activeSpotID: UUID? = nil,
        healthBuckets: [SSIDHealthBucket] = []
    ) {
        self.ssid = ssid
        self.isOptedIn = isOptedIn
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
        self.spots = spots
        self.activeSpotID = activeSpotID
        self.healthBuckets = healthBuckets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ssid = try container.decode(String.self, forKey: .ssid)
        isOptedIn = try container.decode(Bool.self, forKey: .isOptedIn)
        firstSeenAt = try container.decode(Date.self, forKey: .firstSeenAt)
        lastSeenAt = try container.decode(Date.self, forKey: .lastSeenAt)
        spots = try container.decodeIfPresent([RoomSpot].self, forKey: .spots) ?? []
        activeSpotID = try container.decodeIfPresent(UUID.self, forKey: .activeSpotID)
        healthBuckets = try container.decodeIfPresent([SSIDHealthBucket].self, forKey: .healthBuckets) ?? []
    }
}

public struct RoomBaseline: Sendable, Equatable {
    public let sampleCount: Int
    public let spanDays: Double
    public let medianQuality: Double
    public let medianRssiDbm: Double?
    public let medianLatencyMs: Double?
    public let medianDownloadMbps: Double?

    public var isMature: Bool {
        sampleCount >= 6
    }

    public init(
        sampleCount: Int,
        spanDays: Double,
        medianQuality: Double,
        medianRssiDbm: Double?,
        medianLatencyMs: Double?,
        medianDownloadMbps: Double?
    ) {
        self.sampleCount = sampleCount
        self.spanDays = spanDays
        self.medianQuality = medianQuality
        self.medianRssiDbm = medianRssiDbm
        self.medianLatencyMs = medianLatencyMs
        self.medianDownloadMbps = medianDownloadMbps
    }
}

public struct RoomAnomalyAlert: Sendable, Equatable {
    public let ssid: String
    public let roomName: String
    public let currentQuality: Int
    public let baselineQuality: Int
    public let summary: String

    public init(
        ssid: String,
        roomName: String,
        currentQuality: Int,
        baselineQuality: Int,
        summary: String
    ) {
        self.ssid = ssid
        self.roomName = roomName
        self.currentQuality = currentQuality
        self.baselineQuality = baselineQuality
        self.summary = summary
    }
}

/// Stores opt-in per-SSID room spots, 14-day baselines, and anomalous signal/speed drop detection.
public struct WiFiHeatMapStore: Sendable, Codable, Equatable {
    public static let historyWindowDays: Double = 14.0
    public static let maxSamplesPerSpot: Int = 400
    public static let anomalyCooldownSeconds: TimeInterval = 1800

    public private(set) var profiles: [String: SSIDHeatMapProfile] = [:]

    public init(profiles: [String: SSIDHeatMapProfile] = [:]) {
        self.profiles = profiles
    }

    public var sortedProfiles: [SSIDHeatMapProfile] {
        profiles.values.sorted { lhs, rhs in
            if lhs.isOptedIn != rhs.isOptedIn {
                return lhs.isOptedIn && !rhs.isOptedIn
            }
            if lhs.lastSeenAt != rhs.lastSeenAt {
                return lhs.lastSeenAt > rhs.lastSeenAt
            }
            return lhs.ssid.localizedCaseInsensitiveCompare(rhs.ssid) == .orderedAscending
        }
    }

    /// Computes a normalized 0...100 room coverage score from available radio, latency, and speed metrics.
    public static func computeQualityScore(
        rssiDbm: Int?,
        latencyMs: Double?,
        downloadMbps: Double?,
        linkRateMbps: Double?
    ) -> Int {
        var weightedSum = 0.0
        var totalWeight = 0.0

        if let rssi = rssiDbm {
            // -45 dBm or stronger -> 100; -90 dBm or weaker -> 0
            let score = max(0.0, min(100.0, (Double(rssi + 90) / 45.0) * 100.0))
            weightedSum += score * 0.45
            totalWeight += 0.45
        }

        if let rtt = latencyMs {
            // <= 18 ms -> 100; >= 180 ms -> 0
            let score = max(0.0, min(100.0, 100.0 - ((max(0.0, rtt - 18.0)) / 162.0) * 100.0))
            weightedSum += score * 0.30
            totalWeight += 0.30
        }

        if let dl = downloadMbps {
            // >= 120 Mbps -> 100; scales cleanly down to 0
            let score = max(0.0, min(100.0, (dl / 120.0) * 100.0))
            weightedSum += score * 0.25
            totalWeight += 0.25
        } else if let rate = linkRateMbps, rate > 0 {
            // >= 400 Mbps PHY link rate -> 100
            let score = max(0.0, min(100.0, (rate / 400.0) * 100.0))
            weightedSum += score * 0.15
            totalWeight += 0.15
        }

        guard totalWeight > 0 else { return 50 }
        return Int((weightedSum / totalWeight).rounded())
    }

    /// Registers an observed SSID strictly opted-out (`isOptedIn = false`) so mobile hotspots never pollute baselines.
    public mutating func registerSeenSSID(_ ssid: String, at now: Date = Date()) {
        let trimmed = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if var existing = profiles[trimmed] {
            existing.lastSeenAt = now
            profiles[trimmed] = existing
        } else {
            profiles[trimmed] = SSIDHeatMapProfile(
                ssid: trimmed,
                isOptedIn: false,
                firstSeenAt: now,
                lastSeenAt: now
            )
        }
    }

    public mutating func setOptIn(ssid: String, enabled: Bool, at now: Date = Date()) {
        let trimmed = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if var existing = profiles[trimmed] {
            existing.isOptedIn = enabled
            existing.lastSeenAt = now
            profiles[trimmed] = existing
        } else {
            profiles[trimmed] = SSIDHeatMapProfile(
                ssid: trimmed,
                isOptedIn: enabled,
                firstSeenAt: now,
                lastSeenAt: now
            )
        }
    }

    public static func normalizeBSSID(_ bssid: String?) -> String? {
        guard let bssid else { return nil }
        let normalized = bssid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty ? nil : normalized
    }

    public static func nextSpotName(baseName: String, existingNames: [String]) -> String {
        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "Room" : trimmed
        let existingLower = Set(existingNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        if !existingLower.contains(base.lowercased()) {
            return base
        }
        var n = 2
        while true {
            let candidate = "\(base) · Spot \(n)"
            if !existingLower.contains(candidate.lowercased()) {
                return candidate
            }
            n += 1
        }
    }

    @discardableResult
    public mutating func addSpot(
        ssid: String,
        name: String,
        x: Double,
        y: Double,
        latitude: Double? = nil,
        longitude: Double? = nil,
        bssid: String? = nil,
        at now: Date = Date()
    ) -> RoomSpot {
        registerSeenSSID(ssid, at: now)
        var profile = profiles[ssid]!
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? "Room \(profile.spots.count + 1)" : cleanName
        let normalizedBSSID = Self.normalizeBSSID(bssid)

        let spot = RoomSpot(
            name: finalName,
            x: x,
            y: y,
            latitude: latitude,
            longitude: longitude,
            knownBSSIDs: normalizedBSSID.map { [$0] } ?? []
        )
        profile.spots.append(spot)
        profile.activeSpotID = spot.id
        profile.lastSeenAt = now
        profiles[ssid] = profile
        return spot
    }

    public mutating func moveSpot(ssid: String, spotID: UUID, x: Double, y: Double) {
        guard var profile = profiles[ssid],
              let idx = profile.spots.firstIndex(where: { $0.id == spotID }) else {
            return
        }
        profile.spots[idx].x = max(0.0, min(1.0, x))
        profile.spots[idx].y = max(0.0, min(1.0, y))
        profiles[ssid] = profile
    }

    public mutating func renameSpot(ssid: String, spotID: UUID, name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              var profile = profiles[ssid],
              let idx = profile.spots.firstIndex(where: { $0.id == spotID }) else {
            return
        }
        profile.spots[idx].name = clean
        profiles[ssid] = profile
    }

    public mutating func deleteSpot(ssid: String, spotID: UUID) {
        guard var profile = profiles[ssid] else { return }
        profile.spots.removeAll { $0.id == spotID }
        if profile.activeSpotID == spotID {
            profile.activeSpotID = profile.spots.first?.id
        }
        profiles[ssid] = profile
    }

    public mutating func setActiveSpot(ssid: String, spotID: UUID?) {
        guard var profile = profiles[ssid] else { return }
        if let spotID, profile.spots.contains(where: { $0.id == spotID }) {
            profile.activeSpotID = spotID
        } else {
            profile.activeSpotID = nil
        }
        profiles[ssid] = profile
    }

    public func baseline(for spot: RoomSpot, now: Date = Date()) -> RoomBaseline {
        let cutoff = now.addingTimeInterval(-Self.historyWindowDays * 86_400.0)
        let recent = spot.samples.filter { $0.timestamp >= cutoff }
        guard !recent.isEmpty else {
            return RoomBaseline(
                sampleCount: 0,
                spanDays: 0,
                medianQuality: 0,
                medianRssiDbm: nil,
                medianLatencyMs: nil,
                medianDownloadMbps: nil
            )
        }

        let oldest = recent.map(\.timestamp).min() ?? now
        let newest = recent.map(\.timestamp).max() ?? now
        let spanDays = max(0.0, newest.timeIntervalSince(oldest) / 86_400.0)

        let qualities = recent.map { Double($0.qualityScore) }
        let rssis = recent.compactMap { $0.rssiDbm.map(Double.init) }
        let rtts = recent.compactMap(\.latencyMs)
        let dls = recent.compactMap(\.downloadMbps)

        return RoomBaseline(
            sampleCount: recent.count,
            spanDays: spanDays,
            medianQuality: Self.median(qualities) ?? 0,
            medianRssiDbm: Self.median(rssis),
            medianLatencyMs: Self.median(rtts),
            medianDownloadMbps: Self.median(dls)
        )
    }

    /// Records a room sample only if `ssid` is opted in, prunes >14-day history, and returns an anomaly alert if performance regressed sharply.
    @discardableResult
    public mutating func recordMeasurement(
        ssid: String,
        spotID: UUID,
        measurement: RoomMeasurement,
        latitude: Double? = nil,
        longitude: Double? = nil,
        bssid: String? = nil,
        now: Date = Date()
    ) -> RoomAnomalyAlert? {
        guard var profile = profiles[ssid],
              profile.isOptedIn,
              let idx = profile.spots.firstIndex(where: { $0.id == spotID }) else {
            return nil
        }

        let cutoff = now.addingTimeInterval(-Self.historyWindowDays * 86_400.0)
        var spot = profile.spots[idx]
        spot.samples.removeAll { $0.timestamp < cutoff }

        let priorBaseline = baseline(for: spot, now: now)
        var alert: RoomAnomalyAlert?

        if priorBaseline.isMature && priorBaseline.medianQuality >= 65.0 {
            let qualityDrop = priorBaseline.medianQuality - Double(measurement.qualityScore)
            var reasons: [String] = []

            if qualityDrop >= 25.0 {
                reasons.append("Score \(measurement.qualityScore)% vs \(Int(priorBaseline.medianQuality.rounded()))% 14d avg")
            }

            if let currentDl = measurement.downloadMbps,
               let baseDl = priorBaseline.medianDownloadMbps,
               baseDl >= 10.0,
               currentDl <= baseDl * 0.60 {
                reasons.append(String(format: "Speed %.1f vs %.1f Mbps avg", currentDl, baseDl))
            }

            if let currentRssi = measurement.rssiDbm,
               let baseRssi = priorBaseline.medianRssiDbm,
               Double(currentRssi) <= baseRssi - 12.0,
               let currentRtt = measurement.latencyMs,
               let baseRtt = priorBaseline.medianLatencyMs,
               currentRtt >= baseRtt + 35.0 {
                reasons.append("RSSI \(currentRssi) dBm · +\(Int((currentRtt - baseRtt).rounded())) ms vs avg")
            }

            if !reasons.isEmpty {
                let cooldownOK = spot.lastAnomalyAlertAt == nil ||
                    now.timeIntervalSince(spot.lastAnomalyAlertAt!) >= Self.anomalyCooldownSeconds
                if cooldownOK {
                    spot.lastAnomalyAlertAt = now
                    alert = RoomAnomalyAlert(
                        ssid: ssid,
                        roomName: spot.name,
                        currentQuality: measurement.qualityScore,
                        baselineQuality: Int(priorBaseline.medianQuality.rounded()),
                        summary: reasons[0]
                    )
                }
            }
        }

        spot.samples.append(measurement)
        if spot.samples.count > Self.maxSamplesPerSpot {
            spot.samples.removeFirst(spot.samples.count - Self.maxSamplesPerSpot)
        }
        if let latitude, let longitude {
            spot.latitude = latitude
            spot.longitude = longitude
        }
        if let normalizedBSSID = Self.normalizeBSSID(bssid),
           !spot.knownBSSIDs.contains(normalizedBSSID) {
            spot.knownBSSIDs.append(normalizedBSSID)
            if spot.knownBSSIDs.count > 6 {
                spot.knownBSSIDs.removeFirst(spot.knownBSSIDs.count - 6)
            }
        }

        profile.spots[idx] = spot
        profile.lastSeenAt = now
        profiles[ssid] = profile

        return alert
    }

    /// Switches `activeSpotID` when a mesh pod BSSID uniquely identifies one saved room.
    @discardableResult
    public mutating func autoMatchActiveSpot(ssid: String, bssid: String?) -> RoomSpot? {
        guard var profile = profiles[ssid],
              profile.isOptedIn,
              let normalizedBSSID = Self.normalizeBSSID(bssid) else {
            return nil
        }

        let matches = profile.spots.filter { $0.knownBSSIDs.contains(normalizedBSSID) }
        guard matches.count == 1, let match = matches.first else {
            return nil
        }
        guard profile.activeSpotID != match.id else {
            return nil
        }

        profile.activeSpotID = match.id
        profiles[ssid] = profile
        return match
    }

    /// Records a single probe state tick into the active UTC hour bucket for an opted-in SSID.
    /// Returns `true` if the tick was recorded.
    @discardableResult
    public mutating func recordNetworkHealthTick(
        ssid: String,
        state: SignalState,
        at now: Date = Date()
    ) -> Bool {
        guard var profile = profiles[ssid], profile.isOptedIn else {
            return false
        }
        guard state != .calibrating else {
            return false
        }

        let hourEpoch = floor(now.timeIntervalSince1970 / 3600.0) * 3600.0
        let hourStart = Date(timeIntervalSince1970: hourEpoch)
        let cutoff = now.addingTimeInterval(-Self.historyWindowDays * 86400.0)

        profile.healthBuckets.removeAll { $0.hourStart < cutoff }

        if let idx = profile.healthBuckets.firstIndex(where: { abs($0.hourStart.timeIntervalSince(hourStart)) < 1.0 }) {
            switch state {
            case .stable:
                profile.healthBuckets[idx].stableTicks += 1
            case .tremor:
                profile.healthBuckets[idx].tremorTicks += 1
            case .dropImminent, .offline:
                profile.healthBuckets[idx].dropTicks += 1
            case .calibrating:
                break
            }
        } else {
            var bucket = SSIDHealthBucket(hourStart: hourStart)
            switch state {
            case .stable:
                bucket.stableTicks = 1
            case .tremor:
                bucket.tremorTicks = 1
            case .dropImminent, .offline:
                bucket.dropTicks = 1
            case .calibrating:
                break
            }
            profile.healthBuckets.append(bucket)
            profile.healthBuckets.sort { $0.hourStart < $1.hourStart }
        }

        if profile.healthBuckets.count > 336 {
            profile.healthBuckets.removeFirst(profile.healthBuckets.count - 336)
        }
        if now > profile.lastSeenAt {
            profile.lastSeenAt = now
        }
        profiles[ssid] = profile
        return true
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return (sorted[mid - 1] + sorted[mid]) / 2.0
    }
}
