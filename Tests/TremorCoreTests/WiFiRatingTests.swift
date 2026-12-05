import Foundation
import Testing
@testable import TremorCore

@Suite("WiFiRatingTests")
struct WiFiRatingTests {
    @Test("Letter grade thresholds map cleanly from 0 to 100")
    func gradeThresholdsMapCorrectly() {
        #expect(WiFiGrade.from(score: 98) == .aPlus)
        #expect(WiFiGrade.from(score: 95) == .aPlus)
        #expect(WiFiGrade.from(score: 92) == .a)
        #expect(WiFiGrade.from(score: 86) == .aMinus)
        #expect(WiFiGrade.from(score: 82) == .bPlus)
        #expect(WiFiGrade.from(score: 76) == .b)
        #expect(WiFiGrade.from(score: 70) == .bMinus)
        #expect(WiFiGrade.from(score: 65) == .cPlus)
        #expect(WiFiGrade.from(score: 57) == .c)
        #expect(WiFiGrade.from(score: 48) == .d)
        #expect(WiFiGrade.from(score: 30) == .f)
    }

    @Test("Confidence matures from New through Learning and Reliable to Established")
    func confidenceMaturesWithSamplesDaysAndRooms() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var store = WiFiHeatMapStore()
        store.setOptIn(ssid: "HomeMesh", enabled: true, at: now.addingTimeInterval(-10 * 86400))

        // Early state: 1 room, 1 sample -> .new
        let living = store.addSpot(ssid: "HomeMesh", name: "Living Room", x: 0.3, y: 0.4, at: now)
        _ = store.recordMeasurement(
            ssid: "HomeMesh",
            spotID: living.id,
            measurement: RoomMeasurement(
                timestamp: now,
                rssiDbm: -50,
                latencyMs: 14,
                downloadMbps: 110,
                linkRateMbps: 600,
                qualityScore: WiFiHeatMapStore.computeQualityScore(rssiDbm: -50, latencyMs: 14, downloadMbps: 110, linkRateMbps: 600)
            ),
            now: now
        )
        let newRating = WiFiRatingEngine.evaluate(profile: store.profiles["HomeMesh"]!, store: store, now: now)
        #expect(newRating != nil)
        #expect(newRating?.confidence == .new)

        // Add 4+ samples -> .learning
        for offset in 1...4 {
            let ts = now.addingTimeInterval(-Double(offset) * 3600)
            _ = store.recordMeasurement(
                ssid: "HomeMesh",
                spotID: living.id,
                measurement: RoomMeasurement(
                    timestamp: ts,
                    rssiDbm: -52,
                    latencyMs: 16,
                    downloadMbps: 105,
                    linkRateMbps: 600,
                    qualityScore: WiFiHeatMapStore.computeQualityScore(rssiDbm: -52, latencyMs: 16, downloadMbps: 105, linkRateMbps: 600)
                ),
                now: now
            )
        }
        let learningRating = WiFiRatingEngine.evaluate(profile: store.profiles["HomeMesh"]!, store: store, now: now)
        #expect(learningRating?.confidence == .learning)

        // Add 2nd room and spread 12+ samples across >= 3 days -> .reliable
        let office = store.addSpot(ssid: "HomeMesh", name: "Office", x: 0.7, y: 0.5, at: now.addingTimeInterval(-4 * 86400))
        for day in 1...4 {
            for repeatIdx in 0...1 {
                let ts = now.addingTimeInterval(-Double(day) * 86400 - Double(repeatIdx) * 300)
                _ = store.recordMeasurement(
                    ssid: "HomeMesh",
                    spotID: office.id,
                    measurement: RoomMeasurement(
                        timestamp: ts,
                        rssiDbm: -56,
                        latencyMs: 18,
                        downloadMbps: 95,
                        linkRateMbps: 500,
                        qualityScore: WiFiHeatMapStore.computeQualityScore(rssiDbm: -56, latencyMs: 18, downloadMbps: 95, linkRateMbps: 500)
                    ),
                    now: now
                )
            }
        }
        let reliableRating = WiFiRatingEngine.evaluate(profile: store.profiles["HomeMesh"]!, store: store, now: now)
        #expect(reliableRating?.confidence == .reliable)

        // Add 3rd room and reach 25+ samples across >= 7 days -> .established
        let bedroom = store.addSpot(ssid: "HomeMesh", name: "Bedroom", x: 0.5, y: 0.8, at: now.addingTimeInterval(-8 * 86400))
        for day in 1...8 {
            for repeatIdx in 0...1 {
                let ts = now.addingTimeInterval(-Double(day) * 86400 - Double(repeatIdx) * 600)
                _ = store.recordMeasurement(
                    ssid: "HomeMesh",
                    spotID: bedroom.id,
                    measurement: RoomMeasurement(
                        timestamp: ts,
                        rssiDbm: -58,
                        latencyMs: 19,
                        downloadMbps: 90,
                        linkRateMbps: 480,
                        qualityScore: WiFiHeatMapStore.computeQualityScore(rssiDbm: -58, latencyMs: 19, downloadMbps: 90, linkRateMbps: 480)
                    ),
                    now: now
                )
            }
        }
        let establishedRating = WiFiRatingEngine.evaluate(profile: store.profiles["HomeMesh"]!, store: store, now: now)
        #expect(establishedRating?.confidence == .established)
        #expect(establishedRating?.confidenceProgress == 1.0)
    }

    @Test("Dead-zone room lowers coverage pillar and surfaces best vs weakest rooms")
    func deadZoneRoomLowersCoverageAndSurfacesExtremes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let strongLiving = RoomSpot(
            name: "Living Room",
            x: 0.25,
            y: 0.35,
            samples: (0..<6).map { idx in
                RoomMeasurement(
                    timestamp: now.addingTimeInterval(-Double(idx) * 3600),
                    rssiDbm: -46,
                    latencyMs: 12,
                    downloadMbps: 140,
                    linkRateMbps: 800,
                    qualityScore: 96
                )
            }
        )
        let weakBasement = RoomSpot(
            name: "Basement",
            x: 0.80,
            y: 0.80,
            samples: (0..<6).map { idx in
                RoomMeasurement(
                    timestamp: now.addingTimeInterval(-Double(idx) * 3600),
                    rssiDbm: -84,
                    latencyMs: 135,
                    downloadMbps: 8,
                    linkRateMbps: 54,
                    qualityScore: 26
                )
            }
        )

        let balancedProfile = SSIDHeatMapProfile(
            ssid: "FlatHome",
            isOptedIn: true,
            spots: [strongLiving]
        )
        let mixedProfile = SSIDHeatMapProfile(
            ssid: "FlatHome",
            isOptedIn: true,
            spots: [strongLiving, weakBasement]
        )

        let store = WiFiHeatMapStore(profiles: ["FlatHome": mixedProfile])
        let balancedRating = WiFiRatingEngine.evaluate(profile: balancedProfile, store: store, now: now)!
        let mixedRating = WiFiRatingEngine.evaluate(profile: mixedProfile, store: store, now: now)!

        #expect(mixedRating.coverageScore < balancedRating.coverageScore - 20)
        #expect(mixedRating.bestRoom?.name == "Living Room")
        #expect(mixedRating.weakestRoom?.name == "Basement")
        #expect(mixedRating.summary.contains("Living Room"))
        #expect(mixedRating.summary.contains("Basement"))
    }

    @Test("Hourly health buckets drive stability score and respect strict SSID opt-in")
    func healthBucketsDriveStabilityScore() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var store = WiFiHeatMapStore()
        store.registerSeenSSID("PhoneHotspot", at: now)
        #expect(store.recordNetworkHealthTick(ssid: "PhoneHotspot", state: .stable, at: now) == false)
        #expect(WiFiRatingEngine.evaluate(profile: store.profiles["PhoneHotspot"]!, store: store, now: now) == nil)

        store.setOptIn(ssid: "StableHome", enabled: true, at: now)
        store.setOptIn(ssid: "FlakyHome", enabled: true, at: now)

        for idx in 0..<40 {
            _ = store.recordNetworkHealthTick(
                ssid: "StableHome",
                state: .stable,
                at: now.addingTimeInterval(-Double(idx) * 30)
            )
            let flakyState: SignalState = (idx % 3 == 0) ? .dropImminent : .tremor
            _ = store.recordNetworkHealthTick(
                ssid: "FlakyHome",
                state: flakyState,
                at: now.addingTimeInterval(-Double(idx) * 30)
            )
        }

        let stableRating = WiFiRatingEngine.evaluate(profile: store.profiles["StableHome"]!, store: store, now: now)!
        let flakyRating = WiFiRatingEngine.evaluate(profile: store.profiles["FlakyHome"]!, store: store, now: now)!

        #expect(stableRating.stabilityScore >= 95)
        #expect(flakyRating.stabilityScore < 55)
        #expect(stableRating.overallScore > flakyRating.overallScore + 15)
    }

    @Test("Trend detects improving and declining 48h quality compared to days 3-14")
    func trendDetectsDecliningAndImprovingQuality() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let decliningSamples: [RoomMeasurement] = [
            RoomMeasurement(timestamp: now.addingTimeInterval(-6 * 86400), rssiDbm: -48, latencyMs: 14, downloadMbps: 120, linkRateMbps: 600, qualityScore: 92),
            RoomMeasurement(timestamp: now.addingTimeInterval(-4 * 86400), rssiDbm: -50, latencyMs: 16, downloadMbps: 115, linkRateMbps: 600, qualityScore: 90),
            RoomMeasurement(timestamp: now.addingTimeInterval(-12 * 3600), rssiDbm: -75, latencyMs: 95, downloadMbps: 22, linkRateMbps: 120, qualityScore: 44),
            RoomMeasurement(timestamp: now.addingTimeInterval(-2 * 3600), rssiDbm: -78, latencyMs: 110, downloadMbps: 18, linkRateMbps: 100, qualityScore: 40)
        ]
        let decliningProfile = SSIDHeatMapProfile(
            ssid: "HomeNet",
            isOptedIn: true,
            spots: [RoomSpot(name: "Study", x: 0.4, y: 0.4, samples: decliningSamples)]
        )
        let store = WiFiHeatMapStore(profiles: ["HomeNet": decliningProfile])
        let decliningRating = WiFiRatingEngine.evaluate(profile: decliningProfile, store: store, now: now)!
        if case let .declining(delta) = decliningRating.trend {
            #expect(delta >= 40)
        } else {
            Issue.record("Expected .declining trend, got \(decliningRating.trend)")
        }

        let improvingSamples: [RoomMeasurement] = [
            RoomMeasurement(timestamp: now.addingTimeInterval(-7 * 86400), rssiDbm: -76, latencyMs: 90, downloadMbps: 20, linkRateMbps: 120, qualityScore: 48),
            RoomMeasurement(timestamp: now.addingTimeInterval(-5 * 86400), rssiDbm: -74, latencyMs: 85, downloadMbps: 24, linkRateMbps: 130, qualityScore: 52),
            RoomMeasurement(timestamp: now.addingTimeInterval(-10 * 3600), rssiDbm: -48, latencyMs: 14, downloadMbps: 130, linkRateMbps: 700, qualityScore: 94),
            RoomMeasurement(timestamp: now.addingTimeInterval(-1 * 3600), rssiDbm: -46, latencyMs: 12, downloadMbps: 135, linkRateMbps: 720, qualityScore: 96)
        ]
        let improvingProfile = SSIDHeatMapProfile(
            ssid: "HomeNet",
            isOptedIn: true,
            spots: [RoomSpot(name: "Study", x: 0.4, y: 0.4, samples: improvingSamples)]
        )
        let improvingRating = WiFiRatingEngine.evaluate(profile: improvingProfile, store: store, now: now)!
        if case let .improving(delta) = improvingRating.trend {
            #expect(delta >= 40)
        } else {
            Issue.record("Expected .improving trend, got \(improvingRating.trend)")
        }
    }

    @Test("Legacy persisted WiFiHeatMapStore JSON without healthBuckets decodes cleanly")
    func backwardsCompatibleDecodeWithoutHealthBuckets() throws {
        let legacyJSON = """
        {
          "profiles": {
            "LegacyHome": {
              "ssid": "LegacyHome",
              "isOptedIn": true,
              "firstSeenAt": 750000000,
              "lastSeenAt": 750100000,
              "spots": []
            }
          }
        }
        """
        let data = Data(legacyJSON.utf8)
        let decoded = try JSONDecoder().decode(WiFiHeatMapStore.self, from: data)
        let profile = decoded.profiles["LegacyHome"]
        #expect(profile != nil)
        #expect(profile?.isOptedIn == true)
        #expect(profile?.healthBuckets.isEmpty == true)
        #expect(profile?.spots.isEmpty == true)
    }

    @Test("WiFiRating marks zero room samples as unrated and flips to rated after first sample")
    func zeroSamplesIsUnratedUntilFirstRoomSample() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var store = WiFiHeatMapStore()
        store.setOptIn(ssid: "GalaxicoDeco", enabled: true, at: now)
        _ = store.recordNetworkHealthTick(ssid: "GalaxicoDeco", state: .stable, at: now)

        let emptyRating = WiFiRatingEngine.evaluate(profile: store.profiles["GalaxicoDeco"]!, store: store, now: now)!
        #expect(emptyRating.isRated == false)
        #expect(emptyRating.summary.contains("Tap a room below"))

        let office = store.addSpot(ssid: "GalaxicoDeco", name: "Office", x: 0.3, y: 0.4, at: now)
        _ = store.recordMeasurement(
            ssid: "GalaxicoDeco",
            spotID: office.id,
            measurement: RoomMeasurement(
                timestamp: now,
                rssiDbm: -45,
                latencyMs: 12,
                downloadMbps: 150,
                linkRateMbps: 540,
                qualityScore: 95
            ),
            now: now
        )
        let sampledRating = WiFiRatingEngine.evaluate(profile: store.profiles["GalaxicoDeco"]!, store: store, now: now)!
        #expect(sampledRating.isRated == true)
    }

    @Test("Backwards-compatible MonitorSettings decoding defaults hasCompletedOnboarding to false")
    func monitorSettingsOnboardingDecodeDefault() throws {
        let legacyJSON = """
        {
          "targetHost": "1.1.1.1",
          "probeMode": "auto",
          "intervalSeconds": 1.0,
          "sensitivity": "balanced",
          "menuBarDisplayMode": "sparklineAndMs",
          "alertStyle": "floatingToast",
          "soundEnabled": true,
          "alertCooldownSeconds": 45.0
        }
        """
        let decoded = try JSONDecoder().decode(MonitorSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.hasCompletedOnboarding == false)
        #expect(decoded.autoUpdateEnabled == true)
    }

    @Test("Mesh pod BSSID auto-matches unique room and skips ambiguous shared APs")
    func meshBSSIDAutoMatchesUniqueRoomAndSkipsAmbiguousSharedAP() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var store = WiFiHeatMapStore()
        store.setOptIn(ssid: "GalaxicoDeco", enabled: true, at: now)

        let living = store.addSpot(
            ssid: "GalaxicoDeco",
            name: "Living Room",
            x: 0.25,
            y: 0.30,
            bssid: "AA:BB:CC:11:22:01",
            at: now
        )
        let bedroom = store.addSpot(
            ssid: "GalaxicoDeco",
            name: "Bedroom",
            x: 0.75,
            y: 0.70,
            bssid: "AA:BB:CC:11:22:02",
            at: now
        )
        #expect(store.profiles["GalaxicoDeco"]?.activeSpotID == bedroom.id)

        // Switching to node 01 (unique to Living Room) auto-selects Living Room
        let matched = store.autoMatchActiveSpot(ssid: "GalaxicoDeco", bssid: "aa:bb:cc:11:22:01")
        #expect(matched?.id == living.id)
        #expect(store.profiles["GalaxicoDeco"]?.activeSpotID == living.id)

        // Adding another room sharing node 01 makes node 01 ambiguous -> autoMatch returns nil without changing activeSpotID
        let hallway = store.addSpot(
            ssid: "GalaxicoDeco",
            name: "Hallway",
            x: 0.50,
            y: 0.50,
            bssid: "AA:BB:CC:11:22:01",
            at: now
        )
        store.setActiveSpot(ssid: "GalaxicoDeco", spotID: bedroom.id)
        let ambiguous = store.autoMatchActiveSpot(ssid: "GalaxicoDeco", bssid: "aa:bb:cc:11:22:01")
        #expect(ambiguous == nil)
        #expect(store.profiles["GalaxicoDeco"]?.activeSpotID == bedroom.id)
        #expect(hallway.knownBSSIDs == ["aa:bb:cc:11:22:01"])
    }

    @Test("nextSpotName generates clean multi-spot suffixes for the same room")
    func nextSpotNameGeneratesMultiSpotNames() {
        #expect(WiFiHeatMapStore.nextSpotName(baseName: "Living Room", existingNames: []) == "Living Room")
        #expect(
            WiFiHeatMapStore.nextSpotName(baseName: "Living Room", existingNames: ["living room", "Office"])
                == "Living Room · Spot 2"
        )
        #expect(
            WiFiHeatMapStore.nextSpotName(
                baseName: "Living Room",
                existingNames: ["Living Room", "Living Room · Spot 2"]
            ) == "Living Room · Spot 3"
        )
    }

    @Test("Legacy persisted RoomSpot JSON without knownBSSIDs decodes cleanly")
    func legacyRoomSpotDecodesWithoutKnownBSSIDs() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Office",
          "x": 0.4,
          "y": 0.5,
          "samples": []
        }
        """
        let spot = try JSONDecoder().decode(RoomSpot.self, from: Data(legacyJSON.utf8))
        #expect(spot.name == "Office")
        #expect(spot.knownBSSIDs.isEmpty)
        #expect(spot.samples.isEmpty)
    }
}
