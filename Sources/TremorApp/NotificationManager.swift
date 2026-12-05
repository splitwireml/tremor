import Foundation
import TremorCore
import UserNotifications

@MainActor
final class NotificationManager {
    static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private var authorizationRequested = false

    func requestAuthorizationIfAvailable() {
        guard Self.isAppBundle, !authorizationRequested else { return }
        authorizationRequested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Delivers via macOS Notification Center only if authorized; otherwise runs `fallback` once so two alerts never fire together.
    func deliverIfAuthorized(
        _ event: AlertEvent,
        soundEnabled: Bool,
        fallback: @escaping @MainActor @Sendable () -> Void
    ) {
        guard Self.isAppBundle else {
            fallback()
            return
        }

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            let status = settings.authorizationStatus
            let allowed = (status == .authorized || status == .provisional)
            Task { @MainActor in
                if allowed {
                    self?.postSystemNotification(event, soundEnabled: soundEnabled)
                } else {
                    fallback()
                }
            }
        }
    }

    private func postSystemNotification(_ event: AlertEvent, soundEnabled: Bool) {
        let content = UNMutableNotificationContent()
        switch event {
        case .dropImminent(let prediction):
            content.title = "Heads up — signal fading"
            let detail = prediction.reasons.first ?? "Latency spike detected"
            content.body = "\(detail). Save your work before the signal drops."

        case .connectionLost:
            content.title = "Signal dropped"
            content.body = "Connection went offline. Tremor will ping you when it recovers."

        case .connectionRestored(let currentMs):
            content.title = "Back online!"
            content.body = "Signal stabilized at \(Int(currentMs.rounded())) ms."

        case .roomAnomaly(let alert):
            content.title = "Unusual drop in \(alert.roomName)"
            content.body = alert.summary

        case .appUpdated(let version):
            content.title = "Updated to Tremor v\(version)"
            content.body = "Restarted cleanly with the latest release."

        case .updateAvailable(let version):
            content.title = "Tremor v\(version) ready"
            content.body = "Open Settings to apply the update or restart when idle."
        }

        if soundEnabled {
            content.sound = .default
        }

        let request = UNNotificationRequest(
            identifier: "tremor.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}
