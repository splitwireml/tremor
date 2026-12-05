import Foundation

/// Replays a realistic metro tunnel transition (steady -> climbing tremors -> dropout -> recovery).
public enum TunnelSimulator {
    /// 20-tick sequence of RTT values in milliseconds (`nil` represents packet timeout).
    public static let sequenceRttsMs: [Double?] = [
        23, 25, 22, 24,            // Above ground steady signal
        44, 72, 118, 174, 232,     // Entering underground tunnel (rising slope + delta)
        nil, nil, nil, nil,        // Deep underground blackout
        148, 86, 41,               // Emerging from tunnel
        26, 24, 22, 23             // Restored steady signal
    ]

    public static func sample(at index: Int, startDate: Date = Date(), interval: TimeInterval = 1.0) -> ProbeSample {
        let clamped = max(0, min(index, sequenceRttsMs.count - 1))
        return ProbeSample(
            timestamp: startDate.addingTimeInterval(Double(clamped) * interval),
            rttMs: sequenceRttsMs[clamped],
            sequence: UInt16(clamped + 1),
            method: .simulated
        )
    }
}
