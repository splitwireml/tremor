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

    func deliver(_ event: AlertEvent, soundEnabled: Bool) {
        guard Self.isAppBundle else { return }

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
