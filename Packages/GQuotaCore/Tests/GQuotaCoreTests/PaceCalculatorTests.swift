import XCTest
@testable import GQuotaCore

final class PaceCalculatorTests: XCTestCase {
    func testBidirectionalDisplayAndPaceMarker() {
        let windowStart = Date(timeIntervalSince1970: 1_700_000_000)
        let duration: TimeInterval = 18_000 // 5 hours
        let resetAt = windowStart.addingTimeInterval(duration)
        let window = QuotaWindow(remainingRatio: 0.75, resetAt: resetAt, windowDuration: duration)

        // At 0% elapsed (start of window)
        XCTAssertEqual(PaceCalculator.displayRatio(remainingRatio: 0.75, mode: .remaining), 0.75, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.displayRatio(remainingRatio: 0.75, mode: .used), 0.25, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .remaining, at: windowStart), 1.0, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .used, at: windowStart), 0.0, accuracy: 1e-9)

        // At 50% elapsed (2.5 hours in)
        let midpoint = windowStart.addingTimeInterval(duration * 0.5)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .remaining, at: midpoint), 0.50, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .used, at: midpoint), 0.50, accuracy: 1e-9)
        XCTAssertTrue(PaceCalculator.isWithinSafeZone(for: window, mode: .remaining, at: midpoint))
        XCTAssertTrue(PaceCalculator.isWithinSafeZone(for: window, mode: .used, at: midpoint))

        // At 10% elapsed (remainingTimeRatio = 0.90) -> 75% remaining is behind pace (unsafe in both modes)
        let early = windowStart.addingTimeInterval(duration * 0.1)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .remaining, at: early), 0.90, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .used, at: early), 0.10, accuracy: 1e-9)
        XCTAssertFalse(PaceCalculator.isWithinSafeZone(for: window, mode: .remaining, at: early))
        XCTAssertFalse(PaceCalculator.isWithinSafeZone(for: window, mode: .used, at: early))

        // Out-of-bounds timestamps clamp cleanly to [0, 1]
        let beforeStart = windowStart.addingTimeInterval(-3600)
        let afterReset = resetAt.addingTimeInterval(3600)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .remaining, at: beforeStart), 1.0, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .used, at: afterReset), 1.0, accuracy: 1e-9)
        XCTAssertEqual(PaceCalculator.paceMarkerRatio(for: window, mode: .remaining, at: afterReset), 0.0, accuracy: 1e-9)
    }

    func testSparkRingFourPoolWindowFocusMapping() {
        let now = Date()
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.82, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.58, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.35, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.74, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )

        // Gemini 5H / Weekly (Remaining & Used)
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .geminiFiveHour, mode: .remaining),
            0.82,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .geminiFiveHour, mode: .used),
            0.18,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .geminiWeekly, mode: .remaining),
            0.58,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .geminiWeekly, mode: .used),
            0.42,
            accuracy: 1e-9
        )

        // Antigravity 5H / Weekly (Remaining & Used)
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .antigravityFiveHour, mode: .remaining),
            0.35,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .antigravityFiveHour, mode: .used),
            0.65,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .antigravityWeekly, mode: .remaining),
            0.74,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [gemini, agy], focus: .antigravityWeekly, mode: .used),
            0.26,
            accuracy: 1e-9
        )
    }

    func testMenuBarPercentageTextVisibilityAndModes() {
        let now = Date()
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.78, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.35, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.74, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )

        // Disabled -> nil
        let hiddenBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(showMenuBarPercentage: false),
            isSignedIn: true
        )
        XCTAssertNil(PaceCalculator.menuBarPercentageText(bundle: hiddenBundle))

        // Unauthenticated with valid localCache snapshots still displays percentage when enabled
        let localCacheOnlyGemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.78, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let signedOutLocalCacheBundle = QuotaSnapshotBundle(
            gemini: localCacheOnlyGemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: true),
            isSignedIn: false
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: signedOutLocalCacheBundle), "35%")

        // Unauthenticated with degraded/unauthenticated snapshots -> nil
        let signedOutInvalidBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now),
            antigravity: .unauthenticated(service: .antigravity, now: now),
            preferences: WidgetPreferences(showMenuBarPercentage: true),
            isSignedIn: false
        )
        XCTAssertNil(PaceCalculator.menuBarPercentageText(bundle: signedOutInvalidBundle))

        // Signed in + Antigravity 5H Remaining -> 35%
        let remainingBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: remainingBundle), "35%")

        // Signed in + Antigravity 5H Used -> 65%
        let usedBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .used, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: usedBundle), "65%")

        // Signed in + Gemini 5H / Weekly focus -> 78% / 64% Remaining
        let geminiFocusBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .geminiFiveHour, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: geminiFocusBundle), "78%")

        let geminiWeeklyBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .geminiWeekly, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: geminiWeeklyBundle), "64%")

        // Signed in + targeted pool has no valid snapshot (.authRequired / .parseError) -> nil
        let invalidGeminiBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now),
            antigravity: agy.withDataSource(.parseError),
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .geminiFiveHour, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertNil(PaceCalculator.menuBarPercentageText(bundle: invalidGeminiBundle))
    }

    func testMenuBarPercentageTextDisplaysLocalCacheWhenSignedOut() {
        let now = Date()
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.86, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.71, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.24, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.52, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )

        let remainingBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: true),
            isSignedIn: false
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: remainingBundle), "24%")

        let usedBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .used, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: true),
            isSignedIn: false
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: usedBundle), "76%")

        let geminiFocusBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .geminiFiveHour, showMenuBarPercentage: true),
            isSignedIn: false
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: geminiFocusBundle), "86%")

        let agyWeeklyBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .antigravityWeekly, showMenuBarPercentage: true),
            isSignedIn: false
        )
        XCTAssertEqual(PaceCalculator.menuBarPercentageText(bundle: agyWeeklyBundle), "52%")
    }

    func testSparkRingExcludesDegradedPoolsAndAvoidsFakePercentages() {
        let now = Date()
        let healthyGemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.82, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let degradedAgy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.01, resetAt: now, windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.0, resetAt: now, windowDuration: 604_800),
            dataSource: .parseError,
            syncedAt: now,
            sourceDevice: "Mac"
        )

        // Healthy Gemini focus reads Gemini 5H / Weekly regardless of degraded Antigravity
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [healthyGemini, degradedAgy], focus: .geminiFiveHour, mode: .remaining),
            0.82,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [healthyGemini, degradedAgy], focus: .geminiFiveHour, mode: .used),
            0.18,
            accuracy: 1e-9
        )

        // Targeting degraded Antigravity pool yields 0.0 ring ratio and nil percentage text
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [healthyGemini, degradedAgy], focus: .antigravityFiveHour, mode: .remaining),
            0.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [healthyGemini, degradedAgy], focus: .antigravityFiveHour, mode: .used),
            0.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: [healthyGemini, degradedAgy], focus: .antigravityWeekly, mode: .remaining),
            0.0,
            accuracy: 1e-9
        )
        let agyFocusedBundle = QuotaSnapshotBundle(
            gemini: healthyGemini,
            antigravity: degradedAgy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertNil(PaceCalculator.menuBarPercentageText(bundle: agyFocusedBundle))

        // Only degraded/unauthenticated pools exist -> 0.0 ring ratio & nil percentage text
        let allDegraded = [QuotaSnapshot.unauthenticated(service: .gemini, now: now), degradedAgy]
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: allDegraded, focus: .geminiFiveHour, mode: .remaining),
            0.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            PaceCalculator.sparkRingRatio(snapshots: allDegraded, focus: .geminiWeekly, mode: .used),
            0.0,
            accuracy: 1e-9
        )
        let allDegradedBundle = QuotaSnapshotBundle(
            gemini: allDegraded[0],
            antigravity: degradedAgy,
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .geminiFiveHour, showMenuBarPercentage: true),
            isSignedIn: true
        )
        XCTAssertNil(PaceCalculator.menuBarPercentageText(bundle: allDegradedBundle))
    }

    func testPreferredCountdownWindow() {
        let now = Date()
        let consumed5H = QuotaWindow(remainingRatio: 0.78, resetAt: now.addingTimeInterval(7200), windowDuration: 18_000)
        let weeklySoon = QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(3600), windowDuration: 604_800)
        // Consumed 5H always shows 5H reset countdown
        XCTAssertEqual(
            PaceCalculator.preferredCountdownWindow(fiveHour: consumed5H, weekly: weeklySoon, at: now),
            consumed5H
        )

        let unconsumed5H = QuotaWindow(remainingRatio: 1.0, resetAt: now.addingTimeInterval(18_000), windowDuration: 18_000)
        // Unconsumed 5H picks closer weekly reset
        XCTAssertEqual(
            PaceCalculator.preferredCountdownWindow(fiveHour: unconsumed5H, weekly: weeklySoon, at: now),
            weeklySoon
        )
    }
}
