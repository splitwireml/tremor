import Foundation
import Testing
@testable import TremorCore

@Suite("WiFiHeatMap & AlertStyle Tests")
struct WiFiHeatMapTests {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Legacy dual-delivery 'both' AlertStyle migrates cleanly to single-channel floatingToast")
    func legacyBothAlertStyleMigratesToFloatingToast() throws {
        let json = Data("\"both\"".utf8)
        let decoded = try JSONDecoder().decode(AlertStyle.self, from: json)
        #expect(decoded == .floatingToast)
        #expect(MonitorSettings.default.alertStyle == .floatingToast)
    }

    @Test("Newly seen SSIDs default to opted-out and reject measurements until opted in")
    func newSSIDDefaultsToOptedOutAndIgnoresSamples() {
        var store = WiFiHeatMapStore()
        store.registerSeenSSID("iPhone Hotspot", at: baseDate)

        #expect(store.profiles["iPhone Hotspot"]?.isOptedIn == false)

        let spot = store.addSpot(ssid: "iPhone Hotspot", name: "Couch", x: 0.5, y: 0.5, at: baseDate)
        let measurement = RoomMeasurement(
            timestamp: baseDate,
            rssiDbm: -50,
            latencyMs: 20,
            downloadMbps: 80,
            linkRateMbps: 400,
            qualityScore: 88
        )
        let alert = store.recordMeasurement(
            ssid: "iPhone Hotspot",
            spotID: spot.id,
            measurement: measurement,
            now: baseDate
        )

        #expect(alert == nil)
        #expect(store.profiles["iPhone Hotspot"]?.spots.first?.samples.isEmpty == true)
    }

    @Test("Opted-in room builds 14-day baseline and alerts on anomalous speed/signal drop")
    func optedInRoomBuilds14DayBaselineAndAlertsOnAnomalousDrop() {
        var store = WiFiHeatMapStore()
        store.setOptIn(ssid: "HomeFiber_5G", enabled: true, at: baseDate)
        let spot = store.addSpot(
            ssid: "HomeFiber_5G",
            name: "Living Room",
            x: 0.3,
            y: 0.4,
            latitude: 25.2048,
            longitude: 55.2708,
            at: baseDate
        )

        // Seed 8 healthy samples across the past 10 days
        for day in 1...8 {
            let ts = baseDate.addingTimeInterval(Double(day) * 86_400)
            let healthy = RoomMeasurement(
                timestamp: ts,
                rssiDbm: -48,
                latencyMs: 18,
                downloadMbps: 110,
                linkRateMbps: 866,
                qualityScore: 92
            )
            let alert = store.recordMeasurement(ssid: "HomeFiber_5G", spotID: spot.id, measurement: healthy, now: ts)
            #expect(alert == nil)
        }

        // Sudden severe degradation on day 11 in the same room
        let dropTime = baseDate.addingTimeInterval(11 * 86_400)
        let degraded = RoomMeasurement(
            timestamp: dropTime,
            rssiDbm: -78,
            latencyMs: 145,
            downloadMbps: 14,
            linkRateMbps: 54,
            qualityScore: 28
        )
        let alert = store.recordMeasurement(ssid: "HomeFiber_5G", spotID: spot.id, measurement: degraded, now: dropTime)

        #expect(alert != nil)
        #expect(alert?.ssid == "HomeFiber_5G")
        #expect(alert?.roomName == "Living Room")
        #expect(alert?.baselineQuality == 92)
        #expect(alert?.currentQuality == 28)
    }

    @Test("Prunes historical room samples older than 14 days")
    func prunesMeasurementsOlderThan14Days() {
        var store = WiFiHeatMapStore()
        store.setOptIn(ssid: "Home", enabled: true, at: baseDate)
        let spot = store.addSpot(ssid: "Home", name: "Office", x: 0.7, y: 0.2, at: baseDate)

        // Day 0 old measurement
        store.recordMeasurement(
            ssid: "Home",
            spotID: spot.id,
            measurement: RoomMeasurement(
                timestamp: baseDate,
                rssiDbm: -50,
                latencyMs: 20,
                downloadMbps: nil,
                linkRateMbps: 600,
                qualityScore: 86
            ),
            now: baseDate
        )

        // Day 15 measurement -> Day 0 should be pruned
        let day15 = baseDate.addingTimeInterval(15 * 86_400)
        store.recordMeasurement(
            ssid: "Home",
            spotID: spot.id,
            measurement: RoomMeasurement(
                timestamp: day15,
                rssiDbm: -52,
                latencyMs: 21,
                downloadMbps: nil,
                linkRateMbps: 600,
                qualityScore: 84
            ),
            now: day15
        )

        let storedSamples = store.profiles["Home"]?.spots.first?.samples ?? []
        #expect(storedSamples.count == 1)
        #expect(storedSamples.first?.timestamp == day15)
    }

    @Test("Anomaly cooldown prevents duplicate room alerts within 30 minutes")
    func anomalyCooldownPreventsDuplicateAlerts() {
        var store = WiFiHeatMapStore()
        store.setOptIn(ssid: "Home", enabled: true, at: baseDate)
        let spot = store.addSpot(ssid: "Home", name: "Bedroom", x: 0.8, y: 0.8, at: baseDate)

        for i in 1...7 {
            let ts = baseDate.addingTimeInterval(Double(i) * 3_600)
            store.recordMeasurement(
                ssid: "Home",
                spotID: spot.id,
                measurement: RoomMeasurement(
                    timestamp: ts,
                    rssiDbm: -50,
                    latencyMs: 18,
                    downloadMbps: 95,
                    linkRateMbps: 700,
                    qualityScore: 90
                ),
                now: ts
            )
        }

        let tDrop1 = baseDate.addingTimeInterval(8 * 3_600)
        let first = store.recordMeasurement(
            ssid: "Home",
            spotID: spot.id,
            measurement: RoomMeasurement(
                timestamp: tDrop1,
                rssiDbm: -80,
                latencyMs: 160,
                downloadMbps: 8,
                linkRateMbps: 48,
                qualityScore: 22
            ),
            now: tDrop1
        )
        #expect(first != nil)

        // 5 minutes later -> still within 30-min cooldown
        let tDrop2 = tDrop1.addingTimeInterval(300)
        let second = store.recordMeasurement(
            ssid: "Home",
            spotID: spot.id,
            measurement: RoomMeasurement(
                timestamp: tDrop2,
                rssiDbm: -82,
                latencyMs: 170,
                downloadMbps: 6,
                linkRateMbps: 36,
                qualityScore: 18
            ),
            now: tDrop2
        )
        #expect(second == nil)
    }

    @Test("Quality score clearly separates strong and weak Wi-Fi measurements")
    func qualityScoreDistinguishesStrongAndWeakSignals() {
        let strong = WiFiHeatMapStore.computeQualityScore(
            rssiDbm: -46,
            latencyMs: 15,
            downloadMbps: 130,
            linkRateMbps: 866
        )
        let weak = WiFiHeatMapStore.computeQualityScore(
            rssiDbm: -84,
            latencyMs: 150,
            downloadMbps: 6,
            linkRateMbps: 24
        )
        #expect(strong >= 85)
        #expect(weak <= 30)
    }
}
