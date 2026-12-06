import CryptoKit
import Foundation
import Testing
@testable import TremorCore

@Suite("UpdateChecker & AutoUpdate Tests")
struct UpdateCheckerTests {
    @Test("Parses and compares SemVer strings accurately")
    func semVerParsingAndPrecedence() {
        let v010 = SemVer(string: "0.1.0")
        let v020 = SemVer(string: "v0.2.0")
        let v0100 = SemVer(string: "0.10.0")
        let beta = SemVer(string: "1.0.0-beta.1")
        let stable = SemVer(string: "1.0.0")

        #expect(v010 != nil)
        #expect(v020 != nil)
        #expect(v0100 != nil)
        #expect(beta != nil)
        #expect(stable != nil)

        #expect(v020! > v010!)
        #expect(v0100! > v020!)
        #expect(stable! > beta!)
        #expect(SemVer(string: "invalid") == nil)
        #expect(SemVer(string: "1.2") == nil)
        #expect(SemVer(string: "1.0.0-") == nil)
    }

    @Test("Parses valid GitHub release JSON and rejects drafts, prereleases, or untrusted URLs")
    func parsesValidGitHubReleaseAndSkipsDraftsOrUntrustedHosts() {
        let validJSON = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/splitwireml/tremor/releases/tag/v0.2.0",
          "body": "Faster Wi-Fi mapping",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Tremor-0.2.0-macos.zip",
              "browser_download_url": "https://github.com/splitwireml/tremor/releases/download/v0.2.0/Tremor-0.2.0-macos.zip"
            },
            {
              "name": "Tremor-0.2.0-macos.zip.sha256",
              "browser_download_url": "https://objects.githubusercontent.com/github-production-release-asset/123/sha256"
            }
          ]
        }
        """

        let parsed = UpdateVerifier.parseGitHubReleaseJSON(Data(validJSON.utf8))
        #expect(parsed != nil)
        #expect(parsed?.version == SemVer(major: 0, minor: 2, patch: 0))
        #expect(parsed?.zipAssetURL.host == "github.com")
        #expect(parsed?.sha256AssetURL.host == "objects.githubusercontent.com")

        let draftJSON = validJSON.replacingOccurrences(of: "\"draft\": false", with: "\"draft\": true")
        #expect(UpdateVerifier.parseGitHubReleaseJSON(Data(draftJSON.utf8)) == nil)

        let untrustedJSON = validJSON.replacingOccurrences(
            of: "https://github.com/splitwireml/tremor/releases/download/v0.2.0/Tremor-0.2.0-macos.zip",
            with: "https://evil.example.com/Tremor-0.2.0-macos.zip"
        )
        #expect(UpdateVerifier.parseGitHubReleaseJSON(Data(untrustedJSON.utf8)) == nil)
    }

    @Test("Extracts and verifies CryptoKit SHA-256 digests")
    func verifiesCryptoKitSHA256Checksum() {
        let payload = Data("tremor-release-archive".utf8)
        let actualHex = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let shaFileText = "\(actualHex)  Tremor-0.2.0-macos.zip\n"

        let parsedHex = UpdateVerifier.parseSHA256Text(shaFileText)
        #expect(parsedHex == actualHex)
        #expect(UpdateVerifier.verifySHA256(data: payload, expectedHex: parsedHex!))
        #expect(!UpdateVerifier.verifySHA256(data: Data("tampered".utf8), expectedHex: parsedHex!))
        #expect(!UpdateVerifier.verifySHA256(data: payload, expectedHex: "short"))
        #expect(UpdateVerifier.parseSHA256Text("not-a-sha") == nil)
    }

    @Test("Rejects unsafe app paths such as AppTranslocation, DMG Volumes, or non-app executables")
    func rejectsUnsafeSelfReplacePaths() {
        #expect(UpdateVerifier.isSafeBundlePathForSelfReplace(URL(fileURLWithPath: "/Applications/Tremor.app")))
        #expect(UpdateVerifier.isSafeBundlePathForSelfReplace(URL(fileURLWithPath: "/Users/mali/Development/network-tool/dist/Tremor.app")))
        #expect(!UpdateVerifier.isSafeBundlePathForSelfReplace(URL(fileURLWithPath: "/private/var/folders/xx/AppTranslocation/ABC/d/Tremor.app")))
        #expect(!UpdateVerifier.isSafeBundlePathForSelfReplace(URL(fileURLWithPath: "/Volumes/TremorInstaller/Tremor.app")))
        #expect(!UpdateVerifier.isSafeBundlePathForSelfReplace(URL(fileURLWithPath: "/usr/local/bin/Tremor")))
    }

    @Test("Backwards-compatible MonitorSettings decoding defaults autoUpdateEnabled to true")
    func monitorSettingsBackwardsCompatibleDecode() throws {
        let legacyJSON = """
        {
          "targetHost": "8.8.8.8",
          "probeMode": "tcp",
          "intervalSeconds": 2.0,
          "sensitivity": "sensitive",
          "menuBarDisplayMode": "iconAndMs",
          "alertStyle": "both",
          "soundEnabled": false,
          "alertCooldownSeconds": 30.0
        }
        """
        let decoded = try JSONDecoder().decode(MonitorSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.targetHost == "8.8.8.8")
        #expect(decoded.alertStyle == .floatingToast)
        #expect(decoded.autoUpdateEnabled == true)
    }

    @Test("Clears com.apple.quarantine recursively on staged app bundles")
    func clearsQuarantineExtendedAttribute() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("tremor-quarantine-test-\(UUID().uuidString)", isDirectory: true)
        let appDir = tempDir.appendingPathComponent("Tremor.app", isDirectory: true)
        let macOSDir = appDir.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let binURL = macOSDir.appendingPathComponent("Tremor")
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }
        try Data("stub".utf8).write(to: binURL)

        let setXattr = Process()
        setXattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        setXattr.arguments = ["-w", "com.apple.quarantine", "0181;67500000;TremorTests;", appDir.path, binURL.path]
        try setXattr.run()
        setXattr.waitUntilExit()
        #expect(setXattr.terminationStatus == 0)

        #expect(UpdateVerifier.clearQuarantineAttribute(at: appDir))

        let checkXattr = Process()
        checkXattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        checkXattr.arguments = ["-p", "com.apple.quarantine", binURL.path]
        checkXattr.standardOutput = FileHandle.nullDevice
        checkXattr.standardError = FileHandle.nullDevice
        try checkXattr.run()
        checkXattr.waitUntilExit()
        #expect(checkXattr.terminationStatus != 0)
    }
}
