import Testing
@testable import TremorCore

@Suite("SpeedTester & ThroughputWindow Tests")
struct SpeedTesterTests {
    @Test("Zero bytes or zero elapsed returns 0 Mbps safely")
    func emptyWindowReturnsZero() {
        let window = ThroughputWindow(warmupSeconds: 0.6)
        #expect(window.steadyStateMbps(at: 0) == 0)
        #expect(window.steadyStateMbps(at: 3.0) == 0)
        #expect(window.recentMbps(at: 1.0) == 0)
    }

    @Test("Steady-state calculation excludes slow-start warmup ramp")
    func steadyStateExcludesWarmup() {
        var window = ThroughputWindow(warmupSeconds: 1.0)

        // Warmup 0..1s: slow-start ramp totaling 1 MB (8 Mbps during warmup)
        window.record(elapsedSeconds: 0.5, bytesDelta: 250_000)
        window.record(elapsedSeconds: 1.0, bytesDelta: 750_000)

        // Steady-state 1..4s (3 seconds): constant 10 MB/s = 80 Mbps
        window.record(elapsedSeconds: 2.0, bytesDelta: 10_000_000)
        window.record(elapsedSeconds: 3.0, bytesDelta: 10_000_000)
        window.record(elapsedSeconds: 4.0, bytesDelta: 10_000_000)

        let steadyMbps = window.steadyStateMbps(at: 4.0)
        // Total over 4s would be 31 MB * 8 / 4 = 62 Mbps, whereas true steady-state is 80 Mbps!
        #expect(steadyMbps > 79.0)
        #expect(steadyMbps < 81.0)
    }

    @Test("Short transfer finishing before warmup completes falls back cleanly")
    func shortTransferFallback() {
        var window = ThroughputWindow(warmupSeconds: 0.6)
        window.record(elapsedSeconds: 0.2, bytesDelta: 1_000_000)
        window.record(elapsedSeconds: 0.4, bytesDelta: 1_500_000)

        // 2.5 MB over 0.4s = 50 Mbps
        let mbps = window.steadyStateMbps(at: 0.4)
        #expect(mbps > 49.0)
        #expect(mbps < 51.0)
    }
}
