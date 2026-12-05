import CoreLocation
import CoreWLAN
import Foundation
import TremorCore

@MainActor
final class WiFiMonitor: NSObject, CLLocationManagerDelegate {
    private let wifiClient = CWWiFiClient.shared()
    private var locationManager: CLLocationManager?

    private(set) var lastLatitude: Double?
    private(set) var lastLongitude: Double?

    var onUpdate: (() -> Void)?

    var isLocationAuthorized: Bool {
        let status = (locationManager ?? CLLocationManager()).authorizationStatus
        return status == .authorizedAlways
    }

    var canRequestLocation: Bool {
        let status = (locationManager ?? CLLocationManager()).authorizationStatus
        return status == .notDetermined
    }

    /// Lazily requests Location permission only when the user explicitly opts in inside Room Map.
    func requestLocationAndSSIDAccess() {
        let manager = ensureLocationManager()
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedAlways {
            manager.requestLocation()
        }
    }

    func refreshCoordinateOnceIfAuthorized() {
        guard isLocationAuthorized else { return }
        ensureLocationManager().requestLocation()
    }

    func readCurrentSignal() -> WiFiSignalReading? {
        guard let iface = wifiClient.interface(), iface.powerOn() else {
            return nil
        }

        let rssi = iface.rssiValue()
        let noise = iface.noiseMeasurement()
        let txRate = iface.transmitRate()
        // CoreWLAN returns 0 RSSI when not associated to any Wi-Fi network.
        guard rssi != 0 || iface.ssid() != nil else {
            return nil
        }

        let bandLabel: String
        switch iface.wlanChannel()?.channelBand {
        case .band2GHz: bandLabel = "2.4 GHz"
        case .band5GHz: bandLabel = "5 GHz"
        case .band6GHz: bandLabel = "6 GHz"
        default: bandLabel = "Wi-Fi"
        }

        return WiFiSignalReading(
            ssid: iface.ssid(),
            bssid: iface.bssid(),
            rssiDbm: rssi,
            noiseDbm: noise,
            linkRateMbps: txRate,
            bandLabel: bandLabel,
            latitude: lastLatitude,
            longitude: lastLongitude
        )
    }

    func savedNetworkSSIDs() -> [String] {
        guard let iface = wifiClient.interface(),
              let profiles = iface.configuration()?.networkProfiles.array as? [CWNetworkProfile] else {
            return []
        }
        return profiles.compactMap(\.ssid).filter { !$0.isEmpty }
    }

    private func ensureLocationManager() -> CLLocationManager {
        if let locationManager {
            return locationManager
        }
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
        locationManager = manager
        return manager
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let authorized = (manager.authorizationStatus == .authorizedAlways)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if authorized {
                self.locationManager?.requestLocation()
            }
            self.onUpdate?()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coord = locations.last?.coordinate else { return }
        let lat = coord.latitude
        let lon = coord.longitude
        Task { @MainActor [weak self] in
            self?.lastLatitude = lat
            self?.lastLongitude = lon
            self?.onUpdate?()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Location coordinate is strictly optional; RSSI/room-pin mapping keeps working without it.
    }
}
