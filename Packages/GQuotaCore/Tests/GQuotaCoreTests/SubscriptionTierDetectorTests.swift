import XCTest
@testable import GQuotaCore

final class SubscriptionTierDetectorTests: XCTestCase {
    func testDetectFromGetUserProfileJSONWithXSSIAndRedaction() throws {
        let payload = """
        )]}'
        {
          "userProfile": {
            "email": "alice@gmail.com",
            "displayName": "Alice",
            "userTier": {
              "id": "g1-ultra",
              "name": "Google AI Ultra"
            }
          },
          "availablePlans": [
            { "name": "Google AI Pro" }
          ]
        }
        """
        let result = try XCTUnwrap(
            SubscriptionTierDetector.detectFromJSON(
                data: Data(payload.utf8),
                endpointHint: "GetUserProfile"
            )
        )
        XCTAssertEqual(result.plan, .googleAIUltra)
        XCTAssertEqual(result.plan.defaultMonthlyFeeUSD, 249.99, accuracy: 1e-6)
        XCTAssertEqual(result.source, "rpc_json")
        let summary = try XCTUnwrap(result.redactedTierFieldSummary)
        XCTAssertTrue(summary.contains("GetUserProfile"))
        XCTAssertTrue(summary.contains("google_ai_ultra"))
        XCTAssertFalse(summary.contains("alice@gmail.com"))
        XCTAssertFalse(summary.contains("Alice"))
    }

    func testDetectFromGetUserAccountSettingsIgnoresUpgradeOptions() throws {
        let payload = """
        {
          "accountSettings": {
            "subscriptionTier": "TIER_PRO",
            "planName": "Google AI Pro"
          },
          "upgradeOptions": [
            { "tier": "TIER_ULTRA", "planName": "Google AI Ultra" }
          ]
        }
        """
        let result = try XCTUnwrap(
            SubscriptionTierDetector.detectFromJSON(
                data: Data(payload.utf8),
                endpointHint: "GetUserAccountSettings"
            )
        )
        XCTAssertEqual(result.plan, .googleAIPro)
        XCTAssertEqual(result.plan.defaultMonthlyFeeUSD, 19.99, accuracy: 1e-6)
    }

    func testDetectFreeTierFromJSON() throws {
        let payload = #"{"userTier":{"tier":"TIER_FREE","plan":"Free"}}"#
        let result = try XCTUnwrap(SubscriptionTierDetector.detectFromJSON(data: Data(payload.utf8)))
        XCTAssertEqual(result.plan, .freeOrPromo)
        XCTAssertEqual(result.plan.defaultMonthlyFeeUSD, 0.0, accuracy: 1e-6)
    }

    func testIgnoresTierKeywordsInsidePrivacyKeys() {
        let payload = """
        {
          "prompts": ["How much does Google AI Ultra cost?"],
          "conversations": [{"message": "Google AI Pro"}],
          "email": "pro@example.com"
        }
        """
        XCTAssertNil(SubscriptionTierDetector.detectFromJSON(data: Data(payload.utf8)))
    }

    func testDetectFromBinaryRPCMatchesAllowlistedTierTokensOnly() throws {
        var binary = Data([0x00, 0x00, 0x00, 0x00, 0x1F, 0x0A, 0x0F])
        binary.append(Data("Google AI Ultra".utf8))
        binary.append(Data([0x12, 0x10]))
        binary.append(Data("alice@gmail.com".utf8))

        let result = try XCTUnwrap(
            SubscriptionTierDetector.detectFromBinaryRPC(data: binary, endpointHint: "GetUserProfile")
        )
        XCTAssertEqual(result.plan, .googleAIUltra)
        XCTAssertEqual(result.source, "binary_rpc_hint")
        XCTAssertFalse(result.redactedTierFieldSummary?.contains("alice@gmail.com") ?? true)
    }

    func testDetectFromDOMBadgeSnippetsFiltersUpsellAndEmails() {
        // Upsell-only text must NOT falsely detect Ultra
        XCTAssertNil(SubscriptionTierDetector.detectFromDOMBadgeSnippets([
            "Upgrade to Google AI Ultra",
            "Try Google AI Pro for free",
            "alice.dev@gmail.com"
        ]))

        // Valid badges match cleanly
        XCTAssertEqual(
            SubscriptionTierDetector.detectFromDOMBadgeSnippets(["Upgrade to Google AI Ultra", "Google AI Pro"]),
            .googleAIPro
        )
        XCTAssertEqual(
            SubscriptionTierDetector.detectFromDOMBadgeSnippets(["Google AI Ultra", "Models & Usage"]),
            .googleAIUltra
        )
        XCTAssertEqual(
            SubscriptionTierDetector.detectFromDOMBadgeSnippets(["Free Plan"]),
            .freeOrPromo
        )
        XCTAssertEqual(
            SubscriptionTierDetector.detectFromDOMText("Models & Usage\nGoogle AI Pro\nWeekly limit remaining: 80%"),
            .googleAIPro
        )
    }

    func testMonthlyBreakEvenWithOfficialTierPrices() {
        let cal = Calendar(identifier: .gregorian)
        let now = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!
        let day1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let day5 = cal.date(from: DateComponents(year: 2026, month: 12, day: 5))!
        let buckets = [
            DailyUsageBucket(dateKey: "2026-12-01", date: day1, inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 12.0),
            DailyUsageBucket(dateKey: "2026-12-05", date: day5, inputTokens: 4000, outputTokens: 800, totalTokens: 4800, estimatedCostUSD: 48.0)
        ]

        // Pro ($19.99): $60 cumulative -> covered (3.0x), break-even on 2026-12-05
        let proSummary = MonthlyBreakEvenCalculator.buildSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: SubscriptionPlanPreset.googleAIPro.defaultMonthlyFeeUSD,
            referenceDate: now
        )
        XCTAssertEqual(proSummary.breakEvenDateKey, "2026-12-05")
        XCTAssertEqual(proSummary.roiMultiple ?? 0, 60.0 / 19.99, accuracy: 1e-4)

        // Ultra ($249.99): $60 cumulative -> not yet covered
        let ultraSummary = MonthlyBreakEvenCalculator.buildSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: SubscriptionPlanPreset.googleAIUltra.defaultMonthlyFeeUSD,
            referenceDate: now
        )
        XCTAssertNil(ultraSummary.breakEvenDateKey)
        XCTAssertEqual(ultraSummary.remainingToBreakEvenUSD, 189.99, accuracy: 1e-4)

        // Free ($0)
        let freeSummary = MonthlyBreakEvenCalculator.buildSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: SubscriptionPlanPreset.freeOrPromo.defaultMonthlyFeeUSD,
            referenceDate: now
        )
        XCTAssertNil(freeSummary.roiMultiple)
        XCTAssertEqual(freeSummary.remainingToBreakEvenUSD, 0, accuracy: 1e-6)
    }

    func testDiagnosticsExporterIncludesTierStructureAndRedactsSecrets() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-14T12:00:00Z")!
        var prefs = WidgetPreferences()
        prefs.applyDetectedSubscriptionPlan(.googleAIUltra)

        let bundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            preferences: prefs
        )
        let ctx = DiagnosticsExporter.DiagnosticsContext(
            appVersion: "1.0.0",
            appBuild: "1",
            bundle: bundle,
            syncStatus: .empty,
            tierRedactedStructure: "// https://antigravity.google.com/$rpc/GetUserProfile\n{\"userTier\":{\"id\":\"<string>\"}} alice@example.com",
            homeDirectoryPath: "/Users/alice"
        )
        let jsonData = try DiagnosticsExporter.buildRedactedDiagnosticsJSON(context: ctx, generatedAt: now)
        let decoded = try QuotaSnapshot.makeJSONDecoder().decode(DiagnosticsExporter.RedactedDiagnosticsBundle.self, from: jsonData)
        XCTAssertEqual(decoded.subscriptionPlan, "google_ai_ultra")
        XCTAssertEqual(decoded.subscriptionPlanSource, "automatic")
        XCTAssertEqual(decoded.detectedSubscriptionPlan, "google_ai_ultra")
        XCTAssertFalse(decoded.tierRedactedStructure.contains("alice@example.com"))

        let reportText = DiagnosticsExporter.buildRedactedDiagnosticsReport(context: ctx)
        XCTAssertTrue(reportText.contains("google_ai_ultra"))
        XCTAssertFalse(reportText.contains("alice@example.com"))
    }
}
