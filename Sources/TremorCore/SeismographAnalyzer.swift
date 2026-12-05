import Foundation

/// Predictive latency seismograph analyzer comparing real-time packet behavior against rolling baseline.
public struct SeismographAnalyzer: Sendable {
    public private(set) var history: RingBuffer<ProbeSample>
    public private(set) var sensitivity: Sensitivity
    public private(set) var alertCooldownSeconds: Double

    private var baselineMs: Double?
    private var baselineDeviationMs: Double = 3.0
    private var jitterMs: Double = 0.0
    private var lastValidRttMs: Double?
    private var previousEffectiveRttMs: Double?
    private var consecutiveTimeouts: Int = 0
    private var validSampleCount: Int = 0

    private var currentState: SignalState = .calibrating
    private var elevatedStreak: Int = 0
    private var healthyStreak: Int = 0
    private var lastWarningDate: Date?
    private var hadActiveIncident: Bool = false
    private var warnedThisIncident: Bool = false

    public init(
        capacity: Int = 120,
        sensitivity: Sensitivity = .balanced,
        alertCooldownSeconds: Double = 45.0
    ) {
        self.history = RingBuffer<ProbeSample>(capacity: capacity)
        self.sensitivity = sensitivity
        self.alertCooldownSeconds = max(0, alertCooldownSeconds)
    }

    public mutating func updateSensitivity(_ sensitivity: Sensitivity) {
        self.sensitivity = sensitivity
    }

    public mutating func updateAlertCooldown(_ seconds: Double) {
        self.alertCooldownSeconds = max(0, seconds)
    }

    public mutating func reset() {
        history.removeAll()
        baselineMs = nil
        baselineDeviationMs = 3.0
        jitterMs = 0.0
        lastValidRttMs = nil
        previousEffectiveRttMs = nil
        consecutiveTimeouts = 0
        validSampleCount = 0
        currentState = .calibrating
        elevatedStreak = 0
        healthyStreak = 0
        lastWarningDate = nil
        hadActiveIncident = false
        warnedThisIncident = false
    }

    @discardableResult
    public mutating func ingest(
        _ sample: ProbeSample,
        networkPathSatisfied: Bool = true,
        bypassCooldown: Bool = false
    ) -> (prediction: DropPrediction, alert: AlertEvent?) {
        history.append(sample)

        if let rtt = sample.rttMs {
            consecutiveTimeouts = 0
            validSampleCount += 1

            if let prev = lastValidRttMs {
                let diff = abs(rtt - prev)
                jitterMs = jitterMs == 0 ? diff : (jitterMs * 0.75 + diff * 0.25)
            }
            lastValidRttMs = rtt

            if let currentBase = baselineMs {
                let isWarmup = validSampleCount <= 4
                let isHealthySample = rtt <= max(currentBase * 1.45, currentBase + 18.0) &&
                    currentState != .dropImminent &&
                    currentState != .offline

                // Slow baseline adaptation while degrading so sustained climbs keep a sharp delta.
                let alpha: Double = isWarmup ? 0.35 : (isHealthySample ? 0.06 : 0.008)
                let updatedBase = currentBase * (1.0 - alpha) + rtt * alpha
                baselineMs = updatedBase

                if isWarmup || isHealthySample {
                    let absError = abs(rtt - updatedBase)
                    baselineDeviationMs = max(2.0, baselineDeviationMs * 0.90 + absError * 0.10)
                }
            } else {
                baselineMs = rtt
            }
        } else {
            consecutiveTimeouts += 1
        }

        let recent10 = history.suffix(10)
        let recentValid = recent10.compactMap(\.rttMs)
        let timeoutCount10 = recent10.reduce(0) { $0 + ($1.rttMs == nil ? 1 : 0) }
        let lossPercent = recent10.isEmpty ? 0.0 : (Double(timeoutCount10) / Double(recent10.count)) * 100.0

        let shortValid = recentValid.suffix(3)
        let shortMeanMs: Double? = shortValid.isEmpty ? nil : (shortValid.reduce(0, +) / Double(shortValid.count))

        let rawDeltaMs: Double?
        if let rtt = sample.rttMs, let base = baselineMs {
            rawDeltaMs = rtt - base
        } else {
            rawDeltaMs = nil
        }

        // Smooth current latency slightly toward previous sample while preserving sharp spikes.
        let effectiveRtt: Double?
        if let rtt = sample.rttMs {
            if let prev = previousEffectiveRttMs {
                effectiveRtt = rtt * 0.70 + prev * 0.30
            } else {
                effectiveRtt = rtt
            }
            previousEffectiveRttMs = effectiveRtt
        } else {
            effectiveRtt = previousEffectiveRttMs ?? shortMeanMs
        }

        let slopeSamples = Array(recentValid.suffix(6))
        let slopeMsPerSample = linearSlope(slopeSamples)

        // Compute weighted drop-risk score (0...100)
        var rawScore = 0.0

        // 1. Delta / Spike component (0...40 pts)
        if let effective = effectiveRtt, let base = baselineMs {
            let positiveDelta = max(0.0, effective - base)
            let ratio = effective / max(base, 8.0)
            let zScore = positiveDelta / max(baselineDeviationMs, 4.0)

            var deltaPoints = 0.0
            if positiveDelta > 10.0 {
                deltaPoints += min(28.0, (positiveDelta - 10.0) * 0.28)
            }
            if ratio > 1.45 {
                deltaPoints += min(18.0, (ratio - 1.45) * 9.5)
            }
            if zScore > 2.5 && positiveDelta > 15.0 {
                deltaPoints += min(10.0, (zScore - 2.5) * 2.2)
            }
            rawScore += min(42.0, deltaPoints)
        }

        // 2. Rising slope component (0...28 pts) — predicts underground/tunnel fade early
        if slopeSamples.count >= 4, slopeMsPerSample > 5.0 {
            let effectiveDelta = (effectiveRtt ?? 0) - (baselineMs ?? 0)
            if effectiveDelta > 10.0 {
                rawScore += min(28.0, (slopeMsPerSample - 4.0) * 1.35)
            }
        }

        // 3. Jitter burst component (0...22 pts)
        let jitterBaselineFloor = max(14.0, baselineDeviationMs * 2.5)
        if jitterMs > jitterBaselineFloor {
            rawScore += min(22.0, (jitterMs - jitterBaselineFloor) * 0.60)
        }

        // 4. Packet loss & timeouts (0...60 pts)
        let timeoutPts: Double
        if consecutiveTimeouts == 1 {
            timeoutPts = 30.0
        } else if consecutiveTimeouts >= 2 {
            timeoutPts = 60.0
        } else {
            timeoutPts = 0.0
        }
        let slidingLossPts = min(40.0, lossPercent * 0.85)
        let lossPts = max(timeoutPts, slidingLossPts) + min(15.0, min(timeoutPts, slidingLossPts) * 0.35)
        rawScore += min(65.0, lossPts)

        var riskScore = Int((rawScore * sensitivity.multiplier).rounded())
        riskScore = max(0, min(100, riskScore))

        if !networkPathSatisfied || consecutiveTimeouts >= 3 {
            riskScore = 100
        }

        // State transition with calibration and hysteresis
        let nextState: SignalState
        if !networkPathSatisfied || consecutiveTimeouts >= 3 {
            elevatedStreak = 0
            healthyStreak = 0
            nextState = .offline
        } else if validSampleCount < 3 {
            elevatedStreak = 0
            healthyStreak = 0
            nextState = .calibrating
        } else if riskScore >= 65 {
            elevatedStreak += 1
            healthyStreak = 0
            if elevatedStreak >= 2 || riskScore >= 76 || consecutiveTimeouts >= 2 {
                nextState = .dropImminent
            } else {
                nextState = (currentState == .dropImminent) ? .dropImminent : .tremor
            }
        } else if riskScore >= 35 {
            elevatedStreak = 0
            healthyStreak = 0
            nextState = .tremor
        } else {
            elevatedStreak = 0
            healthyStreak += 1
            if currentState == .dropImminent || currentState == .offline {
                if riskScore < 28 && healthyStreak >= 2 && consecutiveTimeouts == 0 {
                    nextState = .stable
                } else {
                    nextState = .tremor
                }
            } else {
                nextState = .stable
            }
        }

        let reasons = buildReasons(
            nextState: nextState,
            networkPathSatisfied: networkPathSatisfied,
            rawDeltaMs: rawDeltaMs,
            slopeMsPerSample: slopeMsPerSample,
            lossPercent: lossPercent
        )

        let prediction = DropPrediction(
            state: nextState,
            riskScore: riskScore,
            currentMs: sample.rttMs,
            baselineMs: baselineMs,
            deltaMs: rawDeltaMs,
            jitterMs: jitterMs,
            slopeMsPerSample: slopeMsPerSample,
            lossPercent: lossPercent,
            consecutiveTimeouts: consecutiveTimeouts,
            reasons: reasons
        )

        // Alert gating with cooldown and incident deduplication
        var emittedAlert: AlertEvent?
        let cooldownElapsed: Bool
        if bypassCooldown || lastWarningDate == nil {
            cooldownElapsed = true
        } else {
            cooldownElapsed = sample.timestamp.timeIntervalSince(lastWarningDate!) >= alertCooldownSeconds
        }

        switch nextState {
        case .dropImminent where currentState != .dropImminent:
            hadActiveIncident = true
            if cooldownElapsed {
                emittedAlert = .dropImminent(prediction)
                lastWarningDate = sample.timestamp
                warnedThisIncident = true
            }
        case .offline where currentState != .offline:
            hadActiveIncident = true
            if !warnedThisIncident && cooldownElapsed {
                emittedAlert = .connectionLost(prediction)
                lastWarningDate = sample.timestamp
                warnedThisIncident = true
            }
        case .stable where hadActiveIncident:
            if warnedThisIncident {
                let settledMs = sample.rttMs ?? shortMeanMs ?? baselineMs ?? 0
                emittedAlert = .connectionRestored(currentMs: settledMs)
            }
            hadActiveIncident = false
            warnedThisIncident = false
        default:
            break
        }

        currentState = nextState
        return (prediction, emittedAlert)
    }

    private func buildReasons(
        nextState: SignalState,
        networkPathSatisfied: Bool,
        rawDeltaMs: Double?,
        slopeMsPerSample: Double,
        lossPercent: Double
    ) -> [String] {
        var list: [String] = []

        if !networkPathSatisfied {
            list.append("No active network route")
        }
        if consecutiveTimeouts >= 3 {
            list.append("\(consecutiveTimeouts) consecutive timeouts")
        } else if consecutiveTimeouts == 2 {
            list.append("2 packets timed out")
        } else if consecutiveTimeouts == 1 {
            list.append("Packet timed out")
        }

        if let delta = rawDeltaMs, delta >= 20.0 {
            list.append("RTT +\(Int(delta.rounded())) ms above baseline")
        }
        if slopeMsPerSample >= 6.0 && (rawDeltaMs ?? 0) > 10.0 {
            list.append("Climbing +\(Int(slopeMsPerSample.rounded())) ms/sample")
        }
        if jitterMs >= max(18.0, baselineDeviationMs * 3.0) {
            list.append("Jitter burst (\(Int(jitterMs.rounded())) ms)")
        }
        if lossPercent >= 10.0 && consecutiveTimeouts == 0 {
            list.append("\(Int(lossPercent.rounded()))% recent packet loss")
        }

        if list.isEmpty {
            if nextState == .calibrating {
                list.append("Calibrating baseline (\(min(validSampleCount, 3))/3)...")
            } else if let delta = rawDeltaMs {
                let sign = delta >= 0 ? "+" : ""
                list.append("Steady signal (Δ \(sign)\(Int(delta.rounded())) ms)")
            } else {
                list.append("Signal steady")
            }
        }

        return list
    }

    private func linearSlope(_ values: [Double]) -> Double {
        let n = values.count
        guard n >= 2 else { return 0 }

        let countDouble = Double(n)
        var sumX = 0.0
        var sumY = 0.0
        var sumXX = 0.0
        var sumXY = 0.0

        for (index, y) in values.enumerated() {
            let x = Double(index)
            sumX += x
            sumY += y
            sumXX += x * x
            sumXY += x * y
        }

        let denominator = countDouble * sumXX - sumX * sumX
        guard abs(denominator) > 1e-9 else { return 0 }
        return (countDouble * sumXY - sumX * sumY) / denominator
    }
}
