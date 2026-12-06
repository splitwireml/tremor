import CryptoKit
import Foundation

public struct SemVer: Comparable, Sendable, Equatable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public var description: String {
        if let prerelease, !prerelease.isEmpty {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(string: String) {
        var trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        if let plusIdx = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIdx])
        }
        guard !trimmed.isEmpty else { return nil }

        let corePart: String
        let prePart: String?
        if let dashIdx = trimmed.firstIndex(of: "-") {
            corePart = String(trimmed[..<dashIdx])
            let rawPre = String(trimmed[trimmed.index(after: dashIdx)...])
            guard !rawPre.isEmpty else { return nil }
            prePart = rawPre
        } else {
            corePart = trimmed
            prePart = nil
        }

        let parts = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let maj = Int(parts[0]), maj >= 0,
              let min = Int(parts[1]), min >= 0,
              let pat = Int(parts[2]), pat >= 0 else {
            return nil
        }

        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = prePart
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, .some):
            return false // Stable release > prerelease
        case (.some, nil):
            return true
        case (.some(let lPre), .some(let rPre)):
            let lParts = lPre.split(separator: ".")
            let rParts = rPre.split(separator: ".")
            for i in 0..<min(lParts.count, rParts.count) {
                let lTok = lParts[i]
                let rTok = rParts[i]
                if lTok == rTok { continue }
                if let lNum = Int(lTok), let rNum = Int(rTok) {
                    return lNum < rNum
                }
                if Int(lTok) != nil { return true }
                if Int(rTok) != nil { return false }
                return lTok < rTok
            }
            return lParts.count < rParts.count
        }
    }
}

public struct ReleaseUpdate: Sendable, Equatable {
    public let version: SemVer
    public let tagName: String
    public let zipAssetURL: URL
    public let sha256AssetURL: URL
    public let htmlURL: URL
    public let releaseNotes: String?

    public init(
        version: SemVer,
        tagName: String,
        zipAssetURL: URL,
        sha256AssetURL: URL,
        htmlURL: URL,
        releaseNotes: String? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.zipAssetURL = zipAssetURL
        self.sha256AssetURL = sha256AssetURL
        self.htmlURL = htmlURL
        self.releaseNotes = releaseNotes
    }
}

public enum UpdateCheckOutcome: Sendable, Equatable {
    case upToDate(current: SemVer)
    case updateAvailable(ReleaseUpdate)
    case noPublishedRelease
}

public enum UpdateError: Error, Sendable, Equatable {
    case badServerResponse
    case untrustedDownloadURL
    case checksumMissingOrMismatch
    case extractionFailed
    case invalidBundleSignatureOrIdentifier
}

public enum UpdateVerifier {
    private static let trustedHosts: Set<String> = [
        "github.com",
        "api.github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    ]

    public static func isTrustedReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return trustedHosts.contains(host)
    }

    public static func parseGitHubReleaseJSON(_ data: Data) -> ReleaseUpdate? {
        guard let dto = try? JSONDecoder().decode(GitHubReleaseDTO.self, from: data) else {
            return nil
        }
        guard !dto.draft, !dto.prerelease else {
            return nil
        }
        guard let version = SemVer(string: dto.tagName),
              let htmlURL = URL(string: dto.htmlURL),
              isTrustedReleaseURL(htmlURL) else {
            return nil
        }

        let zipAsset = dto.assets.first { asset in
            asset.name.hasSuffix("-macos.zip") && !asset.name.hasSuffix(".sha256")
        }
        guard let zipAsset,
              let zipURL = URL(string: zipAsset.browserDownloadURL),
              isTrustedReleaseURL(zipURL) else {
            return nil
        }

        let expectedShaName = zipAsset.name + ".sha256"
        let shaAsset = dto.assets.first(where: { $0.name == expectedShaName })
            ?? dto.assets.first(where: { $0.name.hasSuffix(".sha256") })
        guard let shaAsset,
              let shaURL = URL(string: shaAsset.browserDownloadURL),
              isTrustedReleaseURL(shaURL) else {
            return nil
        }

        return ReleaseUpdate(
            version: version,
            tagName: dto.tagName,
            zipAssetURL: zipURL,
            sha256AssetURL: shaURL,
            htmlURL: htmlURL,
            releaseNotes: dto.body
        )
    }

    public static func parseSHA256Text(_ text: String) -> String? {
        let tokens = text.components(separatedBy: .whitespacesAndNewlines)
        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count == 64,
                  trimmed.allSatisfy({ $0.isHexDigit }) else {
                continue
            }
            return trimmed.lowercased()
        }
        return nil
    }

    public static func verifySHA256(data: Data, expectedHex: String) -> Bool {
        guard expectedHex.count == 64, expectedHex.allSatisfy({ $0.isHexDigit }) else {
            return false
        }
        let digest = SHA256.hash(data: data)
        let actualHex = digest.map { String(format: "%02x", $0) }.joined()
        return actualHex == expectedHex.lowercased()
    }

    public static func isSafeBundlePathForSelfReplace(_ bundleURL: URL) -> Bool {
        guard bundleURL.pathExtension == "app" else { return false }
        let path = bundleURL.standardizedFileURL.path
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") {
            return false
        }
        return true
    }

    /// Removes `com.apple.quarantine` recursively so verified self-updates do not trigger Gatekeeper blocks on relaunch.
    @discardableResult
    public static func clearQuarantineAttribute(at bundleURL: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", bundleURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private struct GitHubReleaseDTO: Decodable {
        let tagName: String
        let htmlURL: String
        let body: String?
        let draft: Bool
        let prerelease: Bool
        let assets: [AssetDTO]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
            case draft
            case prerelease
            case assets
        }
    }

    private struct AssetDTO: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }
}

/// Lightweight GitHub Releases updater with ETag/304 caching and strict SHA-256 + codesign validation.
public actor UpdateChecker {
    public static let defaultFeedURL = URL(string: "https://api.github.com/repos/splitwireml/tremor/releases/latest")!
    public static let expectedBundleIdentifier = "com.tremor.network-seismograph"

    private let feedURL: URL
    private var lastETag: String?
    private var lastRelease: ReleaseUpdate?

    public init(feedURL: URL = UpdateChecker.defaultFeedURL) {
        self.feedURL = feedURL
    }

    public func checkLatest(currentVersion: SemVer) async throws -> UpdateCheckOutcome {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil

        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: feedURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Tremor/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let etag = lastETag
        let cached = lastRelease

        if let etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.badServerResponse
        }

        if http.statusCode == 304 {
            if let cached, cached.version > currentVersion {
                return .updateAvailable(cached)
            }
            return .upToDate(current: currentVersion)
        }

        if http.statusCode == 404 {
            return .noPublishedRelease
        }

        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.badServerResponse
        }

        guard let parsed = UpdateVerifier.parseGitHubReleaseJSON(data) else {
            return .noPublishedRelease
        }

        if let responseETag = http.value(forHTTPHeaderField: "ETag") {
            lastETag = responseETag
        }
        lastRelease = parsed

        if parsed.version > currentVersion {
            return .updateAvailable(parsed)
        }
        return .upToDate(current: currentVersion)
    }

    /// Downloads zip & sha256 from GitHub, verifies SHA-256, unpacks, and verifies bundle ID + codesign.
    public func downloadAndVerify(_ update: ReleaseUpdate) async throws -> URL {
        guard UpdateVerifier.isTrustedReleaseURL(update.zipAssetURL),
              UpdateVerifier.isTrustedReleaseURL(update.sha256AssetURL) else {
            throw UpdateError.untrustedDownloadURL
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 120
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil

        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var shaReq = URLRequest(url: update.sha256AssetURL)
        shaReq.setValue("Tremor-Updater", forHTTPHeaderField: "User-Agent")
        let (shaData, shaResp) = try await session.data(for: shaReq)
        guard let shaHttp = shaResp as? HTTPURLResponse, (200...299).contains(shaHttp.statusCode),
              let shaString = String(data: shaData, encoding: .utf8),
              let expectedHex = UpdateVerifier.parseSHA256Text(shaString) else {
            throw UpdateError.checksumMissingOrMismatch
        }

        var zipReq = URLRequest(url: update.zipAssetURL)
        zipReq.setValue("Tremor-Updater", forHTTPHeaderField: "User-Agent")
        let (zipData, zipResp) = try await session.data(for: zipReq)
        guard let zipHttp = zipResp as? HTTPURLResponse, (200...299).contains(zipHttp.statusCode) else {
            throw UpdateError.badServerResponse
        }

        guard UpdateVerifier.verifySHA256(data: zipData, expectedHex: expectedHex) else {
            throw UpdateError.checksumMissingOrMismatch
        }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("tremor-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        do {
            let zipPath = stagingDir.appendingPathComponent("update.zip")
            try zipData.write(to: zipPath, options: .atomic)

            let extractDir = stagingDir.appendingPathComponent("unpacked", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let dittoRc = try await runTool("/usr/bin/ditto", arguments: ["-x", "-k", zipPath.path, extractDir.path])
            guard dittoRc == 0 else {
                throw UpdateError.extractionFailed
            }
            try? fm.removeItem(at: zipPath)

            let stagedApp = extractDir.appendingPathComponent("Tremor.app", isDirectory: true)
            let plistURL = stagedApp.appendingPathComponent("Contents/Info.plist")
            guard fm.fileExists(atPath: stagedApp.path),
                  let plistData = try? Data(contentsOf: plistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                  let bundleID = plist["CFBundleIdentifier"] as? String,
                  bundleID == Self.expectedBundleIdentifier else {
                throw UpdateError.invalidBundleSignatureOrIdentifier
            }

            _ = UpdateVerifier.clearQuarantineAttribute(at: stagedApp)

            let signRc = try await runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", stagedApp.path])
            guard signRc == 0 else {
                throw UpdateError.invalidBundleSignatureOrIdentifier
            }

            return stagedApp
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    private func runTool(_ executablePath: String, arguments: [String]) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
