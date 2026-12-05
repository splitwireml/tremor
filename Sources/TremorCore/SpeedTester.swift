import Darwin
import Foundation

/// On-demand burst download speed check. Never runs automatically in the background.
public final class SpeedTester: Sendable {
    private static let testURL = URL(string: "https://speed.cloudflare.com/__down?bytes=3000000")!

    public init() {}

    public func runDownloadTest() async throws -> SpeedTestResult {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 12
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil

        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: Self.testURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let startNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let (data, response) = try await session.data(for: request)
        let endNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)

        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw URLError(.badServerResponse)
        }

        let durationSeconds = max(0.01, Double(endNs - startNs) / 1_000_000_000.0)
        let bytes = data.count
        let bits = Double(bytes) * 8.0
        let mbps = (bits / durationSeconds) / 1_000_000.0

        return SpeedTestResult(
            downloadMbps: mbps,
            bytesTransferred: bytes,
            durationSeconds: durationSeconds,
            timestamp: Date()
        )
    }
}
