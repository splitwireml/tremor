import Darwin
import Foundation
import Testing
@testable import TremorCore

@Suite("DataUsageTracker Tests")
struct DataUsageTrackerTests {
    @Test("Auto-scales byte formatting across B, KB, MB, GB, and TB")
    func formatsAutoScaledBytes() {
        #expect(DataUsageFormatter.formatBytes(0) == "0 B")
        #expect(DataUsageFormatter.formatBytes(512) == "512 B")
        #expect(DataUsageFormatter.formatBytes(1_500) == "1.5 KB")
        #expect(DataUsageFormatter.formatBytes(248_000) == "248 KB")
        #expect(DataUsageFormatter.formatBytes(14_800_000) == "14.8 MB")
        #expect(DataUsageFormatter.formatBytes(312_000_000) == "312 MB")
        #expect(DataUsageFormatter.formatBytes(1_280_000_000) == "1.28 GB")
        #expect(DataUsageFormatter.formatBytes(14_600_000_000) == "14.6 GB")
        #expect(DataUsageFormatter.formatBytes(1_050_000_000_000) == "1.05 TB")
    }

    @Test("Formats session duration cleanly in MM:SS and H:MM:SS")
    func formatsSessionDuration() {
        #expect(DataUsageFormatter.formatDuration(0) == "00:00")
        #expect(DataUsageFormatter.formatDuration(45) == "00:45")
        #expect(DataUsageFormatter.formatDuration(725) == "12:05")
        #expect(DataUsageFormatter.formatDuration(3_789) == "1:03:09")
    }

    @Test("Tracks session start, accumulation, stop freeze, resume, and reset")
    func sessionStartAccumulateStopResumeReset() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var tracker = DataUsageTracker()

        tracker.start(now: t0, counters: ["en0": InterfaceByteCounters(received: 1_000, sent: 500)])
        tracker.sample(
            now: t0.addingTimeInterval(10),
            counters: ["en0": InterfaceByteCounters(received: 6_000, sent: 1_500)]
        )

        let snap1 = tracker.snapshot(now: t0.addingTimeInterval(10))
        #expect(snap1.isRunning == true)
        #expect(snap1.receivedBytes == 5_000)
        #expect(snap1.sentBytes == 1_000)
        #expect(snap1.totalBytes == 6_000)
        #expect(snap1.elapsedSeconds == 10)

        // Stop freezes time and counts final delta up to stop moment
        tracker.stop(
            now: t0.addingTimeInterval(15),
            counters: ["en0": InterfaceByteCounters(received: 8_000, sent: 2_000)]
        )

        // Traffic while stopped must be ignored
        tracker.sample(
            now: t0.addingTimeInterval(25),
            counters: ["en0": InterfaceByteCounters(received: 50_000, sent: 20_000)]
        )
        let snapStopped = tracker.snapshot(now: t0.addingTimeInterval(30))
        #expect(snapStopped.isRunning == false)
        #expect(snapStopped.receivedBytes == 7_000)
        #expect(snapStopped.sentBytes == 1_500)
        #expect(snapStopped.elapsedSeconds == 15)

        // Resuming picks up fresh baseline without counting paused traffic
        tracker.start(
            now: t0.addingTimeInterval(30),
            counters: ["en0": InterfaceByteCounters(received: 50_000, sent: 20_000)]
        )
        tracker.sample(
            now: t0.addingTimeInterval(35),
            counters: ["en0": InterfaceByteCounters(received: 53_000, sent: 20_500)]
        )

        let snapResumed = tracker.snapshot(now: t0.addingTimeInterval(35))
        #expect(snapResumed.isRunning == true)
        #expect(snapResumed.receivedBytes == 10_000)
        #expect(snapResumed.sentBytes == 2_000)
        #expect(snapResumed.elapsedSeconds == 20)

        // Reset zeroes usage and restarts clock cleanly when running
        tracker.reset(
            now: t0.addingTimeInterval(40),
            counters: ["en0": InterfaceByteCounters(received: 60_000, sent: 25_000)]
        )
        let snapReset = tracker.snapshot(now: t0.addingTimeInterval(40))
        #expect(snapReset.isRunning == true)
        #expect(snapReset.totalBytes == 0)
        #expect(snapReset.elapsedSeconds == 0)
    }

    @Test("Handles 32-bit wraparound and ignores mid-range interface counter resets")
    func handlesWraparoundAndInterfaceResetsSafely() {
        let wrapDelta = DataUsageTracker.counterDelta(current: 150, previous: UInt32.max - 99)
        #expect(wrapDelta == 250)

        let resetDelta = DataUsageTracker.counterDelta(current: 1_000, previous: 5_000_000)
        #expect(resetDelta == 0)
    }

    @Test("Filters physical network interfaces and ignores virtual or loopback interfaces")
    func filtersPhysicalInterfacesOnly() {
        let upRunning = UInt32(IFF_UP | IFF_RUNNING)
        #expect(InterfaceByteReader.shouldTrackInterface(name: "en0", flags: upRunning))
        #expect(InterfaceByteReader.shouldTrackInterface(name: "pdp_ip0", flags: upRunning))
        #expect(!InterfaceByteReader.shouldTrackInterface(name: "lo0", flags: upRunning | UInt32(IFF_LOOPBACK)))
        #expect(!InterfaceByteReader.shouldTrackInterface(name: "utun3", flags: upRunning))
        #expect(!InterfaceByteReader.shouldTrackInterface(name: "awdl0", flags: upRunning))
        #expect(!InterfaceByteReader.shouldTrackInterface(name: "llw0", flags: upRunning))
        #expect(!InterfaceByteReader.shouldTrackInterface(name: "bridge0", flags: upRunning))
        #expect(!InterfaceByteReader.shouldTrackInterface(name: "en0", flags: UInt32(IFF_UP))) // Not running
    }

    @Test("Tracks Tremor self-consumption separately for probes and speed tests")
    func tracksAppSelfConsumptionSeparately() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var tracker = DataUsageTracker()

        // While stopped, app-only probes and tests are ignored
        tracker.recordAppProbe(bytesSent: 40, bytesReceived: 40)
        tracker.recordAppSpeedTest(downloadBytes: 1_000_000, uploadBytes: 500_000)
        #expect(tracker.snapshot(now: t0).appTotalBytes == 0)

        tracker.start(now: t0, counters: [:])
        tracker.recordAppProbe(bytesSent: 40, bytesReceived: 40)
        tracker.recordAppProbe(bytesSent: 40, bytesReceived: 40)
        tracker.recordAppSpeedTest(downloadBytes: 5_000_000, uploadBytes: 2_000_000)

        let snap = tracker.snapshot(now: t0.addingTimeInterval(5))
        #expect(snap.appProbeBytes == 160)
        #expect(snap.appSpeedTestBytes == 7_000_000)
        #expect(snap.appTotalBytes == 7_000_160)

        tracker.reset(now: t0.addingTimeInterval(6), counters: [:])
        let afterReset = tracker.snapshot(now: t0.addingTimeInterval(6))
        #expect(afterReset.appProbeBytes == 0)
        #expect(afterReset.appSpeedTestBytes == 0)
        #expect(afterReset.appTotalBytes == 0)
    }

    @Test("NetworkProber consumes zero bytes when network path is unsatisfied")
    func proberConsumesZeroBytesOffline() async {
        let prober = NetworkProber()
        let sample = await prober.probe(
            host: "1.1.1.1",
            mode: .auto,
            timeoutMs: 300,
            sequence: 1,
            pathSatisfied: false
        )
        #expect(sample.rttMs == nil)
        #expect(sample.bytesSent == 0)
        #expect(sample.bytesReceived == 0)
    }
}
