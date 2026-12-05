import Darwin
import Foundation

public struct InterfaceByteCounters: Sendable, Equatable {
    public let received: UInt32
    public let sent: UInt32

    public init(received: UInt32, sent: UInt32) {
        self.received = received
        self.sent = sent
    }
}

public struct DataUsageSnapshot: Sendable, Equatable {
    public let receivedBytes: UInt64
    public let sentBytes: UInt64
    public let appProbeBytes: UInt64
    public let appSpeedTestBytes: UInt64
    public let elapsedSeconds: TimeInterval
    public let isRunning: Bool

    public var totalBytes: UInt64 {
        receivedBytes &+ sentBytes
    }

    public var appTotalBytes: UInt64 {
        appProbeBytes &+ appSpeedTestBytes
    }

    public init(
        receivedBytes: UInt64 = 0,
        sentBytes: UInt64 = 0,
        appProbeBytes: UInt64 = 0,
        appSpeedTestBytes: UInt64 = 0,
        elapsedSeconds: TimeInterval = 0,
        isRunning: Bool = false
    ) {
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
        self.appProbeBytes = appProbeBytes
        self.appSpeedTestBytes = appSpeedTestBytes
        self.elapsedSeconds = elapsedSeconds
        self.isRunning = isRunning
    }
}

public enum DataUsageFormatter {
    /// Auto-scales byte counts cleanly across B, KB, MB, GB, and TB (decimal SI units).
    public static func formatBytes(_ bytes: UInt64) -> String {
        if bytes < 1_000 {
            return "\(bytes) B"
        } else if bytes < 1_000_000 {
            let kb = Double(bytes) / 1_000.0
            return kb < 100.0 ? String(format: "%.1f KB", kb) : String(format: "%.0f KB", kb)
        } else if bytes < 1_000_000_000 {
            let mb = Double(bytes) / 1_000_000.0
            return mb < 100.0 ? String(format: "%.1f MB", mb) : String(format: "%.0f MB", mb)
        } else if bytes < 1_000_000_000_000 {
            let gb = Double(bytes) / 1_000_000_000.0
            if gb < 10.0 {
                return String(format: "%.2f GB", gb)
            } else if gb < 100.0 {
                return String(format: "%.1f GB", gb)
            } else {
                return String(format: "%.0f GB", gb)
            }
        } else {
            let tb = Double(bytes) / 1_000_000_000_000.0
            return String(format: "%.2f TB", tb)
        }
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

public enum InterfaceByteReader {
    public static func shouldTrackInterface(name: String, flags: UInt32) -> Bool {
        let required = UInt32(IFF_UP | IFF_RUNNING)
        guard (flags & required) == required else { return false }
        guard (flags & UInt32(IFF_LOOPBACK)) == 0 else { return false }
        return name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    /// Reads 32-bit link-layer interface byte counters directly via `getifaddrs` with zero subprocess overhead.
    public static func readCounters() -> [String: InterfaceByteCounters] {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return [:]
        }
        defer { freeifaddrs(first) }

        var counters: [String: InterfaceByteCounters] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let ptr = cursor {
            let ifa = ptr.pointee
            defer { cursor = ifa.ifa_next }

            guard let addr = ifa.ifa_addr,
                  addr.pointee.sa_family == sa_family_t(AF_LINK),
                  let dataPtr = ifa.ifa_data else {
                continue
            }

            let name = String(cString: ifa.ifa_name)
            guard shouldTrackInterface(name: name, flags: ifa.ifa_flags) else {
                continue
            }

            let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            counters[name] = InterfaceByteCounters(
                received: ifData.ifi_ibytes,
                sent: ifData.ifi_obytes
            )
        }

        return counters
    }
}

/// Tracks cumulative session data usage and elapsed session duration with start/stop/reset semantics.
public struct DataUsageTracker: Sendable {
    public private(set) var receivedBytes: UInt64 = 0
    public private(set) var sentBytes: UInt64 = 0
    public private(set) var appProbeBytes: UInt64 = 0
    public private(set) var appSpeedTestBytes: UInt64 = 0
    public private(set) var accumulatedSeconds: TimeInterval = 0
    public private(set) var sessionStartedAt: Date?
    public private(set) var isRunning: Bool = false

    private var lastCounters: [String: InterfaceByteCounters]?

    public init() {}

    /// Computes positive byte delta across 32-bit counter wraparounds while guarding against interface resets.
    public static func counterDelta(current: UInt32, previous: UInt32) -> UInt64 {
        if current >= previous {
            return UInt64(current - previous)
        }
        // Genuine 32-bit wraparound near UInt32.max -> 0
        if previous >= 0xC000_0000 && current < 0x4000_0000 {
            return UInt64(current &- previous)
        }
        // Interface counter reset or link re-init: avoid bogus multi-GB spike
        return 0
    }

    public mutating func start(now: Date = Date(), counters: [String: InterfaceByteCounters]) {
        guard !isRunning else { return }
        lastCounters = counters
        sessionStartedAt = now
        isRunning = true
    }

    public mutating func stop(now: Date = Date(), counters: [String: InterfaceByteCounters]) {
        guard isRunning else { return }
        sample(now: now, counters: counters)
        if let started = sessionStartedAt {
            accumulatedSeconds += max(0, now.timeIntervalSince(started))
        }
        sessionStartedAt = nil
        lastCounters = nil
        isRunning = false
    }

    public mutating func reset(now: Date = Date(), counters: [String: InterfaceByteCounters]) {
        receivedBytes = 0
        sentBytes = 0
        appProbeBytes = 0
        appSpeedTestBytes = 0
        accumulatedSeconds = 0
        if isRunning {
            sessionStartedAt = now
            lastCounters = counters
        } else {
            sessionStartedAt = nil
            lastCounters = nil
        }
    }

    public mutating func recordAppProbe(bytesSent: UInt64, bytesReceived: UInt64) {
        guard isRunning else { return }
        appProbeBytes &+= (bytesSent &+ bytesReceived)
    }

    public mutating func recordAppSpeedTest(downloadBytes: UInt64, uploadBytes: UInt64) {
        guard isRunning else { return }
        appSpeedTestBytes &+= (downloadBytes &+ uploadBytes)
    }

    public mutating func sample(now: Date = Date(), counters: [String: InterfaceByteCounters]) {
        guard isRunning else { return }

        if let previousMap = lastCounters {
            for (iface, current) in counters {
                if let previous = previousMap[iface] {
                    receivedBytes &+= Self.counterDelta(current: current.received, previous: previous.received)
                    sentBytes &+= Self.counterDelta(current: current.sent, previous: previous.sent)
                }
                // Newly active interface takes baseline on first observation without adding boot history.
            }
        }
        lastCounters = counters
    }

    public func snapshot(now: Date = Date()) -> DataUsageSnapshot {
        let liveElapsed: TimeInterval
        if isRunning, let started = sessionStartedAt {
            liveElapsed = accumulatedSeconds + max(0, now.timeIntervalSince(started))
        } else {
            liveElapsed = accumulatedSeconds
        }

        return DataUsageSnapshot(
            receivedBytes: receivedBytes,
            sentBytes: sentBytes,
            appProbeBytes: appProbeBytes,
            appSpeedTestBytes: appSpeedTestBytes,
            elapsedSeconds: liveElapsed,
            isRunning: isRunning
        )
    }
}
