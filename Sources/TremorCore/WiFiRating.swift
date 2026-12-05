import Foundation

public enum WiFiGrade: String, Sendable, Equatable, CaseIterable {
    case aPlus = "A+"
    case a = "A"
    case aMinus = "A-"
    case bPlus = "B+"
    case b = "B"
    case bMinus = "B-"
    case cPlus = "C+"
    case c = "C"
    case d = "D"
    case f = "F"

    public static func from(score: Int) -> WiFiGrade {
        switch score {
        case 95...: return .aPlus
        case 90...94: return .a
        case 85...89: return .aMinus
        case 80...84: return .bPlus
        case 75...79: return .b
        case 70...74: return .bMinus
        case 63...69: return .cPlus
        case 55...62: return .c
        case 45...54: return .d
        default: return .f
        }
    }

    public var isPassing: Bool {
        switch self {
        case .aPlus, .a, .aMinus, .bPlus, .b, .bMinus, .cPlus, .c:
            return true
        case .d, .f:
            return false
        }
    }
}

public enum RatingConfidenceLevel: String, Sendable, Equatable {
    case new = "New"
    case learning = "Learning"
    case reliable = "Reliable"
    case established = "Established"

    public var rank: Int {
        switch self {
        case .new: return 0
        case .learning: return 1
        case .reliable: return 2
        case .established: return 3
        }
    }
}

public enum RatingTrend: Sendable, Equatable {
    case improving(delta: Int)
    case steady
    case declining(delta: Int)
    case building

    public var badgeText: String {
        switch self {
        case let .improving(delta):
            return "Improving +\(delta)"
        case .steady:
            return "Steady"
        case let .declining(delta):
            return "Declining -\(abs(delta))"
        case .building:
            return "Building"
        }
    }
}

public struct RoomRating: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let score: Int
    public let grade: WiFiGrade
    public let sampleCount: Int
    public let medianRssiDbm: Double?
    public let medianLatencyMs: Double?
    public let medianDownloadMbps: Double?

    public init(
        id: UUID,
        name: String,
        score: Int,
        grade: WiFiGrade,
        sampleCount: Int,
        medianRssiDbm: Double?,
        medianLatencyMs: Double?,
        medianDownloadMbps: Double?
    ) {
        self.id = id
        self.name = name
        self.score = score
        self.grade = grade
        self.sampleCount = sampleCount
        self.medianRssiDbm = medianRssiDbm
        self.medianLatencyMs = medianLatencyMs
        self.medianDownloadMbps = medianDownloadMbps
    }
}

public struct WiFiRating: Sendable, Equatable {
    public let ssid: String
    public let isRated: Bool
    public let overallScore: Int
    public let grade: WiFiGrade
    public let coverageScore: Int
    public let stabilityScore: Int
    public let signalScore: Int
    public let speedLatencyScore: Int
    public let confidence: RatingConfidenceLevel
    public let confidenceProgress: Double
    public let trend: RatingTrend
    public let bestRoom: RoomRating?
    public let weakestRoom: RoomRating?
    public let roomRatings: [RoomRating]
    public let totalSamples: Int
    public let trackedDays: Double
    public let summary: String

    public init(
        ssid: String,
        isRated: Bool = true,
        overallScore: Int,
        grade: WiFiGrade,
        coverageScore: Int,
        stabilityScore: Int,
        signalScore: Int,
        speedLatencyScore: Int,
        confidence: RatingConfidenceLevel,
        confidenceProgress: Double,
        trend: RatingTrend,
        bestRoom: RoomRating?,
        weakestRoom: RoomRating?,
        roomRatings: [RoomRating],
        totalSamples: Int,
        trackedDays: Double,
        summary: String
    ) {
        self.ssid = ssid
        self.isRated = isRated
        self.overallScore = overallScore
        self.grade = grade
        self.coverageScore = coverageScore
        self.stabilityScore = stabilityScore
        self.signalScore = signalScore
        self.speedLatencyScore = speedLatencyScore
        self.confidence = confidence
        self.confidenceProgress = confidenceProgress
        self.trend = trend
        self.bestRoom = bestRoom
        self.weakestRoom = weakestRoom
        self.roomRatings = roomRatings
        self.totalSamples = totalSamples
        self.trackedDays = trackedDays
        self.summary = summary
    }
}

public enum WiFiRatingEngine {
    public static func evaluate(
        profile: SSIDHeatMapProfile,
        store: WiFiHeatMapStore,
        now: Date = Date()
    ) -> WiFiRating? {
        guard profile.isOptedIn else { return nil }

        let cutoff = now.addingTimeInterval(-WiFiHeatMapStore.historyWindowDays * 86400.0)
        var roomRatings: [RoomRating] = []
        roomRatings.reserveCapacity(profile.spots.count)

        var allWindowSamples: [RoomMeasurement] = []
        var baselineCoverageQualities: [Double] = []
        var baselineSignalScores: [Double] = []
        var baselineSpeedLatencyScores: [Double] = []

        for spot in profile.spots {
            let baseline = store.baseline(for: spot, now: now)
            let windowSamples = spot.samples.filter { $0.timestamp >= cutoff }
            allWindowSamples.append(contentsOf: windowSamples)

            let effectiveScore = Int(baseline.medianQuality.rounded())
            let rating = RoomRating(
                id: spot.id,
                name: spot.name,
                score: effectiveScore,
                grade: WiFiGrade.from(score: effectiveScore),
                sampleCount: baseline.sampleCount,
                medianRssiDbm: baseline.medianRssiDbm,
                medianLatencyMs: baseline.medianLatencyMs,
                medianDownloadMbps: baseline.medianDownloadMbps
            )
            roomRatings.append(rating)

            if baseline.sampleCount > 0 {
                baselineCoverageQualities.append(baseline.medianQuality)
                baselineSignalScores.append(signalPillar(rssiDbm: baseline.medianRssiDbm))
                baselineSpeedLatencyScores.append(
                    speedLatencyPillar(
                        downloadMbps: baseline.medianDownloadMbps,
                        latencyMs: baseline.medianLatencyMs
                    )
                )
            }
        }

        let sortedRooms = roomRatings.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        let bestRoom = sortedRooms.first
        let weakestRoom = sortedRooms.count >= 2 ? sortedRooms.last : nil

        // Tracked span across room samples and hourly health buckets within 14-day window
        let activeBuckets = profile.healthBuckets.filter { $0.hourStart >= cutoff && $0.totalTicks > 0 }
        let timestamps: [Date] = allWindowSamples.map(\.timestamp) + activeBuckets.map(\.hourStart)
        let trackedDays: Double
        if let earliest = timestamps.min() {
            let span = max(0.0, now.timeIntervalSince(earliest))
            trackedDays = min(WiFiHeatMapStore.historyWindowDays, span / 86400.0)
        } else {
            trackedDays = 0.0
        }

        // Pillar 1: Coverage (30%)
        let coverageScore: Int
        if baselineCoverageQualities.isEmpty {
            coverageScore = 50
        } else {
            let meanRoomScore = baselineCoverageQualities.reduce(0.0, +) / Double(baselineCoverageQualities.count)
            let minRoomScore = baselineCoverageQualities.min() ?? meanRoomScore
            let deadZones = baselineCoverageQualities.filter { $0 < 55.0 }.count
            let rawCoverage = (0.70 * meanRoomScore) + (0.30 * minRoomScore) - Double(deadZones * 6)
            coverageScore = clampScore(rawCoverage)
        }

        // Pillar 2: Stability (30%)
        let stabilityScore = computeStabilityScore(
            buckets: activeBuckets,
            samples: allWindowSamples
        )

        // Pillar 3: Signal (20%)
        let signalScore: Int
        if baselineSignalScores.isEmpty {
            signalScore = 50
        } else {
            let meanSignal = baselineSignalScores.reduce(0.0, +) / Double(baselineSignalScores.count)
            signalScore = clampScore(meanSignal)
        }

        // Pillar 4: Speed & Latency (20%)
        let speedLatencyScore: Int
        if baselineSpeedLatencyScores.isEmpty {
            speedLatencyScore = 50
        } else {
            let meanSL = baselineSpeedLatencyScores.reduce(0.0, +) / Double(baselineSpeedLatencyScores.count)
            speedLatencyScore = clampScore(meanSL)
        }

        let weighted = (0.30 * Double(coverageScore)) +
            (0.30 * Double(stabilityScore)) +
            (0.20 * Double(signalScore)) +
            (0.20 * Double(speedLatencyScore))
        let overallScore = clampScore(weighted)
        let grade = WiFiGrade.from(score: overallScore)

        let totalSamples = allWindowSamples.count
        let totalBucketTicks = activeBuckets.reduce(0) { $0 + $1.totalTicks }
        let roomCount = profile.spots.count

        let (confidence, confidenceProgress) = evaluateConfidence(
            roomCount: roomCount,
            totalSamples: totalSamples,
            totalBucketTicks: totalBucketTicks,
            trackedDays: trackedDays
        )

        let trend = evaluateTrend(
            samples: allWindowSamples,
            buckets: activeBuckets,
            now: now
        )

        let summary = buildSummary(
            roomCount: roomCount,
            totalSamples: totalSamples,
            confidence: confidence,
            bestRoom: bestRoom,
            weakestRoom: weakestRoom,
            stabilityScore: stabilityScore
        )

        return WiFiRating(
            ssid: profile.ssid,
            isRated: totalSamples > 0,
            overallScore: overallScore,
            grade: grade,
            coverageScore: coverageScore,
            stabilityScore: stabilityScore,
            signalScore: signalScore,
            speedLatencyScore: speedLatencyScore,
            confidence: confidence,
            confidenceProgress: confidenceProgress,
            trend: trend,
            bestRoom: bestRoom,
            weakestRoom: weakestRoom,
            roomRatings: roomRatings,
            totalSamples: totalSamples,
            trackedDays: trackedDays,
            summary: summary
        )
    }

    // MARK: - Pillar Helpers

    private static func computeStabilityScore(
        buckets: [SSIDHealthBucket],
        samples: [RoomMeasurement]
    ) -> Int {
        let totalTicks = buckets.reduce(0) { $0 + $1.totalTicks }
        if totalTicks > 0 {
            let stable = buckets.reduce(0) { $0 + $1.stableTicks }
            let tremor = buckets.reduce(0) { $0 + $1.tremorTicks }
            let drop = buckets.reduce(0) { $0 + $1.dropTicks }
            let stableRatio = Double(stable) / Double(totalTicks)
            let tremorRatio = Double(tremor) / Double(totalTicks)
            let dropRatio = Double(drop) / Double(totalTicks)
            let raw = (stableRatio * 100.0) - (tremorRatio * 35.0) - (dropRatio * 85.0)
            return clampScore(raw)
        }

        guard !samples.isEmpty else { return 50 }
        let avgQuality = Double(samples.map(\.qualityScore).reduce(0, +)) / Double(samples.count)
        return clampScore(avgQuality)
    }

    private static func signalPillar(rssiDbm: Double?) -> Double {
        guard let rssi = rssiDbm else { return 55.0 }
        // Maps -88 dBm -> 0, -44 dBm -> 100
        let normalized = (rssi + 88.0) / 44.0
        return max(0.0, min(100.0, normalized * 100.0))
    }

    private static func speedLatencyPillar(downloadMbps: Double?, latencyMs: Double?) -> Double {
        let dlScore: Double? = downloadMbps.map { dl in
            // 100+ Mbps saturates at 100; smooth log-like curve on lower speeds
            let capped = max(0.0, min(100.0, dl))
            return max(10.0, min(100.0, (capped / 100.0) * 100.0))
        }
        let rttScore: Double? = latencyMs.map { rtt in
            // <= 15 ms -> 100; 150 ms -> 0
            max(0.0, min(100.0, 100.0 - ((rtt - 15.0) / 1.35)))
        }

        switch (dlScore, rttScore) {
        case let (.some(dl), .some(rtt)):
            return (0.55 * dl) + (0.45 * rtt)
        case let (.some(dl), .none):
            return dl
        case let (.none, .some(rtt)):
            return rtt
        case (.none, .none):
            return 55.0
        }
    }

    // MARK: - Confidence & Trend

    private static func evaluateConfidence(
        roomCount: Int,
        totalSamples: Int,
        totalBucketTicks: Int,
        trackedDays: Double
    ) -> (RatingConfidenceLevel, Double) {
        let dayProgress = min(1.0, trackedDays / 7.0)
        let sampleProgress = min(1.0, (Double(totalSamples) + Double(totalBucketTicks) / 180.0) / 25.0)
        let roomProgress = min(1.0, Double(roomCount) / 3.0)
        let progress = max(0.0, min(1.0, (0.45 * dayProgress) + (0.35 * sampleProgress) + (0.20 * roomProgress)))

        if trackedDays >= 7.0 && totalSamples >= 25 && roomCount >= 3 {
            return (.established, 1.0)
        }
        if trackedDays >= 3.0 && totalSamples >= 12 && roomCount >= 2 {
            return (.reliable, max(progress, 0.65))
        }
        if totalSamples >= 4 || totalBucketTicks >= 60 {
            return (.learning, max(progress, 0.25))
        }
        return (.new, progress)
    }

    private static func evaluateTrend(
        samples: [RoomMeasurement],
        buckets: [SSIDHealthBucket],
        now: Date
    ) -> RatingTrend {
        let splitDate = now.addingTimeInterval(-48.0 * 3600.0)

        let recentSamples = samples.filter { $0.timestamp >= splitDate }
        let olderSamples = samples.filter { $0.timestamp < splitDate }

        if recentSamples.count >= 2 && olderSamples.count >= 2 {
            let recentAvg = Double(recentSamples.map(\.qualityScore).reduce(0, +)) / Double(recentSamples.count)
            let olderAvg = Double(olderSamples.map(\.qualityScore).reduce(0, +)) / Double(olderSamples.count)
            let delta = Int((recentAvg - olderAvg).rounded())
            if delta >= 4 { return .improving(delta: delta) }
            if delta <= -4 { return .declining(delta: abs(delta)) }
            return .steady
        }

        let recentBuckets = buckets.filter { $0.hourStart >= splitDate && $0.totalTicks > 0 }
        let olderBuckets = buckets.filter { $0.hourStart < splitDate && $0.totalTicks > 0 }

        let recentTicks = recentBuckets.reduce(0) { $0 + $1.totalTicks }
        let olderTicks = olderBuckets.reduce(0) { $0 + $1.totalTicks }

        if recentTicks >= 10 && olderTicks >= 10 {
            let recentScore = Double(computeStabilityScore(buckets: recentBuckets, samples: []))
            let olderScore = Double(computeStabilityScore(buckets: olderBuckets, samples: []))
            let delta = Int((recentScore - olderScore).rounded())
            if delta >= 4 { return .improving(delta: delta) }
            if delta <= -4 { return .declining(delta: abs(delta)) }
            return .steady
        }

        return .building
    }

    private static func buildSummary(
        roomCount: Int,
        totalSamples: Int,
        confidence: RatingConfidenceLevel,
        bestRoom: RoomRating?,
        weakestRoom: RoomRating?,
        stabilityScore: Int
    ) -> String {
        if roomCount == 0 || totalSamples == 0 {
            return "Tap a room below to log your first signal sample"
        }
        if let best = bestRoom, let weak = weakestRoom, best.id != weak.id, best.score - weak.score >= 12 {
            return "Strongest in \(best.name) (\(best.grade.rawValue)); weakest in \(weak.name) (\(weak.grade.rawValue))"
        }
        if stabilityScore < 70 {
            return "Frequent latency tremors lowered stability"
        }
        switch confidence {
        case .new:
            return "Early score — keep logging rooms over time"
        case .learning:
            return "Building 14-day baseline across rooms"
        case .reliable, .established:
            if let best = bestRoom {
                return "Consistent coverage led by \(best.name) (\(best.grade.rawValue))"
            }
            return "Steady 14-day Wi-Fi performance"
        }
    }

    private static func clampScore(_ value: Double) -> Int {
        max(0, min(100, Int(value.rounded())))
    }
}
