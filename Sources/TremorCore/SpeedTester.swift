import Darwin
import Foundation

/// Tracks cumulative transferred bytes over elapsed time and removes initial slow-start warmup
/// so reported throughput reflects true steady-state bandwidth.
public struct ThroughputWindow: Sendable {
    public let warmupSeconds: Double
    public private(set) var totalBytes: Int = 0
    private var samples: [(elapsed: Double, cumulativeBytes: Int)] = []

    public init(warmupSeconds: Double = 0.6) {
        self.warmupSeconds = max(0.0, warmupSeconds)
    }

    public mutating func record(elapsedSeconds: Double, bytesDelta: Int) {
        guard bytesDelta > 0 else { return }
        let t = max(0.0, elapsedSeconds)
        totalBytes += bytesDelta
        if let last = samples.last, abs(t - last.elapsed) < 0.001 {
            samples[samples.count - 1] = (t, totalBytes)
        } else {
            samples.append((t, totalBytes))
        }
    }

    public func steadyStateMbps(at elapsedSeconds: Double) -> Double {
        guard totalBytes > 0, elapsedSeconds > 0.01 else { return 0.0 }

        // If the transfer ended before or barely past warmup, fall back to full average.
        guard elapsedSeconds > warmupSeconds + 0.25,
              let lastSample = samples.last,
              lastSample.elapsed > warmupSeconds else {
            let activeTime = max(0.05, min(elapsedSeconds, samples.last?.elapsed ?? elapsedSeconds))
            return Self.mbps(bytes: Double(totalBytes), seconds: activeTime)
        }

        let baselineAtWarmup = interpolatedBytes(at: warmupSeconds)
        let steadyBytes = max(0.0, Double(totalBytes) - baselineAtWarmup)
        let steadyDuration = max(0.05, elapsedSeconds - warmupSeconds)
        return Self.mbps(bytes: steadyBytes, seconds: steadyDuration)
    }

    public func recentMbps(at elapsedSeconds: Double, windowSeconds: Double = 0.8) -> Double {
        guard totalBytes > 0, elapsedSeconds > 0.02 else { return 0.0 }
        let windowStart = max(0.0, elapsedSeconds - windowSeconds)
        let startBytes = interpolatedBytes(at: windowStart)
        let deltaBytes = max(0.0, Double(totalBytes) - startBytes)
        let deltaTime = max(0.05, elapsedSeconds - windowStart)
        return Self.mbps(bytes: deltaBytes, seconds: deltaTime)
    }

    private func interpolatedBytes(at targetTime: Double) -> Double {
        guard targetTime > 0, !samples.isEmpty else { return 0.0 }
        if targetTime >= samples[samples.count - 1].elapsed {
            return Double(totalBytes)
        }

        var prevTime = 0.0
        var prevBytes = 0.0
        for sample in samples {
            if sample.elapsed >= targetTime {
                let span = sample.elapsed - prevTime
                guard span > 1e-6 else { return Double(sample.cumulativeBytes) }
                let fraction = (targetTime - prevTime) / span
                return prevBytes + (Double(sample.cumulativeBytes) - prevBytes) * fraction
            }
            prevTime = sample.elapsed
            prevBytes = Double(sample.cumulativeBytes)
        }
        return Double(totalBytes)
    }

    private static func mbps(bytes: Double, seconds: Double) -> Double {
        guard bytes > 0, seconds > 0 else { return 0.0 }
        return (bytes * 8.0 / seconds) / 1_000_000.0
    }
}

/// On-demand sustained download + upload speed benchmark. Never runs automatically in the background.
public final class SpeedTester: Sendable {
    private static let downloadURL = URL(string: "https://speed.cloudflare.com/__down?bytes=50000000")!
    private static let uploadURL = URL(string: "https://speed.cloudflare.com/__up")!
    private static let phaseDurationSeconds: Double = 4.0
    private static let warmupSeconds: Double = 0.6
    private static let downloadConcurrency = 3
    private static let uploadConcurrency = 2
    private static let uploadChunkBytes = 4 * 1024 * 1024

    public init() {}

    public func runFullTest(
        onProgress: @escaping @Sendable (SpeedTestProgress) -> Void = { _ in },
        onStageBytes: @escaping @Sendable (_ received: UInt64, _ sent: UInt64) -> Void = { _, _ in }
    ) async throws -> SpeedTestResult {
        let totalStartNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)

        let downloadStats = try await runStage(
            isDownload: true,
            durationSeconds: Self.phaseDurationSeconds,
            concurrency: Self.downloadConcurrency,
            onProgress: { liveMbps, fraction in
                onProgress(SpeedTestProgress(
                    phase: .downloading,
                    liveMbps: liveMbps,
                    progress: fraction * 0.5,
                    downloadMbpsSoFar: nil
                ))
            },
            onCompletedBytes: { bytes in
                onStageBytes(bytes, 0)
            }
        )

        try Task.checkCancellation()

        let uploadStats = try await runStage(
            isDownload: false,
            durationSeconds: Self.phaseDurationSeconds,
            concurrency: Self.uploadConcurrency,
            onProgress: { liveMbps, fraction in
                onProgress(SpeedTestProgress(
                    phase: .uploading,
                    liveMbps: liveMbps,
                    progress: 0.5 + fraction * 0.5,
                    downloadMbpsSoFar: downloadStats.mbps
                ))
            },
            onCompletedBytes: { bytes in
                onStageBytes(0, bytes)
            }
        )

        let totalEndNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let totalDuration = max(0.1, Double(totalEndNs - totalStartNs) / 1_000_000_000.0)

        return SpeedTestResult(
            downloadMbps: downloadStats.mbps,
            uploadMbps: uploadStats.mbps,
            downloadBytes: downloadStats.bytes,
            uploadBytes: uploadStats.bytes,
            durationSeconds: totalDuration,
            timestamp: Date()
        )
    }

    private func runStage(
        isDownload: Bool,
        durationSeconds: Double,
        concurrency: Int,
        onProgress: @escaping @Sendable (Double, Double) -> Void,
        onCompletedBytes: @escaping @Sendable (UInt64) -> Void
    ) async throws -> (mbps: Double, bytes: Int) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = max(4, concurrency + 1)

        let startNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let uploadPayload: Data? = isDownload ? nil : Data(repeating: 0x5A, count: Self.uploadChunkBytes)

        let delegate = StageSessionDelegate(
            startNs: startNs,
            warmupSeconds: Self.warmupSeconds,
            isDownload: isDownload,
            targetURL: isDownload ? Self.downloadURL : Self.uploadURL,
            uploadPayload: uploadPayload
        )
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        delegate.attach(session: session, concurrency: concurrency)

        return try await withTaskCancellationHandler {
            defer {
                delegate.stop()
                onCompletedBytes(UInt64(max(0, delegate.currentTotalBytes())))
                session.invalidateAndCancel()
            }

            delegate.startInitialTasks()

            while true {
                try Task.checkCancellation()

                let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                let elapsed = Double(nowNs - startNs) / 1_000_000_000.0
                let snapshot = delegate.snapshot(at: elapsed)

                if let fatalError = snapshot.fatalError, snapshot.totalBytes == 0 {
                    throw fatalError
                }

                let fraction = min(1.0, max(0.0, elapsed / durationSeconds))
                onProgress(snapshot.liveMbps, fraction)

                if elapsed >= durationSeconds {
                    let finalMbps = snapshot.steadyMbps
                    return (finalMbps, snapshot.totalBytes)
                }

                try await Task.sleep(nanoseconds: 150_000_000)
            }
        } onCancel: {
            delegate.stop()
            session.invalidateAndCancel()
        }
    }
}

private final class StageSessionDelegate: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let startNs: UInt64
    private let isDownload: Bool
    private let targetURL: URL
    private let uploadPayload: Data?

    private var window: ThroughputWindow
    private var session: URLSession?
    private var targetConcurrency: Int = 1
    private var activeTaskCount: Int = 0
    private var isStopped: Bool = false
    private var firstFailure: Error?
    private var failureCount: Int = 0

    init(startNs: UInt64, warmupSeconds: Double, isDownload: Bool, targetURL: URL, uploadPayload: Data?) {
        self.startNs = startNs
        self.window = ThroughputWindow(warmupSeconds: warmupSeconds)
        self.isDownload = isDownload
        self.targetURL = targetURL
        self.uploadPayload = uploadPayload
    }

    func attach(session: URLSession, concurrency: Int) {
        lock.lock()
        self.session = session
        self.targetConcurrency = concurrency
        lock.unlock()
    }

    func startInitialTasks() {
        lock.lock()
        let count = targetConcurrency
        lock.unlock()
        for _ in 0..<count {
            spawnTask()
        }
    }

    func stop() {
        lock.lock()
        isStopped = true
        session = nil
        lock.unlock()
    }

    func currentTotalBytes() -> Int {
        lock.lock()
        let bytes = window.totalBytes
        lock.unlock()
        return bytes
    }

    func snapshot(at elapsed: Double) -> (liveMbps: Double, steadyMbps: Double, totalBytes: Int, fatalError: Error?) {
        lock.lock()
        let live = window.recentMbps(at: elapsed)
        let steady = window.steadyStateMbps(at: elapsed)
        let bytes = window.totalBytes
        let err = (failureCount >= targetConcurrency && bytes == 0) ? firstFailure : nil
        lock.unlock()
        return (live, steady, bytes, err)
    }

    private func spawnTask() {
        lock.lock()
        guard !isStopped, let session else {
            lock.unlock()
            return
        }
        activeTaskCount += 1
        lock.unlock()

        var request = URLRequest(url: targetURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData

        if isDownload {
            let task = session.dataTask(with: request)
            task.resume()
        } else {
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let task = session.uploadTask(with: request, from: uploadPayload ?? Data())
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard isDownload else { return }
        let elapsed = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - startNs) / 1_000_000_000.0
        lock.lock()
        if !isStopped {
            window.record(elapsedSeconds: elapsed, bytesDelta: data.count)
        }
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard !isDownload else { return }
        let elapsed = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - startNs) / 1_000_000_000.0
        lock.lock()
        if !isStopped {
            window.record(elapsedSeconds: elapsed, bytesDelta: Int(bytesSent))
        }
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        var shouldRespawn = false

        lock.lock()
        activeTaskCount = max(0, activeTaskCount - 1)
        let stopped = isStopped
        if !stopped {
            if let error {
                let nsErr = error as NSError
                if !(nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled) {
                    failureCount += 1
                    if firstFailure == nil {
                        firstFailure = error
                    }
                }
            } else {
                // Task completed its full chunk cleanly before the 4s window elapsed — keep pipe saturated.
                shouldRespawn = true
            }
        }
        lock.unlock()

        if shouldRespawn {
            spawnTask()
        }
    }
}
