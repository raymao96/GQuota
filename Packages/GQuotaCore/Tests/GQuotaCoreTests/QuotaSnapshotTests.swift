import XCTest
@testable import GQuotaCore

final class QuotaSnapshotTests: XCTestCase {
    func testSchemaV1JSONRoundTrip() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:10:00Z")!
        let fiveHourReset = ISO8601DateFormatter().date(from: "2026-12-08T19:55:00Z")!
        let weeklyReset = ISO8601DateFormatter().date(from: "2026-12-12T06:00:00Z")!

        let snapshot = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.82, resetAt: fiveHourReset, windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.68, resetAt: weeklyReset, windowDuration: 604_800),
            trendPoints: [0.96, 0.94, 0.90, 0.88, 0.85, 0.82],
            localTokens: LocalTokens(todayTokens: 142_000, weekTokens: 1_800_000),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )

        let data = try QuotaSnapshot.makeJSONEncoder().encode(snapshot)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(jsonString.contains("\"schemaVersion\" : 1"))
        XCTAssertTrue(jsonString.contains("\"service\" : \"gemini\""))
        XCTAssertTrue(jsonString.contains("\"dataSource\" : \"accountSession\""))

        let decoded = try QuotaSnapshot.makeJSONDecoder().decode(QuotaSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
    }

    func testRatioClampingBounds() {
        let now = Date()
        let low = QuotaWindow(remainingRatio: -0.4, resetAt: now, windowDuration: 18_000)
        let high = QuotaWindow(remainingRatio: 1.7, resetAt: now, windowDuration: 18_000)
        XCTAssertEqual(low.remainingRatio, 0.0, accuracy: 1e-9)
        XCTAssertEqual(low.usedRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(high.remainingRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(high.usedRatio, 0.0, accuracy: 1e-9)
    }

    func testAppGroupSnapshotStoreSaveLoadClear() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GQuotaStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        XCTAssertNil(try store.load())

        // Default directory must reside in Application Support/GQuota (never Group Containers)
        let defaultDir = try AppGroupSnapshotStore().storageDirectoryURL()
        XCTAssertEqual(defaultDir.lastPathComponent, "GQuota")
        XCTAssertFalse(defaultDir.path.contains("Group Containers"))

        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:10:00Z")!
        let bundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "TestMac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "TestMac"),
            preferences: WidgetPreferences(style: .rings, theme: .dark, displayMode: .used, showLocalTokens: false),
            isSignedIn: true,
            accountDisplayLabel: "Local Session",
            updatedAt: now
        )

        try store.save(bundle)
        let loaded = try store.load()
        XCTAssertEqual(loaded, bundle)

        try store.clear()
        XCTAssertNil(try store.load())
    }

    func testWidgetPreferencesBackwardCompatibilityAndShowMenuBarPercentage() throws {
        // Default values
        let defaults = WidgetPreferences()
        XCTAssertFalse(defaults.showMenuBarPercentage)
        XCTAssertTrue(defaults.showInDock)
        XCTAssertEqual(defaults.menuBarFocus, .geminiFiveHour)

        // Legacy JSON missing `showMenuBarPercentage` & using legacy `"gemini"` focus must decode cleanly
        let legacyJSON = """
        {
          "style": "rings",
          "theme": "dark",
          "displayMode": "used",
          "showLocalTokens": false,
          "menuBarFocus": "gemini"
        }
        """.data(using: .utf8)!
        let decodedLegacy = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.style, .rings)
        XCTAssertEqual(decodedLegacy.theme, .dark)
        XCTAssertEqual(decodedLegacy.displayMode, .used)
        XCTAssertFalse(decodedLegacy.showLocalTokens)
        XCTAssertEqual(decodedLegacy.menuBarFocus, .geminiFiveHour)
        XCTAssertFalse(decodedLegacy.showMenuBarPercentage)
        XCTAssertTrue(decodedLegacy.showInDock)

        // Legacy `"bottleneck"` -> `.geminiFiveHour`, `"antigravity"` -> `.antigravityFiveHour`
        let bottleneckJSON = Data(#"{"menuBarFocus":"bottleneck"}"#.utf8)
        let decodedBottleneck = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: bottleneckJSON)
        XCTAssertEqual(decodedBottleneck.menuBarFocus, .geminiFiveHour)

        let agyJSON = Data(#"{"menuBarFocus":"antigravity"}"#.utf8)
        let decodedAgy = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: agyJSON)
        XCTAssertEqual(decodedAgy.menuBarFocus, .antigravityFiveHour)

        // Round-trip when `showMenuBarPercentage` is true, `showInDock` is false, and new focus cases are used
        let updated = WidgetPreferences(menuBarFocus: .antigravityWeekly, showMenuBarPercentage: true, showInDock: false)
        let encoded = try QuotaSnapshot.makeJSONEncoder().encode(updated)
        let decoded = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: encoded)
        XCTAssertTrue(decoded.showMenuBarPercentage)
        XCTAssertFalse(decoded.showInDock)
        XCTAssertEqual(decoded.menuBarFocus, .antigravityWeekly)
    }

    func testSecondaryPoolPreservedAcrossWithLocalTokensWithDataSourceAndStaleEvaluator() {
        let now = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!
        let primaryFiveHour = QuotaWindow(
            remainingRatio: 1.0,
            resetAt: now.addingTimeInterval(4 * 3600),
            windowDuration: QuotaWindow.fiveHourDuration
        )
        let primaryWeekly = QuotaWindow(
            remainingRatio: 0.62,
            resetAt: now.addingTimeInterval(2 * 86_400 + 13 * 3600),
            windowDuration: QuotaWindow.weeklyDuration
        )
        let secondary = SecondaryPoolQuota(
            displayName: "Claude / GPT",
            fiveHour: QuotaWindow(
                remainingRatio: 0.90,
                resetAt: now.addingTimeInterval(3 * 3600),
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0.52,
                resetAt: now.addingTimeInterval(5 * 86_400 + 15 * 3600),
                windowDuration: QuotaWindow.weeklyDuration
            )
        )

        let original = QuotaSnapshot(
            service: .antigravity,
            fiveHour: primaryFiveHour,
            weekly: primaryWeekly,
            secondaryPool: secondary,
            trendPoints: [1.0, 0.95],
            localTokens: LocalTokens(todayTokens: 1_000, weekTokens: 10_000),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "TestMac"
        )

        let updatedTokens = LocalTokens(todayTokens: 4_500, weekTokens: 28_000)
        let withTokens = original.withLocalTokens(updatedTokens)
        XCTAssertEqual(withTokens.localTokens, updatedTokens)
        XCTAssertEqual(withTokens.secondaryPool, secondary)

        let withSource = withTokens.withDataSource(.authRequired)
        XCTAssertEqual(withSource.dataSource, .authRequired)
        XCTAssertEqual(withSource.secondaryPool, secondary)

        let staleDate = now.addingTimeInterval(StaleEvaluator.defaultStaleThreshold + 60)
        let degraded = StaleEvaluator.applyingStaleIfNeeded(withTokens, at: staleDate)
        XCTAssertEqual(degraded.dataSource, .stale)
        XCTAssertEqual(degraded.localTokens, updatedTokens)
        XCTAssertEqual(degraded.secondaryPool, secondary)
    }

    func testSubscriptionPlanAutoDetectAndManualOverridePreferences() throws {
        var prefs = WidgetPreferences()
        XCTAssertEqual(prefs.subscriptionPlanSource, .automatic)
        XCTAssertNil(prefs.detectedSubscriptionPlan)
        XCTAssertEqual(prefs.subscriptionPlan, .googleAIPro)
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 19.99, accuracy: 1e-6)

        // Auto-detect applies Ultra ($249.99) when source is automatic
        prefs.applyDetectedSubscriptionPlan(.googleAIUltra)
        XCTAssertEqual(prefs.detectedSubscriptionPlan, .googleAIUltra)
        XCTAssertEqual(prefs.subscriptionPlan, .googleAIUltra)
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 249.99, accuracy: 1e-6)

        // Manual switch locks out subsequent auto-detect updates
        prefs.selectManualSubscriptionPlan(.googleAIPro)
        XCTAssertEqual(prefs.subscriptionPlanSource, .manual)
        XCTAssertEqual(prefs.subscriptionPlan, .googleAIPro)
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 19.99, accuracy: 1e-6)

        prefs.applyDetectedSubscriptionPlan(.googleAIUltra)
        XCTAssertEqual(prefs.subscriptionPlan, .googleAIPro, "Manual plan must not be overwritten")
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 19.99, accuracy: 1e-6)
        XCTAssertEqual(prefs.detectedSubscriptionPlan, .googleAIUltra)

        // Custom monthly fee locks out subsequent auto-detect updates
        prefs.setManualCustomMonthlyFeeUSD(45.0)
        XCTAssertEqual(prefs.subscriptionPlanSource, .manual)
        XCTAssertEqual(prefs.subscriptionPlan, .custom)
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 45.0, accuracy: 1e-6)

        prefs.applyDetectedSubscriptionPlan(.freeOrPromo)
        XCTAssertEqual(prefs.subscriptionPlan, .custom)
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 45.0, accuracy: 1e-6)
        XCTAssertEqual(prefs.detectedSubscriptionPlan, .freeOrPromo)

        // Switching back to automatic immediately applies latest detected plan
        prefs.enableAutomaticSubscriptionPlanDetection()
        XCTAssertEqual(prefs.subscriptionPlanSource, .automatic)
        XCTAssertEqual(prefs.subscriptionPlan, .freeOrPromo)
        XCTAssertEqual(prefs.subscriptionMonthlyFeeUSD, 0.0, accuracy: 1e-6)

        // Legacy JSON compatibility: custom -> manual, preset -> automatic
        let legacyCustomJSON = Data(#"{"subscriptionPlan":"custom","subscriptionMonthlyFeeUSD":30}"#.utf8)
        let decodedCustom = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: legacyCustomJSON)
        XCTAssertEqual(decodedCustom.subscriptionPlanSource, .manual)

        let legacyProJSON = Data(#"{"subscriptionPlan":"google_ai_pro"}"#.utf8)
        let decodedPro = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: legacyProJSON)
        XCTAssertEqual(decodedPro.subscriptionPlanSource, .automatic)
    }

    func testDockIconStyleOrderCodableAndLocalization() throws {
        // Strict 1-7 picker order
        XCTAssertEqual(
            DockIconStyle.allCases,
            [.classic, .sunsetFlat, .sapphireGlass, .sunsetGlass, .ceramicMono, .auroraRing, .retroTerminal]
        )

        // Default is Classic
        let defaults = WidgetPreferences()
        XCTAssertEqual(defaults.dockIconStyle, .classic)

        // Round-trip Codable
        let custom = WidgetPreferences(showInDock: true, dockIconStyle: .retroTerminal)
        let encoded = try QuotaSnapshot.makeJSONEncoder().encode(custom)
        let decoded = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: encoded)
        XCTAssertEqual(decoded.dockIconStyle, .retroTerminal)

        // Unknown raw value gracefully falls back to .classic
        let unknownJSON = Data(#"{"dockIconStyle":"nonexistent_future_icon"}"#.utf8)
        let decodedUnknown = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: unknownJSON)
        XCTAssertEqual(decodedUnknown.dockIconStyle, .classic)

        // Legacy JSON missing dockIconStyle defaults to .classic
        let legacyJSON = Data(#"{"showInDock":true}"#.utf8)
        let decodedLegacy = try QuotaSnapshot.makeJSONDecoder().decode(WidgetPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.dockIconStyle, .classic)

        // All 7 icons have localized labels across en / zh-Hant / zh-Hans
        for language in AppLanguage.allCases {
            for style in DockIconStyle.allCases {
                let label = style.label(for: language)
                XCTAssertFalse(label.isEmpty)
                XCTAssertFalse(label.hasPrefix("dock_icon."), "Missing localization for \(style.rawValue) in \(language.rawValue)")
            }
        }
        XCTAssertEqual(DockIconStyle.classic.label(for: .zhHant), "經典藍紫")
        XCTAssertEqual(DockIconStyle.classic.label(for: .en), "Classic")
        XCTAssertEqual(DockIconStyle.retroTerminal.label(for: .zhHant), "復古終端")
        XCTAssertEqual(DockIconStyle.retroTerminal.label(for: .en), "Retro Terminal")
    }
}
