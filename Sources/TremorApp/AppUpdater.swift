import AppKit
import Foundation
import TremorCore

enum AppUpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case noReleaseYet
    case downloading(version: String)
    case readyToRestart(version: String, stagedAppURL: URL)
    case manualUpdateAvailable(version: String, releaseURL: URL)
    case failed(String)
}

@MainActor
final class AppUpdater {
    private static let justUpdatedKey = "com.tremor.network-seismograph.justUpdatedVersion"

    private let checker = UpdateChecker()
    private(set) var status: AppUpdateStatus = .idle

    var onStatusChange: (() -> Void)?
    var onAlert: ((AlertEvent) -> Void)?

    static var currentVersion: SemVer {
        if let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           let parsed = SemVer(string: raw) {
            return parsed
        }
        return SemVer(major: 0, minor: 1, patch: 0)
    }

    static var currentBundleURL: URL {
        Bundle.main.bundleURL
    }

    static var canAutoInstallInPlace: Bool {
        guard NotificationManager.isAppBundle,
              UpdateVerifier.isSafeBundlePathForSelfReplace(currentBundleURL) else {
            return false
        }
        let parentDir = currentBundleURL.deletingLastPathComponent().path
        return FileManager.default.isWritableFile(atPath: parentDir)
    }

    func consumeJustUpdatedVersion() -> String? {
        guard let version = UserDefaults.standard.string(forKey: Self.justUpdatedKey),
              !version.isEmpty else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: Self.justUpdatedKey)
        return version
    }

    func checkForUpdates(
        manual: Bool,
        autoInstall: Bool,
        isSafeToRestartNow: @escaping @MainActor () -> Bool
    ) async {
        switch status {
        case .checking, .downloading:
            return
        case .readyToRestart:
            if manual {
                installStagedUpdateAndRestartNow()
            } else {
                attemptDeferredRestartIfReady(isSafeToRestartNow: isSafeToRestartNow())
            }
            return
        default:
            break
        }

        status = .checking
        onStatusChange?()

        do {
            let outcome = try await checker.checkLatest(currentVersion: Self.currentVersion)
            switch outcome {
            case .upToDate:
                status = .upToDate(checkedAt: Date())
                onStatusChange?()

            case .noPublishedRelease:
                status = .noReleaseYet
                onStatusChange?()

            case .updateAvailable(let release):
                if !autoInstall || !Self.canAutoInstallInPlace {
                    status = .manualUpdateAvailable(version: release.version.description, releaseURL: release.htmlURL)
                    onStatusChange?()
                    if !manual {
                        onAlert?(.updateAvailable(version: release.version.description))
                    }
                    return
                }

                status = .downloading(version: release.version.description)
                onStatusChange?()

                let stagedAppURL = try await checker.downloadAndVerify(release)
                status = .readyToRestart(version: release.version.description, stagedAppURL: stagedAppURL)
                onStatusChange?()

                if isSafeToRestartNow() {
                    installStagedUpdateAndRestartNow()
                } else {
                    onAlert?(.updateAvailable(version: release.version.description))
                }
            }
        } catch {
            status = .failed(manual ? "Update check failed" : "Auto-check failed")
            onStatusChange?()
        }
    }

    func attemptDeferredRestartIfReady(isSafeToRestartNow: Bool) {
        guard isSafeToRestartNow,
              case .readyToRestart = status else {
            return
        }
        installStagedUpdateAndRestartNow()
    }

    func performPrimaryUpdateAction(autoInstall: Bool, isSafeToRestartNow: @escaping @MainActor () -> Bool) async {
        switch status {
        case .readyToRestart:
            installStagedUpdateAndRestartNow()
        case .manualUpdateAvailable(_, let releaseURL):
            NSWorkspace.shared.open(releaseURL)
        default:
            await checkForUpdates(manual: true, autoInstall: autoInstall, isSafeToRestartNow: isSafeToRestartNow)
        }
    }

    private func installStagedUpdateAndRestartNow() {
        guard case .readyToRestart(let newVersion, let stagedAppURL) = status else {
            return
        }

        let targetAppURL = Self.currentBundleURL
        let stagingDirURL = stagedAppURL.deletingLastPathComponent().deletingLastPathComponent()
        let pidString = String(ProcessInfo.processInfo.processIdentifier)
        let backupURL = targetAppURL.deletingLastPathComponent()
            .appendingPathComponent(".Tremor-backup-\(pidString).app", isDirectory: true)

        // Detach a minimal POSIX shell helper that waits for current PID exit, swaps bundles atomically with rollback, and relaunches.
        let script = """
        pid="$1"
        target="$2"
        staged="$3"
        backup="$4"
        stage_dir="$5"
        i=0
        while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 80 ]; do
          sleep 0.1
          i=$((i + 1))
        done
        rm -rf "$backup"
        if mv "$target" "$backup" && mv "$staged" "$target"; then
          rm -rf "$backup" "$stage_dir"
          /usr/bin/open "$target"
          exit 0
        else
          if [ ! -e "$target" ] && [ -e "$backup" ]; then
            mv "$backup" "$target" || true
          fi
          rm -rf "$stage_dir"
          /usr/bin/open "$target" || true
          exit 1
        fi
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "tremor-updater", pidString, targetAppURL.path, stagedAppURL.path, backupURL.path, stagingDirURL.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            UserDefaults.standard.set(newVersion, forKey: Self.justUpdatedKey)
            try process.run()
            NSApp.terminate(nil)
        } catch {
            UserDefaults.standard.removeObject(forKey: Self.justUpdatedKey)
            status = .failed("Failed launching updater")
            onStatusChange?()
        }
    }
}
