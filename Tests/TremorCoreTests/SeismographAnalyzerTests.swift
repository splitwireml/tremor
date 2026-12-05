import Foundation
import Testing
@testable import TremorCore

@Suite("SeismographAnalyzer Tests")
struct SeismographAnalyzerTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeSample(offset: Int, rttMs: Double?, method: ProbeMethod = .icmp) -> ProbeSample {
        ProbeSample(
            timestamp: start.addingTimeInterval(Double(offset)),
            rttMs: rttMs,
            sequence: UInt16(offset + 1),
            method: method
        )
    }

    @Test("Calibrates first samples without false warnings")
    func calibratesFirstThreeSamplesWithoutFalseAlert() {
        var analyzer = SeismographAnalyzer()

        let r1 = analyzer.ingest(makeSample(offset: 0, rttMs: 22))
        let r2 = analyzer.ingest(makeSample(offset: 1, rttMs: 24))
        let r3 = analyzer.ingest(makeSample(offset: 2, rttMs: 23))
        let r4 = analyzer.ingest(makeSample(offset: 3, rttMs: 22))

        #expect(r1.prediction.state == .calibrating)
        #expect(r2.prediction.state == .calibrating)
        #expect(r3.prediction.state == .calibrating)
        #expect(r4.prediction.state == .stable)
        #expect(r1.alert == nil)
        #expect(r2.alert == nil)
        #expect(r3.alert == nil)
        #expect(r4.alert == nil)
    }

    @Test("Single isolated spike does not trigger Tremor or Drop Imminent")
    func singleIsolatedSpikeDoesNotTriggerTremorOrDropImminent() {
        var analyzer = SeismographAnalyzer()
        for idx in 0..<6 {
            _ = analyzer.ingest(makeSample(offset: idx, rttMs: 22.0))
        }

        let blip = analyzer.ingest(makeSample(offset: 6, rttMs: 480.0))
        let nextCalm = analyzer.ingest(makeSample(offset: 7, rttMs: 22.0))

        #expect(blip.prediction.state == .stable)
        #expect(blip.alert == nil)
        #expect(nextCalm.prediction.state == .stable)
        #expect(nextCalm.alert == nil)
    }

    @Test("Recovery requires multiple consecutive calm ticks before returning to Stable")
    func recoveryRequiresMultipleConsecutiveCalmTicksBeforeStable() {
        var analyzer = SeismographAnalyzer()
        for idx in 0..<5 {
            _ = analyzer.ingest(makeSample(offset: idx, rttMs: 22.0))
        }

        // Sustained drop-imminent escalation
        for (offset, rtt) in [140.0, 185.0, 215.0, 235.0].enumerated() {
            _ = analyzer.ingest(makeSample(offset: 5 + offset, rttMs: rtt))
        }

        // First 3 calm ticks must NOT immediately flip back to .stable
        let c1 = analyzer.ingest(makeSample(offset: 9, rttMs: 22.0))
        let c2 = analyzer.ingest(makeSample(offset: 10, rttMs: 23.0))
        let c3 = analyzer.ingest(makeSample(offset: 11, rttMs: 22.0))
        #expect(c1.prediction.state != .stable)
        #expect(c2.prediction.state != .stable)
        #expect(c3.prediction.state != .stable)

        // Sustained calm ticks should eventually restore .stable
        var settledState = c3.prediction.state
        for extra in 12..<18 {
            settledState = analyzer.ingest(makeSample(offset: extra, rttMs: 22.0)).prediction.state
        }
        #expect(settledState == .stable)
    }

    @Test("Steady low-variance connection stays stable with low risk")
    func steadyNetworkRemainsStable() {
        var analyzer = SeismographAnalyzer()
        let rtts = [22.0, 23.0, 24.0, 21.5, 22.5, 23.0, 24.0, 22.0, 23.5, 22.8]

        var last: (prediction: DropPrediction, alert: AlertEvent?)!
        for (idx, rtt) in rtts.enumerated() {
            last = analyzer.ingest(makeSample(offset: idx, rttMs: rtt))
            #expect(last.alert == nil)
        }

        #expect(last.prediction.state == .stable)
        #expect(last.prediction.riskScore < 20)
        #expect(last.prediction.lossPercent == 0)
    }

    @Test("Sustained large latency spike above past baseline triggers drop imminent alert")
    func suddenLatencySpikeTriggersDropImminent() {
        var analyzer = SeismographAnalyzer()
        for idx in 0..<6 {
            _ = analyzer.ingest(makeSample(offset: idx, rttMs: 24.0))
        }

        let spike1 = analyzer.ingest(makeSample(offset: 6, rttMs: 170.0))
        let spike2 = analyzer.ingest(makeSample(offset: 7, rttMs: 195.0))
        let spike3 = analyzer.ingest(makeSample(offset: 8, rttMs: 215.0))
        let spike4 = analyzer.ingest(makeSample(offset: 9, rttMs: 230.0))

        #expect(spike1.prediction.state != .dropImminent)
        let outcomes = [spike1, spike2, spike3, spike4]
        #expect(outcomes.contains { $0.prediction.state == .dropImminent })
        #expect(outcomes.contains { $0.alert != nil })
        #expect((spike4.prediction.deltaMs ?? 0) > 100)
        #expect(spike4.prediction.reasons.contains { $0.contains("above baseline") })
    }

    @Test("TunnelSimulator predicts signal drop before blackout and notifies recovery")
    func tunnelSimulatorPredictsDropBeforeBlackoutAndNotifiesRecovery() {
        var analyzer = SeismographAnalyzer(alertCooldownSeconds: 45.0)
        var firstWarningStep: Int?
        var droppedOffline = false
        var connectionLostAlerts = 0
        var restoredStep: Int?

        for idx in 0..<TunnelSimulator.sequenceRttsMs.count {
            let sample = TunnelSimulator.sample(at: idx, startDate: start, interval: 1.0)
            let pathOK = sample.rttMs != nil || idx < 11
            let outcome = analyzer.ingest(sample, networkPathSatisfied: pathOK)

            if case .dropImminent = outcome.alert, firstWarningStep == nil {
                firstWarningStep = idx
            }
            if case .connectionLost = outcome.alert {
                connectionLostAlerts += 1
            }
            if case .connectionRestored = outcome.alert {
                restoredStep = idx
            }
            if outcome.prediction.state == .offline {
                droppedOffline = true
            }
        }

        // First timeout in TunnelSimulator is at index 9; warning must fire BEFORE index 9!
        #expect(firstWarningStep != nil)
        #expect((firstWarningStep ?? 99) < 9)
        #expect(droppedOffline)
        #expect(connectionLostAlerts == 0) // Suppressed because early warning already alerted for this tunnel incident
        #expect(restoredStep != nil)
    }

    @Test("Jitter burst elevates risk above steady baseline")
    func jitterBurstRaisesRisk() {
        var analyzer = SeismographAnalyzer()
        for idx in 0..<5 {
            _ = analyzer.ingest(makeSample(offset: idx, rttMs: 22.0))
        }

        let burst = [88.0, 20.0, 95.0, 21.0, 102.0]
        var maxRisk = 0
        var sawJitterReason = false
        for (offset, rtt) in burst.enumerated() {
            let result = analyzer.ingest(makeSample(offset: 5 + offset, rttMs: rtt))
            maxRisk = max(maxRisk, result.prediction.riskScore)
            if result.prediction.reasons.contains(where: { $0.contains("Jitter") }) {
                sawJitterReason = true
            }
        }

        #expect(maxRisk >= 35)
        #expect(sawJitterReason)
    }

    @Test("Cooldown prevents duplicate drop alerts inside window")
    func cooldownSuppressesRapidDuplicateAlerts() {
        var analyzer = SeismographAnalyzer(alertCooldownSeconds: 60.0)
        for idx in 0..<5 {
            _ = analyzer.ingest(makeSample(offset: idx, rttMs: 22.0))
        }

        // First incident at t=5..8 (sustained)
        let incidentA = [
            analyzer.ingest(makeSample(offset: 5, rttMs: 165.0)),
            analyzer.ingest(makeSample(offset: 6, rttMs: 195.0)),
            analyzer.ingest(makeSample(offset: 7, rttMs: 215.0)),
            analyzer.ingest(makeSample(offset: 8, rttMs: 230.0))
        ]
        let firstAlertCount = incidentA.compactMap(\.alert).count
        #expect(firstAlertCount == 1)

        // Brief calm window at t=9..14
        for idx in 9...14 {
            _ = analyzer.ingest(makeSample(offset: idx, rttMs: 22.0))
        }

        // Second sustained spike at t=15..18 still within 60s cooldown
        let incidentB = [
            analyzer.ingest(makeSample(offset: 15, rttMs: 175.0)),
            analyzer.ingest(makeSample(offset: 16, rttMs: 205.0)),
            analyzer.ingest(makeSample(offset: 17, rttMs: 225.0)),
            analyzer.ingest(makeSample(offset: 18, rttMs: 240.0))
        ]
        let secondDropAlerts = incidentB.compactMap { outcome -> AlertEvent? in
            if case .dropImminent = outcome.alert { return outcome.alert }
            return nil
        }
        #expect(secondDropAlerts.isEmpty)
    }

    @Test("Sensitivity preset scales risk score predictably")
    func sensitivityAffectsRiskScore() {
        var sensitive = SeismographAnalyzer(sensitivity: .sensitive)
        var relaxed = SeismographAnalyzer(sensitivity: .relaxed)

        let sequence = [22.0, 23.0, 22.0, 24.0, 58.0, 74.0]
        var sensitiveScore = 0
        var relaxedScore = 0

        for (idx, rtt) in sequence.enumerated() {
            sensitiveScore = sensitive.ingest(makeSample(offset: idx, rttMs: rtt)).prediction.riskScore
            relaxedScore = relaxed.ingest(makeSample(offset: idx, rttMs: rtt)).prediction.riskScore
        }

        #expect(sensitiveScore > relaxedScore)
    }
}
