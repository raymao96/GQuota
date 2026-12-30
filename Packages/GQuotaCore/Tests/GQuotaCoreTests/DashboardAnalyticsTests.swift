import XCTest
import SQLite3
@testable import GQuotaCore
@testable import GQuotaUI

final class DashboardAnalyticsTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GQuotaAnalyticsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(atPath: dir.path)
        }
        return dir
    }

    // MARK: - TokenCostEstimator

    func testTokenCostEstimatorFourCategoriesAndUnknownModel() {
        let fixedDate = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!
        let builtIn = PricingCatalogService.builtInCatalog

        // Gemini 2.5 Pro (<= 200K prompt tokens): In $1.25, Out $10.00, CacheRead $0.125 per 1M
        let gemShort = TokenCostEstimator.estimate(
            modelName: "gemini-2.5-pro",
            inputTokens: 100_000,
            outputTokens: 50_000,
            thinkingTokens: 50_000,
            cacheReadTokens: 80_000,
            cacheWriteTokens: 0,
            date: fixedDate,
            catalog: builtIn
        )
        XCTAssertTrue(gemShort.isPriced)
        XCTAssertEqual(gemShort.unpricedTokens, 0)
        // 0.1*1.25 + 0.1*10.00 + 0.08*0.125 = 0.125 + 1.0 + 0.01 = 1.135
        XCTAssertEqual(gemShort.estimatedCostUSD, 1.135, accuracy: 1e-6)

        // Claude Sonnet 5.5: In $2.00, Out $10.00, CacheRead $0.10 per 1M
        let claude = TokenCostEstimator.estimate(
            modelName: "Claude Sonnet 5.5 (Low)",
            inputTokens: 500_000,
            outputTokens: 200_000,
            thinkingTokens: 0,
            cacheReadTokens: 1_000_000,
            cacheWriteTokens: 0,
            date: fixedDate,
            catalog: builtIn
        )
        XCTAssertTrue(claude.isPriced)
        // 1.0 + 2.0 + 0.1 = 3.1
        XCTAssertEqual(claude.estimatedCostUSD, 3.1, accuracy: 1e-6)

        // Gemini 4 Hydrogen: In $1.50, Out $7.50, CacheRead $0.075 per 1M
        let agyHydrogen = TokenCostEstimator.estimate(
            modelName: "Gemini 4 Hydrogen (High)",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            thinkingTokens: 0,
            cacheReadTokens: 0,
            cacheWriteTokens: 0,
            date: fixedDate,
            catalog: builtIn
        )
        XCTAssertTrue(agyHydrogen.isPriced)
        XCTAssertEqual(agyHydrogen.estimatedCostUSD, 9.0, accuracy: 1e-6)

        // Unrecognized model must NOT fabricate prices and must preserve unpricedTokens
        let unknown = TokenCostEstimator.estimate(
            modelName: "custom-local-llama-70b",
            inputTokens: 120_000,
            outputTokens: 30_000,
            thinkingTokens: 5_000,
            cacheReadTokens: 45_000,
            cacheWriteTokens: 0,
            date: fixedDate,
            catalog: builtIn
        )
        XCTAssertFalse(unknown.isPriced)
        XCTAssertEqual(unknown.estimatedCostUSD, 0, accuracy: 1e-9)
        XCTAssertEqual(unknown.unpricedTokens, 200_000)
        XCTAssertNil(unknown.matchedRate)
    }

    func testOfficialPricingRatesDateEffectivityTiersAndAliases() {
        let builtIn = PricingCatalogService.builtInCatalog

        // 1. gemini-3.8-flash effective date transition (<= 2026-12-31 vs >= 2027-01-01)
        let flash2026 = TokenCostEstimator.estimate(
            modelName: "MODEL_PLACEHOLDER_M318",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            dateString: "2026-12-31",
            catalog: builtIn
        )
        XCTAssertTrue(flash2026.isPriced)
        XCTAssertEqual(flash2026.estimatedCostUSD, 0.75 + 3.75 + 0.075, accuracy: 1e-6)

        let flash2027 = TokenCostEstimator.estimate(
            modelName: "flash-n",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            dateString: "2027-01-01",
            catalog: builtIn
        )
        XCTAssertEqual(flash2027.estimatedCostUSD, 1.50 + 7.50 + 0.15, accuracy: 1e-6)

        // 2. gemini-4-carbon & gemini-4-argon effective date transition (<= 2026-11-30 vs >= 2026-12-01)
        let carbonNov = TokenCostEstimator.estimate(
            modelName: "MODEL_PLACEHOLDER_M427",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            dateString: "2026-11-30",
            catalog: builtIn
        )
        XCTAssertEqual(carbonNov.estimatedCostUSD, 2.00 + 10.00 + 0.10, accuracy: 1e-6)

        let carbonDec = TokenCostEstimator.estimate(
            modelName: "m670",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            dateString: "2026-12-01",
            catalog: builtIn
        )
        XCTAssertEqual(carbonDec.estimatedCostUSD, 4.00 + 20.00 + 0.20, accuracy: 1e-6)

        let argonNov = TokenCostEstimator.estimate(
            modelName: "gemini-pro-orchestrator-g1-pro",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            dateString: "2026-11-30",
            catalog: builtIn
        )
        XCTAssertEqual(argonNov.estimatedCostUSD, 12.10, accuracy: 1e-6)

        let argonDec = TokenCostEstimator.estimate(
            modelName: "MODEL_PLACEHOLDER_M681",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            dateString: "2026-12-01",
            catalog: builtIn
        )
        XCTAssertEqual(argonDec.estimatedCostUSD, 24.20, accuracy: 1e-6)

        // Unknown orchestrator suffix must stay unpriced
        XCTAssertNil(TokenCostEstimator.normalizeModelKey("gemini-pro-orchestrator-unknown-v9"))

        // 3. Long context > 200,000 prompt tokens tier for gemini-3.1-pro-preview & gemini-2.5-pro
        let pro31Short = TokenCostEstimator.rate(for: "gemini-3.1-pro-preview", promptTokens: 200_000, catalog: builtIn)
        XCTAssertEqual(pro31Short?.inputPerMillionUSD, 2.00)
        XCTAssertEqual(pro31Short?.outputPerMillionUSD, 12.00)
        XCTAssertEqual(pro31Short?.cacheReadPerMillionUSD, 0.20)

        let pro31Long = TokenCostEstimator.rate(for: "gemini-3.1-pro-preview", promptTokens: 200_001, catalog: builtIn)
        XCTAssertEqual(pro31Long?.inputPerMillionUSD, 4.00)
        XCTAssertEqual(pro31Long?.outputPerMillionUSD, 18.00)
        XCTAssertEqual(pro31Long?.cacheReadPerMillionUSD, 0.40)

        let pro25Long = TokenCostEstimator.rate(for: "gemini-2.5-pro", promptTokens: 250_000, catalog: builtIn)
        XCTAssertEqual(pro25Long?.inputPerMillionUSD, 2.50)
        XCTAssertEqual(pro25Long?.outputPerMillionUSD, 15.00)
        XCTAssertEqual(pro25Long?.cacheReadPerMillionUSD, 0.25)

        // 4. Placeholder aliases across remaining models
        XCTAssertEqual(TokenCostEstimator.normalizeModelKey("MODEL_PLACEHOLDER_M525"), "gemini-4-hydrogen")
        XCTAssertEqual(TokenCostEstimator.normalizeModelKey("gemini-flash-worker-agy"), "gemini-4-hydrogen")
        XCTAssertEqual(TokenCostEstimator.normalizeModelKey("placeholder-m532"), "gemini-4-neon")
        XCTAssertEqual(TokenCostEstimator.rate(for: "m537", catalog: builtIn)?.inputPerMillionUSD, 3.00)
        XCTAssertEqual(TokenCostEstimator.rate(for: "m198", catalog: builtIn)?.cacheReadPerMillionUSD, 0.03)
        XCTAssertEqual(TokenCostEstimator.rate(for: "MODEL_PLACEHOLDER_M400", catalog: builtIn)?.outputPerMillionUSD, 20.00)
        XCTAssertEqual(TokenCostEstimator.rate(for: "opus-5.5", catalog: builtIn)?.inputPerMillionUSD, 4.00)
        XCTAssertEqual(TokenCostEstimator.rate(for: "m405", catalog: builtIn)?.inputPerMillionUSD, 2.00)
    }

    func testPricingCatalogServiceRemoteHotUpdateAndFallback() throws {
        let dir = try makeTempDir()
        let cacheURL = dir.appendingPathComponent("pricing_cache.json")
        let service = PricingCatalogService(cacheFileURL: cacheURL, remoteURLProvider: { nil })

        XCTAssertEqual(service.status.source, .builtIn)
        XCTAssertEqual(service.status.version, PricingCatalogService.builtInVersion)

        // Apply remote JSON override
        let remoteJSON = """
        {
          "version": "2026-12-20",
          "models": {
            "gemini-4-hydrogen": [
              {
                "inputPerMillionUSD": 1.20,
                "outputPerMillionUSD": 6.00,
                "cacheReadPerMillionUSD": 0.06
              }
            ]
          },
          "aliases": {
            "custom-hydrogen-alias": "gemini-4-hydrogen"
          }
        }
        """.data(using: .utf8)!

        let updatedStatus = try service.applyCatalogData(
            remoteJSON,
            remoteURLString: "https://example.com/pricing.json",
            now: ISO8601DateFormatter().date(from: "2026-12-13T10:00:00Z")!
        )
        XCTAssertEqual(updatedStatus.source, .remoteCached)
        XCTAssertEqual(updatedStatus.version, "2026-12-20")
        XCTAssertNotNil(updatedStatus.lastUpdatedAt)

        // Reloading from persisted disk cache picks up remote override
        let reloadedService = PricingCatalogService(cacheFileURL: cacheURL, remoteURLProvider: { nil })
        XCTAssertEqual(reloadedService.status.source, .remoteCached)
        XCTAssertEqual(reloadedService.status.version, "2026-12-20")

        let overrideRate = TokenCostEstimator.rate(
            for: "custom-hydrogen-alias",
            catalog: reloadedService.currentCatalog
        )
        XCTAssertEqual(overrideRate?.inputPerMillionUSD, 1.20)
        XCTAssertEqual(overrideRate?.outputPerMillionUSD, 6.00)

        // Invalid payload must throw and preserve existing valid catalog
        XCTAssertThrowsError(try reloadedService.applyCatalogData(Data("{\"bad\":true}".utf8)))
        XCTAssertEqual(reloadedService.status.version, "2026-12-20")

        // Reset falls back cleanly to built-in official table
        reloadedService.resetToBuiltIn()
        XCTAssertEqual(reloadedService.status.source, .builtIn)
        XCTAssertEqual(reloadedService.status.version, PricingCatalogService.builtInVersion)
    }

    func testGeminiHeliumRelaxedNormalizationAndRemoteFeedParsing() throws {
        // 1. Built-in gemini-helium & effort suffix match
        let heliumRate = try XCTUnwrap(TokenCostEstimator.rate(for: "gemini-helium-high", catalog: PricingCatalogService.builtInCatalog))
        XCTAssertEqual(heliumRate.canonicalName, "Gemini Helium")
        XCTAssertEqual(heliumRate.inputPerMillionUSD, 1.50, accuracy: 1e-6)
        XCTAssertEqual(heliumRate.outputPerMillionUSD, 7.50, accuracy: 1e-6)
        XCTAssertEqual(heliumRate.cacheReadPerMillionUSD, 0.075, accuracy: 1e-6)

        // 2. Relaxed normalization matches dynamic remote catalog keys (suffix stripping + dot/hyphen variants)
        let dynamicCatalog = PricingCatalogPayload(
            version: "2026-12-19",
            models: [
                "gemini-9-xenon": [
                    PricingTierRule(
                        inputPerMillionUSD: 1.80,
                        outputPerMillionUSD: 9.00,
                        cacheReadPerMillionUSD: 0.09
                    )
                ],
                "future-model-6.5": [
                    PricingTierRule(
                        inputPerMillionUSD: 2.50,
                        outputPerMillionUSD: 12.50,
                        cacheReadPerMillionUSD: 0.25
                    )
                ]
            ]
        )
        let xenonRate = try XCTUnwrap(TokenCostEstimator.rate(for: "google/gemini-9-xenon-high", catalog: dynamicCatalog))
        XCTAssertEqual(xenonRate.inputPerMillionUSD, 1.80, accuracy: 1e-6)

        let dotVariantRate = try XCTUnwrap(TokenCostEstimator.rate(for: "future-model-6-5 (Medium)", catalog: dynamicCatalog))
        XCTAssertEqual(dotVariantRate.outputPerMillionUSD, 12.50, accuracy: 1e-6)

        // Truly unknown model not present in catalog must still stay unpriced
        XCTAssertNil(TokenCostEstimator.rate(for: "gemini-pro-orchestrator-unknown-v9", catalog: dynamicCatalog))

        // 3. LiteLLM parser: priority, above-200k tiering, skipping non-chat/free/ft:/embedding
        let litellmJSON = """
        {
          "sample_spec": { "input_cost_per_token": 0.000001, "output_cost_per_token": 0.000002 },
          "ft:gpt-4o": { "input_cost_per_token": 0.000005, "output_cost_per_token": 0.000010, "mode": "chat" },
          "text-embedding-3-large": { "input_cost_per_token": 0.000001, "output_cost_per_token": 0.0, "mode": "embedding" },
          "vertex_ai/gemini-9-xenon": {
            "input_cost_per_token": 0.000009,
            "output_cost_per_token": 0.000045,
            "mode": "chat"
          },
          "gemini/gemini-9-xenon": {
            "input_cost_per_token": 0.000002,
            "output_cost_per_token": 0.000010,
            "cache_read_input_token_cost": 0.0000001,
            "input_cost_per_token_above_200k_tokens": 0.000004,
            "output_cost_per_token_above_200k_tokens": 0.000020,
            "cache_read_input_token_cost_above_200k_tokens": 0.0000002,
            "mode": "chat"
          }
        }
        """.data(using: .utf8)!

        let litellmModels = try PricingCatalogService.parseLiteLLMPrices(litellmJSON)
        XCTAssertNil(litellmModels["sample_spec"])
        XCTAssertNil(litellmModels["ft:gpt-4o"])
        XCTAssertNil(litellmModels["text-embedding-3-large"])

        let xenonRules = try XCTUnwrap(litellmModels["gemini-9-xenon"])
        XCTAssertEqual(xenonRules.count, 2)
        // Higher-priority gemini/ prefix beats vertex_ai/
        XCTAssertEqual(xenonRules[0].inputPerMillionUSD, 2.00, accuracy: 1e-6)
        XCTAssertEqual(xenonRules[0].cacheReadPerMillionUSD, 0.10, accuracy: 1e-6)
        XCTAssertEqual(xenonRules[1].minPromptTokens, 200_001)
        XCTAssertEqual(xenonRules[1].inputPerMillionUSD, 4.00, accuracy: 1e-6)

        // 4. OpenRouter parser + merge (LiteLLM wins on overlap, OpenRouter fills missing models)
        let openRouterJSON = """
        {
          "data": [
            {
              "id": "google/gemini-9-xenon",
              "pricing": { "prompt": "0.000008", "completion": "0.000040" }
            },
            {
              "id": "google/gemini-10-krypton",
              "pricing": { "prompt": "0.000003", "completion": "0.000015", "input_cache_read": "0.00000015" }
            },
            {
              "id": "meta/llama-free:free",
              "pricing": { "prompt": "0", "completion": "0" }
            }
          ]
        }
        """.data(using: .utf8)!

        let openRouterModels = try PricingCatalogService.parseOpenRouterModels(openRouterJSON)
        XCTAssertEqual(openRouterModels.count, 2)

        let merged = PricingCatalogService.mergeRemotePricingModels(litellm: litellmModels, openRouter: openRouterModels)
        XCTAssertEqual(merged["gemini-9-xenon"]?.first?.inputPerMillionUSD, 2.00) // LiteLLM wins
        XCTAssertEqual(merged["gemini-10-krypton"]?.first?.inputPerMillionUSD, 3.00) // OpenRouter fills gap
        XCTAssertEqual(merged["gemini-10-krypton"]?.first?.cacheReadPerMillionUSD, 0.15)
    }

    // MARK: - QuotaResetDetector

    func testQuotaResetDetectorScheduledVsUnexpectedBoundaries() {
        let base = ISO8601DateFormatter().date(from: "2026-12-12T10:00:00Z")!
        let expected5HReset = base.addingTimeInterval(2 * 3600) // 12:00:00Z
        let expectedWeekReset = base.addingTimeInterval(3 * 86_400)

        let prev = QuotaHistorySample(
            timestamp: base,
            geminiFiveHourRemaining: 0.40,
            geminiWeeklyRemaining: 0.50,
            geminiFiveHourResetAt: expected5HReset,
            geminiWeeklyResetAt: expectedWeekReset,
            antigravityFiveHourRemaining: 0.30,
            antigravityWeeklyRemaining: 0.80,
            antigravityFiveHourResetAt: expected5HReset,
            antigravityWeeklyResetAt: expectedWeekReset
        )

        // 1. Small jump (< +15%) does not trigger reset
        let smallBump = QuotaHistorySample(
            timestamp: base.addingTimeInterval(600),
            geminiFiveHourRemaining: 0.52,
            geminiWeeklyRemaining: 0.50,
            antigravityFiveHourRemaining: 0.30,
            antigravityWeeklyRemaining: 0.80
        )
        XCTAssertTrue(QuotaResetDetector.detectResets(previous: prev, current: smallBump).isEmpty)

        // 2. Jump >= +15% at expectedResetAt - 10m (exact tolerance boundary) -> .scheduled
        let atMinus10m = QuotaHistorySample(
            timestamp: expected5HReset.addingTimeInterval(-10 * 60),
            geminiFiveHourRemaining: 1.0,
            geminiWeeklyRemaining: 0.50,
            antigravityFiveHourRemaining: 0.30,
            antigravityWeeklyRemaining: 0.80
        )
        let scheduledEvents = QuotaResetDetector.detectResets(previous: prev, current: atMinus10m)
        XCTAssertEqual(scheduledEvents.count, 1)
        XCTAssertEqual(scheduledEvents.first?.service, .gemini)
        XCTAssertEqual(scheduledEvents.first?.window, .fiveHour)
        XCTAssertEqual(scheduledEvents.first?.kind, .scheduled)

        // 3. Jump >= +15% at expectedResetAt - 10m01s -> .unexpected early refill
        let atMinus10m01s = QuotaHistorySample(
            timestamp: expected5HReset.addingTimeInterval(-10 * 60 - 1),
            geminiFiveHourRemaining: 0.40,
            geminiWeeklyRemaining: 0.50,
            antigravityFiveHourRemaining: 0.98,
            antigravityWeeklyRemaining: 0.80
        )
        let unexpectedEvents = QuotaResetDetector.detectResets(previous: prev, current: atMinus10m01s)
        XCTAssertEqual(unexpectedEvents.count, 1)
        XCTAssertEqual(unexpectedEvents.first?.service, .antigravity)
        XCTAssertEqual(unexpectedEvents.first?.window, .fiveHour)
        XCTAssertEqual(unexpectedEvents.first?.kind, .unexpected)
    }

    func testQuotaResetDetectorFalsePositiveGuardsAndSummarySelection() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = ISO8601DateFormatter().date(from: "2026-12-12T10:00:00Z")!

        // 1. Missing expectedResetAt must NEVER classify as .unexpected
        let prevMissingResetAt = QuotaHistorySample(
            timestamp: base,
            geminiFiveHourRemaining: 0.20,
            geminiWeeklyRemaining: 0.80,
            geminiFiveHourResetAt: nil,
            geminiWeeklyResetAt: nil,
            antigravityFiveHourRemaining: 0.50,
            antigravityWeeklyRemaining: 0.80
        )
        let currAfterMissing = QuotaHistorySample(
            timestamp: base.addingTimeInterval(300),
            geminiFiveHourRemaining: 1.0,
            geminiWeeklyRemaining: 0.80,
            antigravityFiveHourRemaining: 0.50,
            antigravityWeeklyRemaining: 0.80
        )
        let missingResetEvents = QuotaResetDetector.detectResets(previous: prevMissingResetAt, current: currAfterMissing)
        XCTAssertEqual(missingResetEvents.count, 1)
        XCTAssertEqual(missingResetEvents.first?.kind, .scheduled)

        // 2. Long sampling gap crossing >= 5H cycle must NEVER classify as .unexpected
        let prevWithFarExpected = QuotaHistorySample(
            timestamp: base,
            geminiFiveHourRemaining: 0.25,
            geminiWeeklyRemaining: 0.80,
            geminiFiveHourResetAt: base.addingTimeInterval(8 * 3600),
            antigravityFiveHourRemaining: 0.50,
            antigravityWeeklyRemaining: 0.80
        )
        let currAfterLongGap = QuotaHistorySample(
            timestamp: base.addingTimeInterval(6 * 3600),
            geminiFiveHourRemaining: 1.0,
            geminiWeeklyRemaining: 0.80,
            antigravityFiveHourRemaining: 0.50,
            antigravityWeeklyRemaining: 0.80
        )
        let longGapEvents = QuotaResetDetector.detectResets(previous: prevWithFarExpected, current: currAfterLongGap)
        XCTAssertEqual(longGapEvents.count, 1)
        XCTAssertEqual(longGapEvents.first?.kind, .scheduled)

        // 3. Source mode switch (.localCache -> .accountSession) must NEVER classify as .unexpected
        let prevLocalCache = QuotaHistorySample(
            timestamp: base,
            geminiFiveHourRemaining: 0.30,
            geminiWeeklyRemaining: 0.60,
            geminiFiveHourResetAt: base.addingTimeInterval(3 * 3600),
            geminiDataSource: .localCache,
            antigravityFiveHourRemaining: 0.50,
            antigravityWeeklyRemaining: 0.80,
            antigravityDataSource: .accountSession
        )
        let currAccountSession = QuotaHistorySample(
            timestamp: base.addingTimeInterval(600),
            geminiFiveHourRemaining: 0.95,
            geminiWeeklyRemaining: 0.60,
            geminiDataSource: .accountSession,
            antigravityFiveHourRemaining: 0.50,
            antigravityWeeklyRemaining: 0.80,
            antigravityDataSource: .accountSession
        )
        let switchEvents = QuotaResetDetector.detectResets(previous: prevLocalCache, current: currAccountSession)
        XCTAssertEqual(switchEvents.count, 1)
        XCTAssertEqual(switchEvents.first?.kind, .scheduled)

        // 4. preferredSummaryEvent prioritizes Weekly reset over newer 5H reset, and formats MM/dd HH:mm
        let weeklyReset = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: ISO8601DateFormatter().date(from: "2026-12-10T20:00:00Z")!,
            previousRemainingRatio: 0.15,
            newRemainingRatio: 1.0,
            kind: .scheduled
        )
        let newer5HScheduled = QuotaResetEvent(
            service: .antigravity,
            window: .fiveHour,
            detectedAt: ISO8601DateFormatter().date(from: "2026-12-12T10:00:00Z")!,
            previousRemainingRatio: 0.10,
            newRemainingRatio: 1.0,
            kind: .scheduled
        )
        let preferred = QuotaResetDetector.preferredSummaryEvent(from: [newer5HScheduled, weeklyReset])
        XCTAssertEqual(preferred?.id, weeklyReset.id)
        XCTAssertEqual(QuotaResetDetector.formatSummaryTimestamp(weeklyReset.detectedAt, calendar: cal), "12/10 20:00")

        // 5. Independent latest weekly reset lookup for Gemini and Antigravity
        let olderGeminiWeekly = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: ISO8601DateFormatter().date(from: "2026-12-03T18:00:00Z")!,
            previousRemainingRatio: 0.25,
            newRemainingRatio: 1.0,
            kind: .scheduled
        )
        let agyWeekly = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: ISO8601DateFormatter().date(from: "2026-12-11T08:30:00Z")!,
            previousRemainingRatio: 0.12,
            newRemainingRatio: 1.0,
            kind: .unexpected
        )
        let newerAgy5HUnexpected = QuotaResetEvent(
            service: .antigravity,
            window: .fiveHour,
            detectedAt: ISO8601DateFormatter().date(from: "2026-12-12T11:00:00Z")!,
            previousRemainingRatio: 0.20,
            newRemainingRatio: 1.0,
            kind: .unexpected
        )

        // Both present (picks latest scheduled weekly per service, ignores 5H and mid-cycle unexpected refills)
        let bothWeekly = QuotaResetDetector.latestWeeklyResetEvents(
            from: [olderGeminiWeekly, weeklyReset, agyWeekly, newer5HScheduled, newerAgy5HUnexpected]
        )
        XCTAssertEqual(bothWeekly.gemini?.id, weeklyReset.id)
        XCTAssertNil(bothWeekly.antigravity)
        XCTAssertEqual(
            QuotaResetDetector.latestWeeklyResetEvent(for: .gemini, from: [olderGeminiWeekly, weeklyReset])?.id,
            weeklyReset.id
        )

        // Single service present (Gemini only; Antigravity only has 5H)
        let geminiOnly = QuotaResetDetector.latestWeeklyResetEvents(
            from: [weeklyReset, newer5HScheduled, newerAgy5HUnexpected]
        )
        XCTAssertEqual(geminiOnly.gemini?.id, weeklyReset.id)
        XCTAssertNil(geminiOnly.antigravity)

        // Neither has weekly reset (only 5H events or empty)
        let fiveHourOnly = QuotaResetDetector.latestWeeklyResetEvents(
            from: [newer5HScheduled, newerAgy5HUnexpected]
        )
        XCTAssertNil(fiveHourOnly.gemini)
        XCTAssertNil(fiveHourOnly.antigravity)
        let emptyWeekly = QuotaResetDetector.latestWeeklyResetEvents(from: [])
        XCTAssertNil(emptyWeekly.gemini)
        XCTAssertNil(emptyWeekly.antigravity)
    }

    func testQuotaResetDetectorInferredWeeklyFallbackAndTimelineResolution() {
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!
        let geminiWeeklyResetAt = now.addingTimeInterval(3 * 86_400 + 6 * 3600) // +3d 6h
        let agyWeeklyResetAt = now.addingTimeInterval(5 * 86_400 + 2 * 3600)    // +5d 2h

        let expectedGeminiInferred = geminiWeeklyResetAt.addingTimeInterval(-QuotaWindow.weeklyDuration)
        let expectedAgyInferred = agyWeeklyResetAt.addingTimeInterval(-QuotaWindow.weeklyDuration)

        let healthyGemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.75, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.62, resetAt: geminiWeeklyResetAt, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let healthyAgy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.45, resetAt: now.addingTimeInterval(7200), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.84, resetAt: agyWeeklyResetAt, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let healthyBundle = QuotaSnapshotBundle(
            gemini: healthyGemini,
            antigravity: healthyAgy,
            isSignedIn: true,
            updatedAt: now
        )

        // Matches WeeklyQuotaBurndownCalculator cycleStart
        let burndownGemini = WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: healthyGemini,
            quotaSamples: [],
            resetEvents: [],
            referenceDate: now
        )
        XCTAssertEqual(
            QuotaResetDetector.inferredPreviousWeeklyResetAt(for: healthyGemini, referenceDate: now),
            burndownGemini?.cycleStart
        )

        // 1. No recorded events + healthy cloud snapshots -> both Dashboard & Timeline fall back to inferred weekly reset and sort newest-first
        let emptyResetsLatest = QuotaResetDetector.resolvedLatestWeeklyResets(
            from: [],
            bundle: healthyBundle,
            referenceDate: now
        )
        XCTAssertEqual(emptyResetsLatest.gemini, .inferred(service: .gemini, resetAt: expectedGeminiInferred))
        XCTAssertEqual(emptyResetsLatest.antigravity, .inferred(service: .antigravity, resetAt: expectedAgyInferred))

        let emptyResetsTimeline = QuotaResetDetector.resolvedTimelineEntries(
            from: [],
            bundle: healthyBundle,
            referenceDate: now
        )
        XCTAssertEqual(emptyResetsTimeline.count, 2)
        // Antigravity inferred (-1d 22h) is newer than Gemini inferred (-3d 18h)
        XCTAssertEqual(emptyResetsTimeline[0], .inferredWeekly(service: .antigravity, resetAt: expectedAgyInferred))
        XCTAssertEqual(emptyResetsTimeline[1], .inferredWeekly(service: .gemini, resetAt: expectedGeminiInferred))

        // 2. Single service has recorded .weekly event, other service does not -> recorded service shows recorded without duplicate inferred, other shows inferred
        let recordedGeminiWeekly = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: now.addingTimeInterval(-2 * 86_400),
            previousRemainingRatio: 0.20,
            newRemainingRatio: 1.0,
            expectedResetAt: now.addingTimeInterval(-2 * 86_400),
            kind: .scheduled
        )
        let mixedLatest = QuotaResetDetector.resolvedLatestWeeklyResets(
            from: [recordedGeminiWeekly],
            bundle: healthyBundle,
            referenceDate: now
        )
        XCTAssertEqual(mixedLatest.gemini, .recorded(recordedGeminiWeekly))
        XCTAssertEqual(mixedLatest.antigravity, .inferred(service: .antigravity, resetAt: expectedAgyInferred))

        let mixedTimeline = QuotaResetDetector.resolvedTimelineEntries(
            from: [recordedGeminiWeekly],
            bundle: healthyBundle,
            referenceDate: now
        )
        XCTAssertEqual(mixedTimeline.count, 2)
        XCTAssertEqual(mixedTimeline[0], .inferredWeekly(service: .antigravity, resetAt: expectedAgyInferred))
        XCTAssertEqual(mixedTimeline[1], .recorded(recordedGeminiWeekly))

        // 3. Only 5H recorded event and no weekly recorded event -> excludes 5H event from timeline and adds inferred weekly
        let recordedAgy5H = QuotaResetEvent(
            service: .antigravity,
            window: .fiveHour,
            detectedAt: now.addingTimeInterval(-3 * 3600),
            previousRemainingRatio: 0.15,
            newRemainingRatio: 1.0,
            expectedResetAt: now.addingTimeInterval(-3 * 3600),
            kind: .scheduled
        )
        let fiveHourOnlyLatest = QuotaResetDetector.resolvedLatestWeeklyResets(
            from: [recordedAgy5H],
            bundle: healthyBundle,
            referenceDate: now
        )
        XCTAssertEqual(fiveHourOnlyLatest.gemini, .inferred(service: .gemini, resetAt: expectedGeminiInferred))
        XCTAssertEqual(fiveHourOnlyLatest.antigravity, .inferred(service: .antigravity, resetAt: expectedAgyInferred))

        let fiveHourOnlyTimeline = QuotaResetDetector.resolvedTimelineEntries(
            from: [recordedAgy5H],
            bundle: healthyBundle,
            referenceDate: now
        )
        XCTAssertEqual(fiveHourOnlyTimeline.count, 2)
        XCTAssertEqual(fiveHourOnlyTimeline[0], .inferredWeekly(service: .antigravity, resetAt: expectedAgyInferred))
        XCTAssertEqual(fiveHourOnlyTimeline[1], .inferredWeekly(service: .gemini, resetAt: expectedGeminiInferred))
        XCTAssertTrue(fiveHourOnlyTimeline.allSatisfy { $0.window == .weekly })

        // 4. .authRequired, .parseError, or resetAt <= referenceDate -> returns nil and keeps "no record"
        let unauthSnapshot = QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: "Mac")
        let parseErrSnapshot = QuotaSnapshot.parseError(service: .antigravity, now: now, device: "Mac")
        let expiredResetSnapshot = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.5, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.5, resetAt: now, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let staleFutureSnapshot = healthyAgy.withDataSource(.stale)

        XCTAssertNil(QuotaResetDetector.inferredPreviousWeeklyResetAt(for: unauthSnapshot, referenceDate: now))
        XCTAssertNil(QuotaResetDetector.inferredPreviousWeeklyResetAt(for: parseErrSnapshot, referenceDate: now))
        XCTAssertNil(QuotaResetDetector.inferredPreviousWeeklyResetAt(for: expiredResetSnapshot, referenceDate: now))
        XCTAssertEqual(
            QuotaResetDetector.inferredPreviousWeeklyResetAt(for: staleFutureSnapshot, referenceDate: now),
            expectedAgyInferred
        )

        let degradedBundle = QuotaSnapshotBundle(
            gemini: unauthSnapshot,
            antigravity: parseErrSnapshot,
            isSignedIn: false,
            updatedAt: now
        )
        let degradedLatest = QuotaResetDetector.resolvedLatestWeeklyResets(
            from: [],
            bundle: degradedBundle,
            referenceDate: now
        )
        XCTAssertNil(degradedLatest.gemini)
        XCTAssertNil(degradedLatest.antigravity)
        XCTAssertTrue(
            QuotaResetDetector.resolvedTimelineEntries(
                from: [],
                bundle: degradedBundle,
                referenceDate: now
            ).isEmpty
        )
    }

    // MARK: - UsageHistoryStore

    func testUsageHistoryStoreThrottlingRetentionAndAggregations() throws {
        let dir = try makeTempDir()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!

        let store = UsageHistoryStore(baseDirectoryURL: dir, retentionDays: 180)

        // 1. Sample throttling: initial writes, <5m & <1% skipped, >=1% writes, >=5m writes
        let s1 = QuotaHistorySample(
            timestamp: now.addingTimeInterval(-600),
            geminiFiveHourRemaining: 0.80,
            geminiWeeklyRemaining: 0.70,
            antigravityFiveHourRemaining: 0.60,
            antigravityWeeklyRemaining: 0.90
        )
        XCTAssertTrue(try store.recordQuotaSample(s1, calendar: cal))

        let s2Noisy = QuotaHistorySample(
            timestamp: now.addingTimeInterval(-540), // +60s (< 5 min)
            geminiFiveHourRemaining: 0.795, // 0.5% delta (< 1%)
            geminiWeeklyRemaining: 0.70,
            antigravityFiveHourRemaining: 0.60,
            antigravityWeeklyRemaining: 0.90
        )
        XCTAssertFalse(try store.recordQuotaSample(s2Noisy, calendar: cal))

        let s3Delta = QuotaHistorySample(
            timestamp: now.addingTimeInterval(-480), // +120s (< 5 min)
            geminiFiveHourRemaining: 0.75, // 5% delta (>= 1%)
            geminiWeeklyRemaining: 0.70,
            antigravityFiveHourRemaining: 0.60,
            antigravityWeeklyRemaining: 0.90
        )
        XCTAssertTrue(try store.recordQuotaSample(s3Delta, calendar: cal))

        let s4Time = QuotaHistorySample(
            timestamp: now.addingTimeInterval(-100), // +380s (>= 5 min)
            geminiFiveHourRemaining: 0.75,
            geminiWeeklyRemaining: 0.70,
            antigravityFiveHourRemaining: 0.60,
            antigravityWeeklyRemaining: 0.90
        )
        XCTAssertTrue(try store.recordQuotaSample(s4Time, calendar: cal))
        XCTAssertEqual(store.quotaSamples(in: .sevenDays, referenceDate: now, calendar: cal).count, 3)

        // 2. Sessions, 180-day pruning, and multi-dimensional queries
        let oldSession = SessionTokenRecord(
            sessionId: "old-200d",
            startedAt: now.addingTimeInterval(-200 * 86_400),
            endedAt: now.addingTimeInterval(-200 * 86_400 + 300),
            projectName: "OldProj",
            modelName: "gemini-2.5-pro",
            inputTokens: 100_000,
            outputTokens: 50_000,
            estimatedCostUSD: 0.625
        )
        let recentA = SessionTokenRecord(
            sessionId: "sess-a",
            startedAt: now.addingTimeInterval(-2 * 86_400),
            endedAt: now.addingTimeInterval(-2 * 86_400 + 120),
            projectName: "GQuota",
            modelName: "gemini-2.5-pro",
            inputTokens: 1_000_000,
            outputTokens: 100_000,
            cacheReadTokens: 2_000_000,
            estimatedCostUSD: 2.875
        )
        let recentB = SessionTokenRecord(
            sessionId: "sess-b",
            startedAt: now.addingTimeInterval(-20 * 86_400),
            endedAt: now.addingTimeInterval(-20 * 86_400 + 240),
            projectName: "Alpha",
            modelName: "Claude Sonnet",
            inputTokens: 500_000,
            outputTokens: 100_000,
            cacheReadTokens: 500_000,
            estimatedCostUSD: 3.15
        )

        try store.saveSessions([oldSession, recentA, recentB], referenceDate: now, calendar: cal)

        let allStored = store.sessions(in: .all, referenceDate: now, calendar: cal)
        XCTAssertEqual(allStored.count, 2, "Records older than 180 days must be pruned")
        XCTAssertFalse(allStored.contains { $0.sessionId == "old-200d" })

        let sevenDaySessions = store.sessions(in: .sevenDays, referenceDate: now, calendar: cal)
        XCTAssertEqual(sevenDaySessions.map(\.sessionId), ["sess-a"])

        let thirtyDayModels = store.modelSummaries(in: .thirtyDays, referenceDate: now, calendar: cal)
        XCTAssertEqual(thirtyDayModels.count, 2)
        XCTAssertEqual(thirtyDayModels.first?.modelName, "Claude Sonnet")

        let thirtyDayProjects = store.projectSummaries(in: .thirtyDays, referenceDate: now, calendar: cal)
        XCTAssertEqual(thirtyDayProjects.count, 2)

        let efficiency = store.efficiencyMetrics(in: .thirtyDays, referenceDate: now, calendar: cal)
        XCTAssertEqual(efficiency.activeDaysCount, 2)
        XCTAssertEqual(efficiency.totalSessionsCount, 2)
        XCTAssertEqual(efficiency.totalEstimatedCostUSD, 6.025, accuracy: 1e-6)
        XCTAssertGreaterThan(efficiency.cacheHitRate, 0.5)

        let monthly = store.monthlyBuckets(referenceDate: now, calendar: cal)
        XCTAssertFalse(monthly.isEmpty)

        // 3. Clear removes all files
        try store.clearAll()
        XCTAssertTrue(store.sessions(in: .all, referenceDate: now, calendar: cal).isEmpty)
        XCTAssertNil(store.latestQuotaSample())
    }

    func testUsageHistoryStoreSnapshotConsistencyAndCrossMidnightSessionBoundary() throws {
        let dir = try makeTempDir()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!

        let store = UsageHistoryStore(baseDirectoryURL: dir, retentionDays: 180)

        // 7-day range starts at 2026-12-06T00:00:00Z.
        // Session started on 2026-12-05T23:50:00Z and ended on 2026-12-06T00:15:00Z.
        let crossMidnight = SessionTokenRecord(
            sessionId: "cross-midnight",
            startedAt: ISO8601DateFormatter().date(from: "2026-12-05T23:50:00Z")!,
            endedAt: ISO8601DateFormatter().date(from: "2026-12-06T00:15:00Z")!,
            projectName: "GQuota",
            modelName: "gemini-2.5-pro",
            inputTokens: 100_000,
            outputTokens: 20_000,
            estimatedCostUSD: 0.325
        )
        let recent = SessionTokenRecord(
            sessionId: "recent-12",
            startedAt: ISO8601DateFormatter().date(from: "2026-12-12T09:00:00Z")!,
            endedAt: ISO8601DateFormatter().date(from: "2026-12-12T09:20:00Z")!,
            projectName: "GQuota",
            modelName: "Claude Sonnet",
            inputTokens: 200_000,
            outputTokens: 40_000,
            estimatedCostUSD: 1.2
        )
        try store.saveSessions([crossMidnight, recent], referenceDate: now, calendar: cal)

        let sample = QuotaHistorySample(
            timestamp: now.addingTimeInterval(-300),
            geminiFiveHourRemaining: 0.72,
            geminiWeeklyRemaining: 0.88,
            antigravityFiveHourRemaining: 0.55,
            antigravityWeeklyRemaining: 0.80
        )
        let reset = QuotaResetEvent(
            service: .gemini,
            window: .fiveHour,
            detectedAt: now.addingTimeInterval(-120),
            previousRemainingRatio: 0.2,
            newRemainingRatio: 1.0,
            kind: .scheduled
        )
        XCTAssertTrue(try store.recordQuotaSample(sample, resetEvents: [reset], calendar: cal))

        let sevenDayStart = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: now))!
        let snapshot = store.dashboardAnalyticsSnapshot(in: .sevenDays, referenceDate: now, calendar: cal)

        XCTAssertEqual(snapshot.quotaSamples, store.quotaSamples(in: .sevenDays, referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.resetEvents, store.resetEvents(in: .all, referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.sessions, store.sessions(in: .sevenDays, referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.dailyBuckets, store.dailyBuckets(in: .sevenDays, referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.monthlyBuckets, store.monthlyBuckets(referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.modelSummaries, store.modelSummaries(in: .sevenDays, referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.projectSummaries, store.projectSummaries(in: .sevenDays, referenceDate: now, calendar: cal))
        XCTAssertEqual(snapshot.efficiencyMetrics, store.efficiencyMetrics(in: .sevenDays, referenceDate: now, calendar: cal))

        XCTAssertFalse(snapshot.dailyBuckets.contains { $0.date < sevenDayStart })
        XCTAssertEqual(snapshot.dailyBuckets.map(\.dateKey), ["2026-12-06", "2026-12-12"])
    }

    // MARK: - LocalTokenArchiveParser Session & Incremental Scan

    func testPricingLedgerSessionParsingAndIncrementalCache() throws {
        let dir = try makeTempDir()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!

        // Pricing ledger with 2 calls in one session + 1 call missing optional fields
        let ledgerJSON = """
        {
          "version": "1.0.0",
          "calls": {
            "sess1#1": {
              "cascadeId": "sess-1",
              "source": "desktop",
              "_convDirNorm": "/Users/alice/Projects/MyRepo",
              "model": "gemini-2.5-pro",
              "inputTokens": 100000,
              "outputTokens": 10000,
              "thinkingTokens": 2000,
              "cacheReadTokens": 200000,
              "cacheTokens": 200000,
              "totalTokens": 310000,
              "durationSec": 4.5,
              "created_at": "2026-12-12T10:00:00Z"
            },
            "sess1#2": {
              "cascadeId": "sess-1",
              "source": "desktop",
              "_convDirNorm": "/Users/alice/Projects/MyRepo",
              "model": "gemini-2.5-pro",
              "inputTokens": 50000,
              "outputTokens": 5000,
              "cacheReadTokens": 100000,
              "cacheTokens": 100000,
              "totalTokens": 155000,
              "durationSec": 3.0,
              "created_at": "2026-12-12T10:05:00Z"
            },
            "partial#1": {
              "cascadeId": "sess-partial",
              "model": "unknown-experimental",
              "totalTokens": 5000
            }
          }
        }
        """
        let ledgerURL = dir.appendingPathComponent("pricing_ledger_v1.json")
        try ledgerJSON.write(to: ledgerURL, atomically: true, encoding: .utf8)

        let archiveJSON = """
        {
          "dailyMapBySource": {
            "all": { "2026-12-12": { "total": 465000 } },
            "cli": { "2026-12-12": { "total": 0 } },
            "desktop": { "2026-12-12": { "total": 465000 } }
          }
        }
        """
        try archiveJSON.write(to: dir.appendingPathComponent("token_usage_archive_v2.json"), atomically: true, encoding: .utf8)

        // Malformed JSONL in sessions/ must safely skip invalid lines without crashing
        let sessionsDir = dir.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        let jsonl = """
        {not valid json}
        {"sessionId":"cli-1","timestamp":"2026-12-12T11:00:00Z","workspace":"/Users/alice/Projects/SecretApp","model":"claude-sonnet-4","input_tokens":10000,"output_tokens":2000}
        """
        try jsonl.write(to: sessionsDir.appendingPathComponent("cli.jsonl"), atomically: true, encoding: .utf8)

        let scanner = LocalArchiveIncrementalScanner()
        let firstScan = scanner.scan(directoryURL: dir, referenceDate: now, calendar: cal)

        XCTAssertEqual(firstScan.breakdown?.combined.todayTokens, 465_000)
        XCTAssertEqual(firstScan.sessions.count, 3)
        XCTAssertEqual(firstScan.syncStatus.cachedFilesCount, 3)

        let sess1 = try XCTUnwrap(firstScan.sessions.first { $0.sessionId == "sess-1" })
        // Project name must NEVER leak `/Users/alice/...`
        XCTAssertEqual(sess1.projectName, "MyRepo")
        XCTAssertFalse(sess1.projectName.contains("/Users/"))
        XCTAssertEqual(sess1.callCount, 2)
        // Ensure thinkingTokens wasn't double counted on top of outputTokens
        XCTAssertEqual(sess1.totalTokens, 465_000)
        XCTAssertEqual(sess1.outputTokens + sess1.thinkingTokens, 15_000)
        XCTAssertTrue(sess1.isPriced)

        let cliSess = try XCTUnwrap(firstScan.sessions.first { $0.sessionId == "cli-1" })
        XCTAssertEqual(cliSess.projectName, "SecretApp")

        // Delete ledger file -> incremental scan detects removal, forceRescan also works cleanly
        let secondScan = scanner.scan(directoryURL: dir, referenceDate: now, calendar: cal, forceRescan: false)
        XCTAssertEqual(secondScan.sessions.count, 3)

        let forcedScan = scanner.scan(directoryURL: dir, referenceDate: now, calendar: cal, forceRescan: true)
        XCTAssertEqual(forcedScan.sessions.count, 3)
    }

    func testIncrementalScannerInvalidatesTodayAndWeekAcrossMidnightWithoutFileChange() throws {
        let dir = try makeTempDir()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        let archiveJSON = """
        {
          "dailyMapBySource": {
            "all": {
              "2026-12-12": { "total": 100000 },
              "2026-12-13": { "total": 25000 }
            },
            "cli": {
              "2026-12-12": { "total": 20000 },
              "2026-12-13": { "total": 5000 }
            },
            "desktop": {
              "2026-12-12": { "total": 80000 },
              "2026-12-13": { "total": 20000 }
            }
          }
        }
        """
        let archiveURL = dir.appendingPathComponent("token_usage_archive_v2.json")
        try archiveJSON.write(to: archiveURL, atomically: true, encoding: .utf8)

        let scanner = LocalArchiveIncrementalScanner()
        let beforeMidnight = ISO8601DateFormatter().date(from: "2026-12-12T23:55:00Z")!
        let day1Scan = scanner.scan(directoryURL: dir, referenceDate: beforeMidnight, calendar: cal)
        XCTAssertEqual(day1Scan.breakdown?.combined.todayTokens, 100_000)
        XCTAssertEqual(day1Scan.breakdown?.combined.weekTokens, 100_000)
        XCTAssertEqual(day1Scan.breakdown?.cliOnly.todayTokens, 20_000)
        XCTAssertEqual(day1Scan.breakdown?.desktopOnly.todayTokens, 80_000)

        // File mtime & size unchanged, referenceDate crosses midnight to 2026-12-13
        let afterMidnight = ISO8601DateFormatter().date(from: "2026-12-13T00:05:00Z")!
        let day2Scan = scanner.scan(directoryURL: dir, referenceDate: afterMidnight, calendar: cal)
        XCTAssertEqual(day2Scan.breakdown?.combined.todayTokens, 25_000)
        XCTAssertEqual(day2Scan.breakdown?.combined.weekTokens, 125_000)
        XCTAssertEqual(day2Scan.breakdown?.cliOnly.todayTokens, 5_000)
        XCTAssertEqual(day2Scan.breakdown?.desktopOnly.todayTokens, 20_000)

        // 7+ days later (2026-12-20): neither 12-12 nor 12-13 falls inside the 7-day window
        let nextWeek = ISO8601DateFormatter().date(from: "2026-12-20T00:05:00Z")!
        let weekLaterScan = scanner.scan(directoryURL: dir, referenceDate: nextWeek, calendar: cal)
        XCTAssertEqual(weekLaterScan.breakdown?.combined.todayTokens, 0)
        XCTAssertEqual(weekLaterScan.breakdown?.combined.weekTokens, 0)
    }

    // MARK: - DiagnosticsExporter Redaction & Export

    func testDiagnosticsExporterRedactsAllSecretsAndHomePaths() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!
        let bundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            geminiErrorDetail: "Failed for user alice.dev@gmail.com at /Users/alice/.gemini/antigravity/token_usage_archive_v2.json with Bearer ya29.secretTokenValue12345",
            antigravityErrorDetail: "Cookie __Secure-1PSID=very_secret_cookie_val; key=AIzaSyDummySecretKey1234567890"
        )

        let ctx = DiagnosticsExporter.DiagnosticsContext(
            appVersion: "1.2.0",
            appBuild: "42",
            bundle: bundle,
            syncStatus: LocalArchiveSyncStatus(syncedDaysCount: 14, cachedFilesCount: 2, lastUpdatedAt: now, parsedSessionsCount: 8),
            geminiInterceptSummary: "intercepted(/Users/alice/test?access_token=abc123)",
            geminiRedactedStructure: "{\"user\":\"bob@example.com\",\"apiKey\":\"sk-antigravity123456789012345\"}",
            connectRPCSummary: "port=42100 user=/Users/alice/.gemini/antigravity",
            homeDirectoryPath: "/Users/alice"
        )

        let jsonData = try DiagnosticsExporter.buildRedactedDiagnosticsJSON(context: ctx, generatedAt: now)
        let jsonString = try XCTUnwrap(String(data: jsonData, encoding: .utf8))
        let reportText = DiagnosticsExporter.buildRedactedDiagnosticsReport(context: ctx)

        let decodedBundle = try QuotaSnapshot.makeJSONDecoder().decode(
            DiagnosticsExporter.RedactedDiagnosticsBundle.self,
            from: jsonData
        )
        XCTAssertEqual(decodedBundle.connectRPCSummary, "port=42100 user=~/.gemini/antigravity")

        for output in [jsonString, reportText] {
            XCTAssertFalse(output.contains("/Users/alice"), "Real user home path leaked")
            XCTAssertFalse(output.contains("alice.dev@gmail.com"), "Email leaked")
            XCTAssertFalse(output.contains("bob@example.com"), "Email leaked")
            XCTAssertFalse(output.contains("ya29.secretTokenValue12345"), "OAuth token leaked")
            XCTAssertFalse(output.contains("very_secret_cookie_val"), "Cookie leaked")
            XCTAssertFalse(output.contains("AIzaSyDummySecretKey1234567890"), "API key leaked")
            XCTAssertFalse(output.contains("sk-antigravity123456789012345"), "Secret key leaked")
            XCTAssertTrue(output.contains("~"))
            XCTAssertTrue(output.contains("1.2.0"))
        }

        // Verify CSV & JSON usage export
        let daily = [
            DailyUsageBucket(dateKey: "2026-12-12", date: now, inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 0.015, sessionCount: 1, callCount: 2)
        ]
        let csv = DiagnosticsExporter.exportUsageCSV(daily: daily)
        XCTAssertTrue(csv.contains("date,sessions,calls"))
        XCTAssertTrue(csv.contains("2026-12-12,1,2,1000,200"))

        let usageJSON = try DiagnosticsExporter.exportUsageJSON(
            range: .thirtyDays,
            efficiency: .empty,
            daily: daily,
            models: [],
            projects: [],
            sessions: [],
            exportedAt: now
        )
        XCTAssertTrue(String(data: usageJSON, encoding: .utf8)?.contains("2026-12-12") == true)
    }

    // MARK: - Cache Write Fix, Source/Project Separation & Dashboard Helpers

    func testLocalTokenArchiveParserCacheReadVsWriteAndSourceProjectSplit() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!

        // Ledger with:
        // - call 1: cli source, NO workspace -> project must be "Outside of Project" (NOT "Antigravity CLI"), cacheTokens only -> billed at cacheRead rate (NOT 10x cacheWrite)
        // - call 2: desktop source, NO workspace -> project must be "Outside of Project" (NOT "Antigravity Desktop"), explicit cacheWriteTokens -> billed as cacheWrite
        // - call 3: desktop source, real workspace "/Users/bob/Code/MyProject" -> project "MyProject"
        let ledgerJSON = """
        {
          "calls": {
            "cli-nop#1": {
              "cascadeId": "sess-cli-noproject",
              "source": "cli",
              "model": "gemini-4-hydrogen",
              "inputTokens": 1000000,
              "outputTokens": 0,
              "cacheTokens": 1000000,
              "totalTokens": 2000000,
              "created_at": "2026-12-12T08:00:00Z"
            },
            "desk-nop#1": {
              "cascadeId": "sess-desk-noproject",
              "source": "desktop",
              "model": "gemini-4-hydrogen",
              "inputTokens": 0,
              "outputTokens": 0,
              "cacheReadTokens": 1000000,
              "cacheWriteTokens": 1000000,
              "totalTokens": 2000000,
              "created_at": "2026-12-12T09:00:00Z"
            },
            "desk-proj#1": {
              "cascadeId": "sess-desk-project",
              "source": "desktop",
              "workspace": "/Users/bob/Code/MyProject",
              "model": "gemini-4-neon",
              "inputTokens": 500000,
              "outputTokens": 100000,
              "cacheTokens": 1000000,
              "totalTokens": 1600000,
              "created_at": "2026-12-12T10:00:00Z"
            }
          }
        }
        """.data(using: .utf8)!

        let parsed = LocalTokenArchiveParser.parseSessionsFromPricingLedger(data: ledgerJSON, calendar: cal)
        XCTAssertEqual(parsed.count, 3)

        let cliNoProj = try XCTUnwrap(parsed.first { $0.sessionId == "sess-cli-noproject" })
        XCTAssertEqual(cliNoProj.clientSource, .cli)
        XCTAssertEqual(cliNoProj.projectName, SessionTokenRecord.outsideOfProjectName)
        XCTAssertNotEqual(cliNoProj.projectName, "Antigravity CLI")
        XCTAssertEqual(cliNoProj.cacheWriteTokens, 0)
        XCTAssertEqual(cliNoProj.cacheReadTokens, 1_000_000)
        // 1M input ($1.50) + 1M cacheRead ($0.075) = $1.575 (NOT $3.00 from 10x/20x cacheWrite)
        XCTAssertEqual(cliNoProj.estimatedCostUSD, 1.575, accuracy: 1e-6)

        let deskNoProj = try XCTUnwrap(parsed.first { $0.sessionId == "sess-desk-noproject" })
        XCTAssertEqual(deskNoProj.clientSource, .desktop)
        XCTAssertEqual(deskNoProj.projectName, SessionTokenRecord.outsideOfProjectName)
        XCTAssertNotEqual(deskNoProj.projectName, "Antigravity Desktop")
        XCTAssertEqual(deskNoProj.cacheWriteTokens, 1_000_000)
        XCTAssertEqual(deskNoProj.cacheReadTokens, 1_000_000)
        // Explicit cacheWrite billed ($1.50) + cacheRead ($0.075) = $1.575
        XCTAssertEqual(deskNoProj.estimatedCostUSD, 1.575, accuracy: 1e-6)

        let deskProj = try XCTUnwrap(parsed.first { $0.sessionId == "sess-desk-project" })
        XCTAssertEqual(deskProj.clientSource, .desktop)
        XCTAssertEqual(deskProj.projectName, "MyProject")

        // Verify UsageHistoryStore sourceFilter scoping
        let store = UsageHistoryStore(baseDirectoryURL: try makeTempDir())
        try store.saveSessions(parsed, referenceDate: now, calendar: cal)

        let cliOnlySnap = store.dashboardAnalyticsSnapshot(in: .thirtyDays, sourceFilter: .cli, referenceDate: now, calendar: cal)
        XCTAssertEqual(cliOnlySnap.sessions.count, 1)
        XCTAssertEqual(cliOnlySnap.projectSummaries.map(\.projectName), [SessionTokenRecord.outsideOfProjectName])
        XCTAssertEqual(cliOnlySnap.efficiencyMetrics.totalEstimatedCostUSD, 1.575, accuracy: 1e-6)

        let desktopOnlySnap = store.dashboardAnalyticsSnapshot(in: .thirtyDays, sourceFilter: .desktop, referenceDate: now, calendar: cal)
        XCTAssertEqual(desktopOnlySnap.sessions.count, 2)
        XCTAssertEqual(Set(desktopOnlySnap.projectSummaries.map(\.projectName)), Set(["MyProject", SessionTokenRecord.outsideOfProjectName]))
    }

    func testMonthlyBreakEvenQuotaSegmentsAndTwelveMonthSlots() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:00:00Z")!

        // 1. Monthly Break-Even cumulative calculation & ROI
        let d1 = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!
        let d4 = ISO8601DateFormatter().date(from: "2026-12-04T00:00:00Z")!
        let d6 = ISO8601DateFormatter().date(from: "2026-12-06T00:00:00Z")!
        let buckets = [
            DailyUsageBucket(dateKey: "2026-12-01", date: d1, inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 8.0),
            DailyUsageBucket(dateKey: "2026-12-04", date: d4, inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 15.0),
            DailyUsageBucket(dateKey: "2026-12-06", date: d6, inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 16.98)
        ]

        let summary = MonthlyBreakEvenCalculator.buildSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: 19.99,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(summary.points.count, 8) // Dec 1..8
        XCTAssertEqual(summary.currentCumulativeUSD, 39.98, accuracy: 1e-6)
        XCTAssertEqual(summary.breakEvenDateKey, "2026-12-04")
        XCTAssertEqual(summary.breakEvenDayNumber, 4)
        XCTAssertEqual(try XCTUnwrap(summary.roiMultiple), 2.0, accuracy: 0.01)
        XCTAssertEqual(summary.remainingToBreakEvenUSD, 0, accuracy: 1e-6)

        // 1b. Rolling Break-Even across 7D / 30D / 90D with pro-rata subscription cost
        let rolling7 = MonthlyBreakEvenCalculator.buildRollingSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: 19.99,
            range: .sevenDays,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(rolling7.points.count, 7) // Dec 2..8
        XCTAssertEqual(rolling7.monthlyFeeUSD, 19.99 * (7.0 / 30.0), accuracy: 1e-6)
        XCTAssertEqual(rolling7.currentCumulativeUSD, 31.98, accuracy: 1e-6) // Dec 4 + Dec 6
        XCTAssertEqual(rolling7.breakEvenDateKey, "2026-12-04")
        XCTAssertEqual(rolling7.breakEvenDayNumber, 3) // Dec 2=1, Dec 3=2, Dec 4=3

        let rolling30 = MonthlyBreakEvenCalculator.buildRollingSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: 19.99,
            range: .thirtyDays,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(rolling30.points.count, 30)
        XCTAssertEqual(rolling30.monthlyFeeUSD, 19.99, accuracy: 1e-6)
        XCTAssertEqual(rolling30.currentCumulativeUSD, 39.98, accuracy: 1e-6)
        XCTAssertEqual(rolling30.breakEvenDateKey, "2026-12-04")
        XCTAssertEqual(rolling30.breakEvenDayNumber, 26)

        let rolling90 = MonthlyBreakEvenCalculator.buildRollingSummary(
            dailyBuckets: buckets,
            monthlyFeeUSD: 19.99,
            range: .ninetyDays,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(rolling90.points.count, 90)
        XCTAssertEqual(rolling90.monthlyFeeUSD, 19.99 * 3.0, accuracy: 1e-6)
        XCTAssertNil(rolling90.breakEvenDayNumber)
        XCTAssertEqual(rolling90.remainingToBreakEvenUSD, 19.99 * 3.0 - 39.98, accuracy: 1e-6)

        // 2. DashboardMonthlyView fixed 12-month slots
        let monthlyBuckets = [
            MonthlyUsageBucket(monthKey: "2026-12", monthDate: now, inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 29.98, activeDays: 8, sessionCount: 10, dailyAverageCostUSD: 3.74, topModelName: "Gemini 4 Hydrogen"),
            MonthlyUsageBucket(monthKey: "2026-11", monthDate: now.addingTimeInterval(-30 * 86_400), inputTokens: 1000, outputTokens: 200, totalTokens: 1200, estimatedCostUSD: 22.15, activeDays: 12, sessionCount: 14, dailyAverageCostUSD: 1.85, topModelName: "Claude Sonnet 5.5")
        ]
        let slots = DashboardMonthlyView.twelveMonthSlots(from: monthlyBuckets, referenceDate: now, calendar: cal)
        XCTAssertEqual(slots.count, 12)
        XCTAssertEqual(slots.first?.monthKey, "2026-01")
        XCTAssertEqual(slots.last?.monthKey, "2026-12")
        XCTAssertEqual(slots.filter(\.hasData).count, 2)
        XCTAssertEqual(slots.first(where: { $0.monthKey == "2026-06" })?.estimatedCostUSD, 0)
    }

    func testWeeklyQuotaBurndownCalculatorSingleCycleFilteringContinuityAndPace() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:00:00Z")!
        let cycleEnd = now.addingTimeInterval(3.5 * 86_400) // Mid-cycle: ideal remaining = 50%
        let cycleStart = cycleEnd.addingTimeInterval(-QuotaWindow.weeklyDuration)

        let healthySnapshot = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.90, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: cycleEnd, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )

        // 1. Excludes previous-cycle samples, survives multi-hour sleep gaps without breaking,
        //    anchors 100% at cycleStart and live snapshot ratio at referenceDate.
        let samples: [QuotaHistorySample] = [
            // Previous cycle (must be excluded)
            QuotaHistorySample(timestamp: cycleStart.addingTimeInterval(-7200), geminiFiveHourRemaining: 0.2, geminiWeeklyRemaining: 0.12, antigravityFiveHourRemaining: nil, antigravityWeeklyRemaining: nil),
            // Current cycle with an 18-hour sleep gap between samples
            QuotaHistorySample(timestamp: cycleStart.addingTimeInterval(12 * 3600), geminiFiveHourRemaining: 0.8, geminiWeeklyRemaining: 0.88, antigravityFiveHourRemaining: nil, antigravityWeeklyRemaining: nil),
            QuotaHistorySample(timestamp: cycleStart.addingTimeInterval(30 * 3600), geminiFiveHourRemaining: 0.6, geminiWeeklyRemaining: 0.78, antigravityFiveHourRemaining: nil, antigravityWeeklyRemaining: nil),
            QuotaHistorySample(timestamp: now.addingTimeInterval(-6 * 3600), geminiFiveHourRemaining: 0.9, geminiWeeklyRemaining: 0.68, antigravityFiveHourRemaining: nil, antigravityWeeklyRemaining: nil)
        ]

        let series = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: healthySnapshot,
            quotaSamples: samples,
            resetEvents: [],
            referenceDate: now
        ))

        XCTAssertEqual(series.cycleStart, cycleStart)
        XCTAssertEqual(series.cycleEnd, cycleEnd)
        XCTAssertEqual(series.effectiveStart, cycleStart)
        XCTAssertEqual(series.points.count, 5) // Start anchor + 3 in-cycle samples + live end anchor
        XCTAssertEqual(series.points.first?.timestamp, cycleStart)
        XCTAssertEqual(try XCTUnwrap(series.points.first?.remainingRatio), 1.0, accuracy: 1e-9)
        XCTAssertEqual(series.points.last?.timestamp, now)
        XCTAssertEqual(try XCTUnwrap(series.points.last?.remainingRatio), 0.64, accuracy: 1e-9)
        XCTAssertEqual(series.idealRemainingPercent, 50.0, accuracy: 1e-6)
        XCTAssertEqual(series.paceDeltaPercent, 14.0, accuracy: 1e-6)
        XCTAssertEqual(series.idealRemainingRatio(at: cycleStart), 1.0, accuracy: 1e-9)
        XCTAssertEqual(series.idealRemainingRatio(at: cycleEnd), 0.0, accuracy: 1e-9)

        // 2. Unexpected mid-cycle refill keeps full cycle curve and records marker in `unexpectedRefillEvents`,
        //    while scheduled weekly reset after cycleStart resets effectiveStart and drops pre-reset points.
        let weeklyResetAt = cycleStart.addingTimeInterval(36 * 3600)
        let unexpectedEvents = [
            QuotaResetEvent(service: .gemini, window: .weekly, detectedAt: weeklyResetAt, previousRemainingRatio: 0.30, newRemainingRatio: 1.0, kind: .unexpected),
            QuotaResetEvent(service: .gemini, window: .fiveHour, detectedAt: now.addingTimeInterval(-3600), previousRemainingRatio: 0.20, newRemainingRatio: 1.0, kind: .scheduled),
            QuotaResetEvent(service: .antigravity, window: .weekly, detectedAt: now.addingTimeInterval(-1800), previousRemainingRatio: 0.15, newRemainingRatio: 1.0, kind: .scheduled)
        ]
        let fastBurnSnapshot = QuotaSnapshot(
            service: .gemini,
            fiveHour: healthySnapshot.fiveHour,
            weekly: QuotaWindow(remainingRatio: 0.42, resetAt: cycleEnd, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let unexpectedSeries = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: fastBurnSnapshot,
            quotaSamples: samples,
            resetEvents: unexpectedEvents,
            referenceDate: now
        ))
        XCTAssertEqual(unexpectedSeries.effectiveStart, cycleStart)
        XCTAssertEqual(unexpectedSeries.unexpectedRefillEvents.count, 1)
        XCTAssertEqual(unexpectedSeries.unexpectedRefillEvents.first?.detectedAt, weeklyResetAt)

        let scheduledEvents = [
            QuotaResetEvent(service: .gemini, window: .weekly, detectedAt: weeklyResetAt, previousRemainingRatio: 0.30, newRemainingRatio: 1.0, kind: .scheduled),
            QuotaResetEvent(service: .gemini, window: .fiveHour, detectedAt: now.addingTimeInterval(-3600), previousRemainingRatio: 0.20, newRemainingRatio: 1.0, kind: .scheduled),
            QuotaResetEvent(service: .antigravity, window: .weekly, detectedAt: now.addingTimeInterval(-1800), previousRemainingRatio: 0.15, newRemainingRatio: 1.0, kind: .scheduled)
        ]
        let postResetSeries = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: fastBurnSnapshot,
            quotaSamples: samples,
            resetEvents: scheduledEvents,
            referenceDate: now
        ))

        XCTAssertEqual(postResetSeries.effectiveStart, weeklyResetAt)
        XCTAssertEqual(postResetSeries.points.first?.timestamp, weeklyResetAt)
        XCTAssertEqual(try XCTUnwrap(postResetSeries.points.first?.remainingRatio), 1.0, accuracy: 1e-9)
        // Only the post-reset sample (now - 6h) remains between weeklyResetAt and now
        XCTAssertEqual(postResetSeries.points.count, 3)
        XCTAssertEqual(postResetSeries.points.last?.remainingRatio ?? -1, 0.42, accuracy: 1e-9)
        XCTAssertEqual(postResetSeries.paceDeltaPercent, -8.0, accuracy: 1e-6)

        // 3. Unauthenticated, parseError, and past/non-future resetAt safely return nil
        let unauth = QuotaSnapshot.unauthenticated(service: .gemini, now: now)
        XCTAssertNil(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: unauth,
            quotaSamples: samples,
            resetEvents: [],
            referenceDate: now
        ))

        let parseError = QuotaSnapshot.parseError(service: .antigravity, now: now)
        XCTAssertNil(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .antigravity,
            currentSnapshot: parseError,
            quotaSamples: samples,
            resetEvents: [],
            referenceDate: now
        ))

        let expiredResetSnapshot = QuotaSnapshot(
            service: .gemini,
            fiveHour: healthySnapshot.fiveHour,
            weekly: QuotaWindow(remainingRatio: 0.50, resetAt: now, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        XCTAssertNil(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: expiredResetSnapshot,
            quotaSamples: samples,
            resetEvents: [],
            referenceDate: now
        ))
    }

    func testWeeklyResetTimelineRangeFilteringAndInferredFallback() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T12:00:00Z")!

        let geminiInferred = now.addingTimeInterval(-3 * 86_400)
        let agyInferred = now.addingTimeInterval(-1 * 86_400)
        let bundle = QuotaSnapshotBundle(
            gemini: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.8, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.7, resetAt: geminiInferred.addingTimeInterval(QuotaWindow.weeklyDuration), windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .accountSession,
                syncedAt: now,
                sourceDevice: "Mac"
            ),
            antigravity: QuotaSnapshot(
                service: .antigravity,
                fiveHour: QuotaWindow(remainingRatio: 0.6, resetAt: now.addingTimeInterval(7200), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.9, resetAt: agyInferred.addingTimeInterval(QuotaWindow.weeklyDuration), windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .localCache,
                syncedAt: now,
                sourceDevice: "Mac"
            ),
            isSignedIn: true,
            updatedAt: now
        )

        let events = [
            // High-frequency 5H event (must always be excluded from timeline)
            QuotaResetEvent(service: .gemini, window: .fiveHour, detectedAt: now.addingTimeInterval(-1800), previousRemainingRatio: 0.2, newRemainingRatio: 1.0, kind: .scheduled),
            // Gemini weekly 2 days ago (inside 7D, 30D, 90D)
            QuotaResetEvent(service: .gemini, window: .weekly, detectedAt: now.addingTimeInterval(-2 * 86_400), previousRemainingRatio: 0.15, newRemainingRatio: 1.0, kind: .scheduled),
            // Antigravity weekly 12 days ago (outside 7D, inside 30D & 90D)
            QuotaResetEvent(service: .antigravity, window: .weekly, detectedAt: now.addingTimeInterval(-12 * 86_400), previousRemainingRatio: 0.25, newRemainingRatio: 1.0, kind: .scheduled),
            // Gemini weekly 45 days ago (outside 7D & 30D, inside 90D)
            QuotaResetEvent(service: .gemini, window: .weekly, detectedAt: now.addingTimeInterval(-45 * 86_400), previousRemainingRatio: 0.10, newRemainingRatio: 1.0, kind: .scheduled)
        ]

        // 7D: Gemini recorded (-2d) + Antigravity falls back to inferred (-1d), 5H excluded
        let sevenDayEntries = QuotaResetDetector.resolvedTimelineEntries(
            from: events,
            bundle: bundle,
            range: .sevenDays,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(sevenDayEntries.count, 2)
        XCTAssertTrue(sevenDayEntries.allSatisfy { $0.window == .weekly })
        XCTAssertEqual(sevenDayEntries[0], .inferredWeekly(service: .antigravity, resetAt: agyInferred))
        XCTAssertEqual(sevenDayEntries[1], .recorded(events[1]))

        // 30D: Gemini (-2d) + Antigravity (-12d), both recorded -> no inferred needed
        let thirtyDayEntries = QuotaResetDetector.resolvedTimelineEntries(
            from: events,
            bundle: bundle,
            range: .thirtyDays,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(thirtyDayEntries.count, 2)
        XCTAssertTrue(thirtyDayEntries.allSatisfy { !$0.isInferred && $0.window == .weekly })
        XCTAssertEqual(thirtyDayEntries[0], .recorded(events[1]))
        XCTAssertEqual(thirtyDayEntries[1], .recorded(events[2]))

        // 90D: all 3 weekly events included, 5H still excluded
        let ninetyDayEntries = QuotaResetDetector.resolvedTimelineEntries(
            from: events,
            bundle: bundle,
            range: .ninetyDays,
            referenceDate: now,
            calendar: cal
        )
        XCTAssertEqual(ninetyDayEntries.count, 3)
        XCTAssertEqual(ninetyDayEntries.map(\.timestamp), [events[1].detectedAt, events[2].detectedAt, events[3].detectedAt])
    }

    func testSessionCallRecordParsingCostSumLegacyDecodingAndCLIWorktreeExtraction() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        // 1. Multi-call session parsing preserves chronological SessionCallRecord timeline + worktree project extraction
        let ledgerJSON = """
        {
          "calls": {
            "sess-multi#2": {
              "callId": "sess-multi#2",
              "cascadeId": "sess-multi",
              "source": "desktop",
              "workspace": "/tmp/mock-projects/AICommandCenter/worktrees/20261212_2310_GQuota_Mac-Dashboard",
              "model": "gemini-4-hydrogen",
              "inputTokens": 500000,
              "outputTokens": 100000,
              "cacheReadTokens": 1000000,
              "totalTokens": 1600000,
              "durationSec": 12.5,
              "created_at": "2026-12-12T10:05:00Z"
            },
            "sess-multi#1": {
              "callId": "sess-multi#1",
              "cascadeId": "sess-multi",
              "source": "desktop",
              "workspace": "/tmp/mock-projects/AICommandCenter/worktrees/20261212_2310_GQuota_Mac-Dashboard",
              "model": "gemini-4-hydrogen",
              "inputTokens": 1000000,
              "outputTokens": 50000,
              "cacheTokens": 500000,
              "totalTokens": 1550000,
              "durationSec": 8.0,
              "created_at": "2026-12-12T10:00:00Z"
            },
            "sess-cli-wt#1": {
              "callId": "sess-cli-wt#1",
              "cascadeId": "sess-cli-wt",
              "source": "cli",
              "cwd": "/tmp/mock-projects/repo/worktrees/20261213_0915_DemoApp_fix-bug",
              "model": "gemini-4-neon",
              "inputTokens": 200000,
              "outputTokens": 20000,
              "totalTokens": 220000,
              "created_at": "2026-12-12T11:00:00Z"
            }
          }
        }
        """.data(using: .utf8)!

        let parsed = LocalTokenArchiveParser.parseSessionsFromPricingLedger(data: ledgerJSON, calendar: cal)
        XCTAssertEqual(parsed.count, 2)

        let multi = try XCTUnwrap(parsed.first { $0.sessionId == "sess-multi" })
        XCTAssertEqual(multi.projectName, "GQuota")
        XCTAssertEqual(multi.calls.count, 2)
        XCTAssertEqual(multi.calls.map(\.id), ["sess-multi#1", "sess-multi#2"])
        XCTAssertEqual(multi.calls[0].durationSeconds, 8.0, accuracy: 1e-6)
        XCTAssertEqual(multi.calls[1].durationSeconds, 12.5, accuracy: 1e-6)
        XCTAssertLessThan(multi.calls[0].timestamp, multi.calls[1].timestamp)
        let callCostSum = multi.calls.reduce(0.0) { $0 + $1.estimatedCostUSD }
        XCTAssertEqual(callCostSum, multi.estimatedCostUSD, accuracy: 1e-9)

        let cliWt = try XCTUnwrap(parsed.first { $0.sessionId == "sess-cli-wt" })
        XCTAssertEqual(cliWt.clientSource, .cli)
        XCTAssertEqual(cliWt.projectName, "DemoApp")
        XCTAssertEqual(cliWt.calls.count, 1)

        // 2. Backward-compatible decoding of legacy SessionTokenRecord JSON without `calls` key
        let legacyJSON = """
        {
          "sessionId": "legacy-sess-1",
          "startedAt": "2026-12-12T08:00:00Z",
          "endedAt": "2026-12-12T08:10:00Z",
          "projectName": "LegacyProj",
          "modelName": "gemini-4-hydrogen",
          "source": "desktop",
          "clientSource": "desktop",
          "callCount": 3,
          "inputTokens": 1000,
          "outputTokens": 200,
          "thinkingTokens": 0,
          "cacheReadTokens": 500,
          "cacheWriteTokens": 0,
          "totalTokens": 1700,
          "estimatedCostUSD": 0.01,
          "isPriced": true,
          "unpricedTokens": 0
        }
        """.data(using: .utf8)!
        let decodedLegacy = try QuotaSnapshot.makeJSONDecoder().decode(SessionTokenRecord.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.sessionId, "legacy-sess-1")
        XCTAssertTrue(decodedLegacy.calls.isEmpty)
        XCTAssertNil(decodedLegacy.sessionTitle)
        XCTAssertNil(decodedLegacy.sessionSummary)
        XCTAssertTrue(decodedLegacy.contentHighlights.isEmpty)
    }

    func testLocalSessionMetadataBrainDatabaseAndMissingFileFallback() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-13T12:00:00Z")!

        let root = try makeTempDir()

        // 1. Write pricing_ledger_v1.json with 4 sessions
        let ledgerJSON = """
        {
          "calls": {
            "desk-art#1": {
              "cascadeId": "cascade-desk-art",
              "source": "desktop",
              "workspace": "/tmp/mock/GQuota",
              "model": "gemini-4-hydrogen",
              "inputTokens": 500000,
              "outputTokens": 50000,
              "totalTokens": 550000,
              "created_at": "2026-12-13T11:00:00Z"
            },
            "desk-tr#1": {
              "cascadeId": "cascade-desk-transcript",
              "source": "desktop",
              "workspace": "/tmp/mock/GQuota",
              "model": "gemini-4-hydrogen",
              "inputTokens": 300000,
              "outputTokens": 30000,
              "totalTokens": 330000,
              "created_at": "2026-12-13T10:00:00Z"
            },
            "cli-db#1": {
              "cascadeId": "cascade-cli-db",
              "source": "cli",
              "model": "gemini-4-neon",
              "inputTokens": 200000,
              "outputTokens": 20000,
              "totalTokens": 220000,
              "created_at": "2026-12-13T09:00:00Z"
            },
            "missing#1": {
              "cascadeId": "cascade-missing",
              "source": "desktop",
              "model": "gemini-4-hydrogen",
              "inputTokens": 100000,
              "outputTokens": 10000,
              "totalTokens": 110000,
              "created_at": "2026-12-13T08:00:00Z"
            }
          }
        }
        """.data(using: .utf8)!
        try ledgerJSON.write(to: root.appendingPathComponent("pricing_ledger_v1.json"))

        // 2. Brain artifacts for cascade-desk-art (`task.md` + `task.md.metadata.json`)
        let artBrain = root.appendingPathComponent("brain/cascade-desk-art", isDirectory: true)
        try FileManager.default.createDirectory(at: artBrain, withIntermediateDirectories: true)
        let taskMD = """
        # Upgrade Sessions Inspector

        Display task titles and concise work summaries in the Dashboard sessions panel.

        - [x] Parse local metadata and brain artifacts
        - [ ] Collapse call timeline by default
        """
        try taskMD.data(using: .utf8)!.write(to: artBrain.appendingPathComponent("task.md"))
        let metaJSON = """
        {
          "summary": "Parsed task metadata summary from artifact JSON."
        }
        """.data(using: .utf8)!
        try metaJSON.write(to: artBrain.appendingPathComponent("task.md.metadata.json"))

        // 3. Transcript + annotation fallback for cascade-desk-transcript
        let trLogsDir = root.appendingPathComponent("brain/cascade-desk-transcript/.system_generated/logs", isDirectory: true)
        try FileManager.default.createDirectory(at: trLogsDir, withIntermediateDirectories: true)
        let transcriptLine = """
        {"type":"USER_INPUT","content":"<USER_REQUEST>\\nInvestigate weekly reset timeline gaps.\\n</USER_REQUEST>\\n<ADDITIONAL_METADATA>\\nLocal time metadata\\n</ADDITIONAL_METADATA>"}
        {"type":"PLANNER_RESPONSE","content":"Completed check:\\n- Verified weekly reset cycle filtering\\n- Confirmed fallback behavior"}
        """
        try transcriptLine.data(using: .utf8)!.write(to: trLogsDir.appendingPathComponent("transcript.jsonl"))

        let annDir = root.appendingPathComponent("annotations", isDirectory: true)
        try FileManager.default.createDirectory(at: annDir, withIntermediateDirectories: true)
        try "title: \"Reset Timeline Check\"\n".data(using: .utf8)!.write(to: annDir.appendingPathComponent("cascade-desk-transcript.pbtxt"))

        // 4. SQLite WAL DB `conversation_summaries.db` for cascade-cli-db (no ledger project -> recovered via workspace_uris)
        let dbURL = root.appendingPathComponent("conversation_summaries.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let createSQL = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT '',
            preview TEXT NOT NULL DEFAULT '',
            workspace_uris TEXT NOT NULL DEFAULT '[]',
            project_id TEXT NOT NULL DEFAULT ''
        );
        INSERT INTO conversation_summaries (conversation_id, title, preview, workspace_uris, project_id)
        VALUES (
            'cascade-cli-db',
            '',
            'Refactor CLI project attribution and expose local work summary cards cleanly.',
            '["file:///tmp/mock-projects/DemoWorkspace"]',
            'DemoWorkspace'
        );
        """
        XCTAssertEqual(sqlite3_exec(db, createSQL, nil, nil, nil), SQLITE_OK)
        // Checkpoint WAL into -wal / main DB cleanly while leaving WAL mode active
        sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_PASSIVE, nil, nil)

        // 5. Run LocalArchiveIncrementalScanner
        let scanner = LocalArchiveIncrementalScanner()
        let result = scanner.scan(directoryURL: root, referenceDate: now, calendar: cal)
        XCTAssertEqual(result.sessions.count, 4)

        let artSession = try XCTUnwrap(result.sessions.first { $0.sessionId == "cascade-desk-art" })
        XCTAssertEqual(artSession.sessionTitle, "Upgrade Sessions Inspector")
        XCTAssertEqual(artSession.sessionSummary, "Display task titles and concise work summaries in the Dashboard sessions panel.")
        XCTAssertEqual(artSession.contentHighlights, [
            "✓ Parse local metadata and brain artifacts",
            "Collapse call timeline by default"
        ])

        let trSession = try XCTUnwrap(result.sessions.first { $0.sessionId == "cascade-desk-transcript" })
        XCTAssertEqual(trSession.sessionTitle, "Reset Timeline Check")
        XCTAssertEqual(trSession.sessionSummary, "Investigate weekly reset timeline gaps.")
        XCTAssertFalse(trSession.sessionSummary?.contains("ADDITIONAL_METADATA") ?? false)
        XCTAssertFalse(trSession.sessionSummary?.contains("USER_REQUEST") ?? false)
        XCTAssertEqual(trSession.contentHighlights, [
            "Verified weekly reset cycle filtering",
            "Confirmed fallback behavior"
        ])

        let cliSession = try XCTUnwrap(result.sessions.first { $0.sessionId == "cascade-cli-db" })
        XCTAssertEqual(cliSession.clientSource, .cli)
        XCTAssertEqual(cliSession.projectName, "DemoWorkspace")
        XCTAssertNotNil(cliSession.sessionTitle)
        XCTAssertEqual(cliSession.sessionSummary, "Refactor CLI project attribution and expose local work summary cards cleanly.")

        let missingSession = try XCTUnwrap(result.sessions.first { $0.sessionId == "cascade-missing" })
        XCTAssertNil(missingSession.sessionTitle)
        XCTAssertNil(missingSession.sessionSummary)
        XCTAssertTrue(missingSession.contentHighlights.isEmpty)
        XCTAssertEqual(missingSession.projectName, SessionTokenRecord.outsideOfProjectName)

        // 6. Verify incremental cache invalidation when task.md updates
        let updatedTaskMD = """
        # Updated Inspector Title

        Updated summary paragraph.
        """
        let taskURL = artBrain.appendingPathComponent("task.md")
        try updatedTaskMD.data(using: .utf8)!.write(to: taskURL)
        let futureMtime = now.addingTimeInterval(60)
        try FileManager.default.setAttributes([.modificationDate: futureMtime], ofItemAtPath: taskURL.path)

        let rescanned = scanner.scan(directoryURL: root, referenceDate: futureMtime, calendar: cal)
        let updatedArt = try XCTUnwrap(rescanned.sessions.first { $0.sessionId == "cascade-desk-art" })
        XCTAssertEqual(updatedArt.sessionTitle, "Updated Inspector Title")
    }

    func testDiagnosticsExporterStripsSessionTitleSummaryAndHighlights() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-13T12:00:00Z")!
        let secretTitle = "CONFIDENTIAL_SESSION_TITLE_991"
        let secretSummary = "PRIVATE_WORK_SUMMARY_SECRET_PROMPT_TEXT_882"
        let secretHighlight = "SECRET_HIGHLIGHT_TASK_773"

        let sessionWithContent = SessionTokenRecord(
            sessionId: "sess-privacy-check",
            startedAt: now.addingTimeInterval(-600),
            endedAt: now,
            projectName: "/Users/alice/Projects/SecretRepo",
            modelName: "gemini-4-hydrogen",
            source: "desktop",
            callCount: 2,
            inputTokens: 10_000,
            outputTokens: 2_000,
            cacheReadTokens: 50_000,
            estimatedCostUSD: 0.03,
            sessionTitle: secretTitle,
            sessionSummary: secretSummary,
            contentHighlights: [secretHighlight]
        )

        let usageJSONData = try DiagnosticsExporter.exportUsageJSON(
            range: .thirtyDays,
            efficiency: .empty,
            daily: [],
            models: [],
            projects: [],
            sessions: [sessionWithContent],
            exportedAt: now
        )
        let usageJSONString = try XCTUnwrap(String(data: usageJSONData, encoding: .utf8))

        let bundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac")
        )
        let ctx = DiagnosticsExporter.DiagnosticsContext(
            appVersion: "1.2.0",
            appBuild: "42",
            bundle: bundle,
            syncStatus: LocalArchiveSyncStatus(syncedDaysCount: 1, cachedFilesCount: 1, lastUpdatedAt: now, parsedSessionsCount: 1),
            homeDirectoryPath: "/Users/alice"
        )
        let diagJSONData = try DiagnosticsExporter.buildRedactedDiagnosticsJSON(context: ctx, generatedAt: now)
        let diagJSONString = try XCTUnwrap(String(data: diagJSONData, encoding: .utf8))
        let diagReportText = DiagnosticsExporter.buildRedactedDiagnosticsReport(context: ctx)

        for output in [usageJSONString, diagJSONString, diagReportText] {
            XCTAssertFalse(output.contains(secretTitle), "sessionTitle leaked in export")
            XCTAssertFalse(output.contains(secretSummary), "sessionSummary leaked in export")
            XCTAssertFalse(output.contains(secretHighlight), "contentHighlights leaked in export")
            XCTAssertFalse(output.contains("sessionTitle"), "sessionTitle JSON key must be omitted")
            XCTAssertFalse(output.contains("sessionSummary"), "sessionSummary JSON key must be omitted")
            XCTAssertFalse(output.contains("contentHighlights"), "contentHighlights JSON key must be omitted")
            XCTAssertFalse(output.contains("/Users/alice"), "Home path leaked in export")
        }
    }

    func testCLIEmptyTitleCompactsLongPathsPreservesExplicitTitleAndPlainPreview() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-13T12:00:00Z")!

        // 1. Direct helper checks for generic path compaction (Unix absolute + tilde + short paths + URLs)
        XCTAssertEqual(
            LocalSessionMetadataResolver.compactPathsForDisplayTitle(
                "請閱讀 /Users/alex/My Projects/中文-目錄 規格/feature-v2/spec.md，並檢查設定"
            ),
            "請閱讀 …/feature-v2/spec.md，並檢查設定"
        )
        XCTAssertEqual(
            LocalSessionMetadataResolver.compactPathsForDisplayTitle(
                "Review ~/Library/Application Support/Demo-App/config.json and /Volumes/Work Drive/Docs/notes-01.md"
            ),
            "Review …/Demo-App/config.json and …/Docs/notes-01.md"
        )
        XCTAssertEqual(
            LocalSessionMetadataResolver.compactPathsForDisplayTitle(
                "Inspect /tmp/build/logs/worker-1.log then check /tmp/debug.log and ~/notes.md"
            ),
            "Inspect …/logs/worker-1.log then check /tmp/debug.log and ~/notes.md"
        )
        XCTAssertEqual(
            LocalSessionMetadataResolver.compactPathsForDisplayTitle(
                "Compare https://example.com/org/repo/blob/main/spec.md and UI/UX flows"
            ),
            "Compare https://example.com/org/repo/blob/main/spec.md and UI/UX flows"
        )
        XCTAssertEqual(
            LocalSessionMetadataResolver.compactPathsForDisplayTitle(
                "Fix token refresh backoff when rate limited"
            ),
            "Fix token refresh backoff when rate limited"
        )

        // 2. End-to-end SQLite + scanner checks:
        //    - Case A: CLI empty native title + deep path with Chinese/English dirs, spaces & hyphens -> compacted title, full summary
        //    - Case B: Existing native title containing a path -> preserved verbatim (not rewritten)
        //    - Case C: CLI empty native title + plain natural-language preview without paths -> preserved verbatim
        let root = try makeTempDir()
        let ledgerJSON = """
        {
          "calls": {
            "cli-path#1": {
              "cascadeId": "cli-path-session",
              "source": "cli",
              "model": "gemini-4-neon",
              "inputTokens": 120000,
              "outputTokens": 15000,
              "totalTokens": 135000,
              "created_at": "2026-12-13T11:30:00Z"
            },
            "explicit-title#1": {
              "cascadeId": "explicit-title-session",
              "source": "cli",
              "model": "gemini-4-neon",
              "inputTokens": 90000,
              "outputTokens": 10000,
              "totalTokens": 100000,
              "created_at": "2026-12-13T11:00:00Z"
            },
            "plain-preview#1": {
              "cascadeId": "plain-preview-session",
              "source": "cli",
              "model": "gemini-4-neon",
              "inputTokens": 80000,
              "outputTokens": 8000,
              "totalTokens": 88000,
              "created_at": "2026-12-13T10:30:00Z"
            }
          }
        }
        """.data(using: .utf8)!
        try ledgerJSON.write(to: root.appendingPathComponent("pricing_ledger_v1.json"))

        let fullPathPreview = "請依 /Users/jordan/Client Work/2026-12 測試專案/sub-dir/spec.md 完成驗證並回報"
        let explicitNativeTitle = "Fix /Users/jordan/Repo/app/main.swift crash"
        let plainNaturalPreview = "Summarize weekly quota burn rate across active models"

        let dbURL = root.appendingPathComponent("conversation_summaries.db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT '',
            preview TEXT NOT NULL DEFAULT '',
            workspace_uris TEXT NOT NULL DEFAULT '[]',
            project_id TEXT NOT NULL DEFAULT ''
        );
        INSERT INTO conversation_summaries (conversation_id, title, preview, workspace_uris, project_id) VALUES
        ('cli-path-session', '', '\(fullPathPreview)', '["file:///tmp/mock/ClientProject"]', ''),
        ('explicit-title-session', '\(explicitNativeTitle)', 'Details about /Users/jordan/Repo/app/main.swift', '["file:///tmp/mock/ClientProject"]', ''),
        ('plain-preview-session', '', '\(plainNaturalPreview)', '["file:///tmp/mock/ClientProject"]', '');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_PASSIVE, nil, nil)

        let scanner = LocalArchiveIncrementalScanner()
        let scan = scanner.scan(directoryURL: root, referenceDate: now, calendar: cal)
        XCTAssertEqual(scan.sessions.count, 3)

        let pathSession = try XCTUnwrap(scan.sessions.first { $0.sessionId == "cli-path-session" })
        XCTAssertEqual(pathSession.sessionTitle, "請依 …/sub-dir/spec.md 完成驗證並回報")
        XCTAssertFalse(pathSession.sessionTitle?.contains("/Users/jordan") ?? true)
        XCTAssertEqual(pathSession.sessionSummary, fullPathPreview)

        let explicitSession = try XCTUnwrap(scan.sessions.first { $0.sessionId == "explicit-title-session" })
        XCTAssertEqual(explicitSession.sessionTitle, explicitNativeTitle)

        let plainSession = try XCTUnwrap(scan.sessions.first { $0.sessionId == "plain-preview-session" })
        XCTAssertEqual(plainSession.sessionTitle, plainNaturalPreview)
        XCTAssertEqual(plainSession.sessionSummary, plainNaturalPreview)

        // Verify forceRescan refreshes cleanly without stale cached state
        let rescan = scanner.scan(directoryURL: root, referenceDate: now.addingTimeInterval(30), calendar: cal, forceRescan: true)
        let rescannedPathSession = try XCTUnwrap(rescan.sessions.first { $0.sessionId == "cli-path-session" })
        XCTAssertEqual(rescannedPathSession.sessionTitle, "請依 …/sub-dir/spec.md 完成驗證並回報")
    }

    func testQuotaCountdownLabelZeroRemainingDoesNotDuplicatePrefixAndShowsUpdatingWhenLoading() {
        let now = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!

        // Expired/zero countdown must never produce "重置 重置中" or "Reset Resetting"
        XCTAssertEqual(
            QuotaCountdownLabel.resolvedText(
                resetAt: now,
                referenceDate: now,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: .zhHant),
                isLoading: false,
                language: .zhHant
            ),
            "重置中"
        )
        XCTAssertEqual(
            QuotaCountdownLabel.resolvedText(
                resetAt: now.addingTimeInterval(-30),
                referenceDate: now,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: .en),
                isLoading: false,
                language: .en
            ),
            "Resetting"
        )
        XCTAssertEqual(
            QuotaCountdownLabel.resolvedText(
                resetAt: now,
                referenceDate: now,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: .zhHans),
                isLoading: false,
                language: .zhHans
            ),
            "重置中"
        )

        // When background refresh is active and resetAt <= referenceDate, show Updating data...
        XCTAssertEqual(
            QuotaCountdownLabel.resolvedText(
                resetAt: now,
                referenceDate: now,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: .zhHant),
                isLoading: true,
                language: .zhHant
            ),
            GQuotaL10n.string(.uiUpdatingData, language: .zhHant)
        )
        XCTAssertEqual(
            QuotaCountdownLabel.resolvedText(
                resetAt: now.addingTimeInterval(-5),
                referenceDate: now,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: .en),
                isLoading: true,
                language: .en
            ),
            GQuotaL10n.string(.uiUpdatingData, language: .en)
        )

        // Future resetAt retains prefix regardless of isLoading
        XCTAssertEqual(
            QuotaCountdownLabel.resolvedText(
                resetAt: now.addingTimeInterval(2 * 3600 + 14 * 60),
                referenceDate: now,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: .zhHant),
                isLoading: true,
                language: .zhHant
            ),
            "重置 2時 14分"
        )
    }

    func testPbtxtInlineTitleStrippingMarkdownHighlightsAndExtraMarkdownFiles() throws {
        let root = try makeTempDir()

        // 1. Single-line multi-field pbtxt must extract only the quoted title value (excluding last_user_view_time)
        let annDir = root.appendingPathComponent("annotations", isDirectory: true)
        try FileManager.default.createDirectory(at: annDir, withIntermediateDirectories: true)
        let pbtxt = #"title: "Combine Admin-Dist Latest Commits" last_user_view_time:{seconds:1797149020 nanos:123456}"#
        try pbtxt.data(using: .utf8)!.write(to: annDir.appendingPathComponent("sess-inline-pbtxt.pbtxt"))

        let pbtxtMeta = try XCTUnwrap(LocalSessionMetadataResolver.parseSessionFiles(sessionId: "sess-inline-pbtxt", in: root))
        XCTAssertEqual(pbtxtMeta.resolvedTitle, "Combine Admin-Dist Latest Commits")
        XCTAssertFalse(pbtxtMeta.resolvedTitle?.contains("last_user_view_time") ?? true)

        // 2. Extra `.md` artifact (outside task.md / implementation_plan.md / walkthrough.md) is parsed and inline Markdown is stripped
        let brainDir = root.appendingPathComponent("brain/sess-extra-md", isDirectory: true)
        try FileManager.default.createDirectory(at: brainDir, withIntermediateDirectories: true)
        let notesMD = """
        # Release Summary

        Merged latest commits cleanly.

        - **新提交**: `a04e8c6` (`feat(hysteria2): 新增選項`)
        - **變更內容**: 涵蓋 [hysteria-gecko-obfs.js](file:///Users/alice/Projects/repo/hysteria-gecko-obfs.js) 與 [index.js](file:///Users/alice/trunc
        """
        try notesMD.data(using: .utf8)!.write(to: brainDir.appendingPathComponent("notes.md"))

        let extraMeta = try XCTUnwrap(LocalSessionMetadataResolver.parseSessionFiles(sessionId: "sess-extra-md", in: root))
        XCTAssertEqual(extraMeta.resolvedTitle, "Release Summary")
        XCTAssertEqual(extraMeta.highlights, [
            "新提交: a04e8c6 (feat(hysteria2): 新增選項)",
            "變更內容: 涵蓋 hysteria-gecko-obfs.js 與 index.js"
        ])
    }

    func testThreeLayerUnexpectedRefillDetectionAcrossStaleAndRecentWeeklyCycle() {
        let iso = ISO8601DateFormatter()
        let dec20 = iso.date(from: "2026-12-20T10:00:00Z")!
        let dec25Morning = iso.date(from: "2026-12-25T08:00:00Z")!
        let dec25AfterSleep = iso.date(from: "2026-12-25T11:00:00Z")!
        let dec27ResetAt = iso.date(from: "2026-12-27T10:00:00Z")!

        // Layer 1: Same resetAt anchor (still 12/27) even across .stale transition -> .unexpected
        let prevStale = QuotaHistorySample(
            timestamp: dec25Morning,
            geminiFiveHourRemaining: 0.43,
            geminiWeeklyRemaining: 0.43,
            geminiWeeklyResetAt: dec27ResetAt,
            geminiDataSource: .stale,
            antigravityFiveHourRemaining: 0.80,
            antigravityWeeklyRemaining: 0.80
        )
        let currRecovered = QuotaHistorySample(
            timestamp: dec25AfterSleep,
            geminiFiveHourRemaining: 1.0,
            geminiWeeklyRemaining: 1.0,
            geminiWeeklyResetAt: dec27ResetAt,
            geminiDataSource: .accountSession,
            antigravityFiveHourRemaining: 0.80,
            antigravityWeeklyRemaining: 0.80
        )
        let layer1Events = QuotaResetDetector.detectResets(previous: prevStale, current: currRecovered)
        let weeklyLayer1 = layer1Events.first { $0.service == .gemini && $0.window == .weekly }
        XCTAssertEqual(weeklyLayer1?.kind, .unexpected)

        // Layer 2: Previous resetAt missing, but current resetAt only ~2 days out (< 6.5 days) -> .unexpected
        let prevNoAnchor = QuotaHistorySample(
            timestamp: dec25Morning,
            geminiFiveHourRemaining: 0.40,
            geminiWeeklyRemaining: 0.40,
            geminiWeeklyResetAt: nil,
            geminiDataSource: .accountSession,
            antigravityFiveHourRemaining: 0.80,
            antigravityWeeklyRemaining: 0.80
        )
        let layer2Events = QuotaResetDetector.detectResets(previous: prevNoAnchor, current: currRecovered)
        let weeklyLayer2 = layer2Events.first { $0.service == .gemini && $0.window == .weekly }
        XCTAssertEqual(weeklyLayer2?.kind, .unexpected)

        // Layer 3: Both resetAts missing, but previous scheduled weekly reset was 5 days ago (< 6.5 days) -> .unexpected
        let dec20Scheduled = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: dec20,
            previousRemainingRatio: 0.12,
            newRemainingRatio: 1.0,
            expectedResetAt: dec20,
            kind: .scheduled
        )
        let currNoAnchor = QuotaHistorySample(
            timestamp: dec25AfterSleep,
            geminiFiveHourRemaining: 1.0,
            geminiWeeklyRemaining: 1.0,
            geminiWeeklyResetAt: nil,
            geminiDataSource: .accountSession,
            antigravityFiveHourRemaining: 0.80,
            antigravityWeeklyRemaining: 0.80
        )
        let layer3Events = QuotaResetDetector.detectResets(
            previous: prevNoAnchor,
            current: currNoAnchor,
            recentResetEvents: [dec20Scheduled]
        )
        let weeklyLayer3 = layer3Events.first { $0.service == .gemini && $0.window == .weekly }
        XCTAssertEqual(weeklyLayer3?.kind, .unexpected)
    }

    func testHistoricalReconciliationBurndownPreservationAndLatestWeeklyGuard() throws {
        let iso = ISO8601DateFormatter()
        let dec20 = iso.date(from: "2026-12-20T10:00:00Z")!
        let dec22 = iso.date(from: "2026-12-22T12:00:00Z")!
        let dec25 = iso.date(from: "2026-12-25T11:00:00Z")!
        let dec26 = iso.date(from: "2026-12-26T09:00:00Z")!
        let dec27 = iso.date(from: "2026-12-27T10:00:00Z")!

        let event20 = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: dec20,
            previousRemainingRatio: 0.15,
            newRemainingRatio: 1.0,
            expectedResetAt: dec20,
            kind: .scheduled
        )
        // Misclassified as .scheduled on Dec 25 (only 5 days after Dec 20)
        let misclassified25 = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: dec25,
            previousRemainingRatio: 0.43,
            newRemainingRatio: 1.0,
            expectedResetAt: dec27,
            kind: .scheduled
        )

        let tempDir = try makeTempDir()
        let store = UsageHistoryStore(baseDirectoryURL: tempDir)
        try store.recordResetEvents([event20, misclassified25], referenceDate: dec26)

        let bundle = QuotaSnapshotBundle(
            gemini: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.90, resetAt: dec26.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.95, resetAt: dec27, windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .accountSession,
                syncedAt: dec26,
                sourceDevice: "Mac"
            ),
            antigravity: .unauthenticated(service: .antigravity, now: dec26, device: "Mac"),
            isSignedIn: true,
            updatedAt: dec26
        )

        // Loading with bundle reconciles Dec 25 from .scheduled -> .unexpected and persists it
        let loaded = store.resetEvents(in: .all, currentBundle: bundle, referenceDate: dec26)
        let reconciled25 = try XCTUnwrap(loaded.first { $0.id == misclassified25.id })
        XCTAssertEqual(reconciled25.kind, .unexpected)
        XCTAssertEqual(reconciled25.detectedAt, dec25)

        // Latest weekly reset ignores Dec 25 (.unexpected) and preserves Dec 20 (.scheduled)
        let latest = QuotaResetDetector.latestWeeklyResetEvent(for: .gemini, from: loaded)
        XCTAssertEqual(latest?.id, event20.id)

        // Burndown series keeps full Dec 20 -> Dec 27 curve and attaches Dec 25 unexpectedRefillEvents
        let sample22 = QuotaHistorySample(
            timestamp: dec22,
            geminiFiveHourRemaining: 0.70,
            geminiWeeklyRemaining: 0.65,
            geminiWeeklyResetAt: dec27,
            geminiDataSource: .accountSession,
            antigravityFiveHourRemaining: nil,
            antigravityWeeklyRemaining: nil
        )
        let series = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: bundle.gemini,
            quotaSamples: [sample22],
            resetEvents: loaded,
            referenceDate: dec26
        ))
        XCTAssertEqual(series.effectiveStart, dec20)
        XCTAssertTrue(series.points.contains { $0.timestamp == dec22 })
        XCTAssertEqual(series.unexpectedRefillEvents.map(\.id), [misclassified25.id])
    }

    func testLegacyResetEventsDecodeAndCorruptedFileBackupProtection() throws {
        let tempDir = try makeTempDir()
        let resetURL = tempDir.appendingPathComponent("reset_events.json", isDirectory: false)

        // 1. Legacy JSON decoding compatibility (without unexpected fields)
        let legacyJSON = """
        [
          {
            "id": "11111111-1111-1111-1111-111111111111",
            "service": "gemini",
            "window": "weekly",
            "detectedAt": "2026-12-20T10:00:00Z",
            "previousRemainingRatio": 0.25,
            "newRemainingRatio": 1.0,
            "kind": "scheduled"
          }
        ]
        """
        try legacyJSON.data(using: .utf8)!.write(to: resetURL)
        let store = UsageHistoryStore(baseDirectoryURL: tempDir)
        let decoded = store.resetEvents(in: .all, referenceDate: ISO8601DateFormatter().date(from: "2026-12-26T00:00:00Z")!)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.kind, .scheduled)

        // 2. Corrupted JSON triggers automatic `.corrupted-*.bak` backup before returning empty
        let corruptDir = try makeTempDir()
        let corruptURL = corruptDir.appendingPathComponent("reset_events.json", isDirectory: false)
        try "{ not valid json".data(using: .utf8)!.write(to: corruptURL)
        let corruptStore = UsageHistoryStore(baseDirectoryURL: corruptDir)
        let emptyResult = corruptStore.resetEvents(in: .all, referenceDate: Date())
        XCTAssertTrue(emptyResult.isEmpty)

        let files = try FileManager.default.contentsOfDirectory(atPath: corruptDir.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("reset_events.json.corrupted-") && $0.hasSuffix(".bak") })
    }

    func testCloudFolderSyncMergeSanitizationAndFriendlyPaths() throws {
        // Friendly path formatting
        XCTAssertEqual(
            CloudFolderSyncManager.formatFriendlyPath(for: "/Users/alice/Library/Mobile Documents/com~apple~CloudDocs/GQuota"),
            "iCloud Drive / GQuota"
        )
        XCTAssertEqual(
            CloudFolderSyncManager.formatFriendlyPath(for: "/Users/alice/Library/CloudStorage/GoogleDrive-alice@gmail.com/My Drive/GQuota"),
            "Google Drive / My Drive/GQuota"
        )
        XCTAssertEqual(
            CloudFolderSyncManager.formatFriendlyPath(for: "/Users/alice/Library/CloudStorage/OneDrive-Personal/GQuota"),
            "OneDrive / GQuota"
        )
        XCTAssertEqual(
            CloudFolderSyncManager.formatFriendlyPath(for: "/Users/alice/Dropbox/GQuota"),
            "Dropbox / GQuota"
        )

        let iso = ISO8601DateFormatter()
        let now = iso.date(from: "2026-12-25T12:00:00Z")!
        let earlier = iso.date(from: "2026-12-20T10:00:00Z")!

        let localDir = try makeTempDir()
        let syncDir = try makeTempDir()
        let localStore = UsageHistoryStore(baseDirectoryURL: localDir)

        let localSession = SessionTokenRecord(
            sessionId: "sess-1",
            startedAt: earlier,
            endedAt: earlier.addingTimeInterval(300),
            projectName: "/Users/alice/Projects/SecretApp",
            modelName: "gemini-2.5-pro",
            inputTokens: 1000,
            outputTokens: 500,
            estimatedCostUSD: 0.05,
            sessionTitle: "Private Title",
            sessionSummary: "Private Summary",
            contentHighlights: ["Secret bullet"]
        )
        try localStore.saveSessions([localSession], referenceDate: now)

        let remotePayload = CloudSyncPayload(
            updatedAt: now.addingTimeInterval(-60),
            resetEvents: [
                QuotaResetEvent(
                    service: .gemini,
                    window: .weekly,
                    detectedAt: earlier,
                    previousRemainingRatio: 0.2,
                    newRemainingRatio: 1.0,
                    kind: .scheduled
                )
            ],
            quotaSamples: [
                QuotaHistorySample(
                    timestamp: earlier,
                    geminiFiveHourRemaining: 0.5,
                    geminiWeeklyRemaining: 0.8,
                    antigravityFiveHourRemaining: 0.6,
                    antigravityWeeklyRemaining: 0.9
                )
            ],
            sessions: [
                SessionTokenRecord(
                    sessionId: "sess-1",
                    startedAt: earlier,
                    endedAt: earlier.addingTimeInterval(600),
                    projectName: "SecretApp",
                    modelName: "gemini-2.5-pro",
                    inputTokens: 2000,
                    outputTokens: 800,
                    estimatedCostUSD: 0.10
                )
            ],
            archiveDailyFallback: []
        )
        let syncFileURL = syncDir.appendingPathComponent(CloudFolderSyncManager.syncFileName)
        try QuotaSnapshot.makeJSONEncoder().encode(remotePayload).write(to: syncFileURL)

        let defaults = UserDefaults(suiteName: "GQuotaCloudSyncTest-\(UUID().uuidString)")!
        let manager = CloudFolderSyncManager(userDefaults: defaults)
        try manager.sync(withFolderURL: syncDir, historyStore: localStore, referenceDate: now)

        // Merged remote file must be sanitized (no private title/summary/path)
        let rawMerged = try String(contentsOf: syncFileURL, encoding: .utf8)
        XCTAssertFalse(rawMerged.contains("Private Title"))
        XCTAssertFalse(rawMerged.contains("Private Summary"))
        XCTAssertFalse(rawMerged.contains("/Users/alice"))

        // Local store gets merged higher-token session AND preserves local title/summary
        let mergedSessions = localStore.sessions(in: .all, referenceDate: now)
        XCTAssertEqual(mergedSessions.count, 1)
        XCTAssertEqual(mergedSessions.first?.totalTokens, 2800)
        XCTAssertEqual(mergedSessions.first?.sessionTitle, "Private Title")
        XCTAssertEqual(localStore.resetEvents(in: .all, referenceDate: now).count, 1)
        XCTAssertEqual(localStore.quotaSamples(in: .all, referenceDate: now).count, 1)
    }

    func testCloudSyncProviderDefaultPickerDirectories() throws {
        let fm = FileManager.default
        let homeEmpty = try makeTempDir()

        // 1. iCloud Drive missing -> fallback to home (detected = false)
        let iCloudMissing = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .iCloudDrive, homeDirectoryURL: homeEmpty)
        XCTAssertEqual(iCloudMissing.url.standardizedFileURL, homeEmpty.standardizedFileURL)
        XCTAssertFalse(iCloudMissing.detected)
        XCTAssertEqual(
            CloudFolderSyncManager.defaultPickerDirectoryURL(homeDirectoryURL: homeEmpty).standardizedFileURL,
            homeEmpty.standardizedFileURL
        )

        // 2. Google Drive missing (no CloudStorage) -> fallback to home (detected = false)
        let gDriveMissing = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeEmpty)
        XCTAssertEqual(gDriveMissing.url.standardizedFileURL, homeEmpty.standardizedFileURL)
        XCTAssertFalse(gDriveMissing.detected)

        // 3. Custom missing CloudStorage -> fallback to home (detected = true)
        let customMissing = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .custom, homeDirectoryURL: homeEmpty)
        XCTAssertEqual(customMissing.url.standardizedFileURL, homeEmpty.standardizedFileURL)
        XCTAssertTrue(customMissing.detected)

        // 4. iCloud Drive present without GQuota -> com~apple~CloudDocs
        let homeICloud = try makeTempDir()
        let iCloudDocs = homeICloud
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        try fm.createDirectory(at: iCloudDocs, withIntermediateDirectories: true)
        let iCloudRoot = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .iCloudDrive, homeDirectoryURL: homeICloud)
        XCTAssertEqual(iCloudRoot.url.standardizedFileURL, iCloudDocs.standardizedFileURL)
        XCTAssertTrue(iCloudRoot.detected)

        // 5. iCloud Drive present with GQuota -> com~apple~CloudDocs/GQuota
        let iCloudGQuota = iCloudDocs.appendingPathComponent("GQuota", isDirectory: true)
        try fm.createDirectory(at: iCloudGQuota, withIntermediateDirectories: true)
        let iCloudSubdir = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .iCloudDrive, homeDirectoryURL: homeICloud)
        XCTAssertEqual(iCloudSubdir.url.standardizedFileURL, iCloudGQuota.standardizedFileURL)
        XCTAssertTrue(iCloudSubdir.detected)
        XCTAssertEqual(
            CloudFolderSyncManager.defaultPickerDirectoryURL(homeDirectoryURL: homeICloud).standardizedFileURL,
            iCloudGQuota.standardizedFileURL
        )

        // 6. Google Drive in CloudStorage with My Drive (no GQuota) + custom prefers CloudStorage
        let homeGDriveEN = try makeTempDir()
        let cloudStorageEN = homeGDriveEN.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let myDriveEN = cloudStorageEN.appendingPathComponent("GoogleDrive-bob@gmail.com/My Drive", isDirectory: true)
        let myDriveENOther = cloudStorageEN.appendingPathComponent("GoogleDrive-alice@gmail.com/My Drive", isDirectory: true)
        try fm.createDirectory(at: myDriveEN, withIntermediateDirectories: true)
        try fm.createDirectory(at: myDriveENOther, withIntermediateDirectories: true)

        let gDriveEN = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeGDriveEN)
        XCTAssertEqual(gDriveEN.url.standardizedFileURL, myDriveENOther.standardizedFileURL)
        XCTAssertTrue(gDriveEN.detected)

        let customWithCloudStorage = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .custom, homeDirectoryURL: homeGDriveEN)
        XCTAssertEqual(customWithCloudStorage.url.standardizedFileURL, cloudStorageEN.standardizedFileURL)
        XCTAssertTrue(customWithCloudStorage.detected)

        // 7. Google Drive with existing GQuota subdir under My Drive
        let gDriveENGQuota = myDriveENOther.appendingPathComponent("GQuota", isDirectory: true)
        try fm.createDirectory(at: gDriveENGQuota, withIntermediateDirectories: true)
        let gDriveENSubdir = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeGDriveEN)
        XCTAssertEqual(gDriveENSubdir.url.standardizedFileURL, gDriveENGQuota.standardizedFileURL)
        XCTAssertTrue(gDriveENSubdir.detected)

        // 8. Google Drive with localized 我的雲端硬碟 and existing GQuota
        let homeGDriveZH = try makeTempDir()
        let myDriveZH = homeGDriveZH.appendingPathComponent("Library/CloudStorage/GoogleDrive-user@gmail.com/我的雲端硬碟", isDirectory: true)
        try fm.createDirectory(at: myDriveZH, withIntermediateDirectories: true)
        let gDriveZH = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeGDriveZH)
        XCTAssertEqual(gDriveZH.url.standardizedFileURL, myDriveZH.standardizedFileURL)
        XCTAssertTrue(gDriveZH.detected)

        let gDriveZHGQuota = myDriveZH.appendingPathComponent("GQuota", isDirectory: true)
        try fm.createDirectory(at: gDriveZHGQuota, withIntermediateDirectories: true)
        let gDriveZHSubdir = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeGDriveZH)
        XCTAssertEqual(gDriveZHSubdir.url.standardizedFileURL, gDriveZHGQuota.standardizedFileURL)
        XCTAssertTrue(gDriveZHSubdir.detected)

        // 9. Legacy ~/Google Drive fallback
        let homeLegacy = try makeTempDir()
        let legacyGDrive = homeLegacy.appendingPathComponent("Google Drive", isDirectory: true)
        try fm.createDirectory(at: legacyGDrive, withIntermediateDirectories: true)
        let gDriveLegacy = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeLegacy)
        XCTAssertEqual(gDriveLegacy.url.standardizedFileURL, legacyGDrive.standardizedFileURL)
        XCTAssertTrue(gDriveLegacy.detected)

        // 10. CloudStorage exists without Google Drive -> fallback to CloudStorage (detected = false)
        let homeNoGDrive = try makeTempDir()
        let emptyCloudStorage = homeNoGDrive.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        try fm.createDirectory(at: emptyCloudStorage, withIntermediateDirectories: true)
        let gDriveFallbackCS = CloudFolderSyncManager.defaultPickerDirectoryURL(for: .googleDrive, homeDirectoryURL: homeNoGDrive)
        XCTAssertEqual(gDriveFallbackCS.url.standardizedFileURL, emptyCloudStorage.standardizedFileURL)
        XCTAssertFalse(gDriveFallbackCS.detected)
    }

    func testDelayedWeeklyResetReconciliationAndBidirectionalCorrection() {
        let iso = ISO8601DateFormatter()
        let dec20 = iso.date(from: "2026-12-20T10:09:00+08:00")!
        let dec20Expected = iso.date(from: "2026-12-20T08:30:00+08:00")!
        let dec25 = iso.date(from: "2026-12-25T08:16:00+08:00")!
        let dec27Expected = iso.date(from: "2026-12-27T08:30:00+08:00")!
        let dec27 = iso.date(from: "2026-12-27T10:02:00+08:00")!
        let dec27SecondInGrace = iso.date(from: "2026-12-27T14:00:00+08:00")!
        let dec29MidCycle = iso.date(from: "2026-12-29T10:00:00+08:00")!
        let jan03CycleEnd = iso.date(from: "2027-01-03T08:30:00+08:00")!
        let now = iso.date(from: "2026-12-30T14:54:00+08:00")!

        let bundle = QuotaSnapshotBundle(
            gemini: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.9, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.72, resetAt: jan03CycleEnd, windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .localCache,
                syncedAt: now,
                sourceDevice: "Mac"
            ),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            isSignedIn: true,
            updatedAt: now
        )

        let id20 = UUID()
        let id25 = UUID()
        let id27 = UUID()
        let id27Dup = UUID()
        let id29 = UUID()

        let input: [QuotaResetEvent] = [
            QuotaResetEvent(
                id: id20,
                service: .gemini,
                window: .weekly,
                detectedAt: dec20,
                previousRemainingRatio: 0.25,
                newRemainingRatio: 1.0,
                expectedResetAt: dec20Expected,
                kind: .scheduled
            ),
            QuotaResetEvent(
                id: id25,
                service: .gemini,
                window: .weekly,
                detectedAt: dec25,
                previousRemainingRatio: 0.43,
                newRemainingRatio: 1.0,
                expectedResetAt: dec27Expected,
                kind: .scheduled // Intentionally misclassified to verify downgrade remains enforced
            ),
            QuotaResetEvent(
                id: id27,
                service: .gemini,
                window: .weekly,
                detectedAt: dec27,
                previousRemainingRatio: 0.78,
                newRemainingRatio: 0.97,
                expectedResetAt: dec27Expected,
                kind: .unexpected // Previously misclassified false positive
            ),
            QuotaResetEvent(
                id: id27Dup,
                service: .gemini,
                window: .weekly,
                detectedAt: dec27SecondInGrace,
                previousRemainingRatio: 0.50,
                newRemainingRatio: 1.0,
                expectedResetAt: nil,
                kind: .unexpected
            ),
            QuotaResetEvent(
                id: id29,
                service: .gemini,
                window: .weekly,
                detectedAt: dec29MidCycle,
                previousRemainingRatio: 0.40,
                newRemainingRatio: 1.0,
                expectedResetAt: nil,
                kind: .scheduled
            )
        ]

        let reconciled = QuotaResetDetector.reconcileHistoricalWeeklyEvents(
            input,
            currentBundle: bundle,
            referenceDate: now
        )
        let byID = Dictionary(uniqueKeysWithValues: reconciled.map { ($0.id, $0) })

        XCTAssertEqual(byID[id20]?.kind, .scheduled)
        XCTAssertEqual(byID[id25]?.kind, .unexpected)
        XCTAssertEqual(byID[id27]?.kind, .scheduled)
        XCTAssertEqual(byID[id27]?.detectedAt, dec27)
        XCTAssertEqual(byID[id27]?.previousRemainingRatio, 0.78)
        XCTAssertEqual(byID[id27]?.newRemainingRatio, 0.97)
        XCTAssertEqual(byID[id27]?.expectedResetAt, dec27Expected)
        XCTAssertEqual(byID[id27Dup]?.kind, .unexpected)
        XCTAssertEqual(byID[id29]?.kind, .unexpected)

        // Idempotency check
        let reconciledAgain = QuotaResetDetector.reconcileHistoricalWeeklyEvents(
            reconciled,
            currentBundle: bundle,
            referenceDate: now
        )
        XCTAssertEqual(reconciledAgain, reconciled)
    }

    func testCloudFolderSyncMergeReconcilesRemoteMisclassifiedDelayedWeeklyReset() {
        let iso = ISO8601DateFormatter()
        let dec20 = iso.date(from: "2026-12-20T10:09:00+08:00")!
        let dec25 = iso.date(from: "2026-12-25T08:16:00+08:00")!
        let dec27Expected = iso.date(from: "2026-12-27T08:30:00+08:00")!
        let dec27 = iso.date(from: "2026-12-27T10:02:00+08:00")!
        let jan03CycleEnd = iso.date(from: "2027-01-03T08:30:00+08:00")!
        let now = iso.date(from: "2026-12-30T14:54:00+08:00")!

        let bundle = QuotaSnapshotBundle(
            gemini: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.9, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.72, resetAt: jan03CycleEnd, windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .localCache,
                syncedAt: now,
                sourceDevice: "Mac"
            ),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            isSignedIn: true,
            updatedAt: now
        )

        let localPayload = CloudSyncPayload(
            updatedAt: now,
            resetEvents: [
                QuotaResetEvent(
                    service: .gemini,
                    window: .weekly,
                    detectedAt: dec20,
                    previousRemainingRatio: 0.25,
                    newRemainingRatio: 1.0,
                    expectedResetAt: nil,
                    kind: .scheduled
                ),
                QuotaResetEvent(
                    service: .gemini,
                    window: .weekly,
                    detectedAt: dec27,
                    previousRemainingRatio: 0.78,
                    newRemainingRatio: 0.97,
                    expectedResetAt: nil,
                    kind: .scheduled
                )
            ]
        )

        let remotePayload = CloudSyncPayload(
            updatedAt: now.addingTimeInterval(-3600),
            resetEvents: [
                QuotaResetEvent(
                    service: .gemini,
                    window: .weekly,
                    detectedAt: dec25,
                    previousRemainingRatio: 0.43,
                    newRemainingRatio: 1.0,
                    expectedResetAt: dec27Expected,
                    kind: .unexpected
                ),
                QuotaResetEvent(
                    service: .gemini,
                    window: .weekly,
                    detectedAt: dec27,
                    previousRemainingRatio: 0.78,
                    newRemainingRatio: 0.97,
                    expectedResetAt: dec27Expected,
                    kind: .unexpected
                )
            ]
        )

        let merged = CloudFolderSyncManager.merge(
            local: localPayload,
            remote: remotePayload,
            currentBundle: bundle,
            referenceDate: now
        )

        let event20 = merged.resetEvents.first { $0.detectedAt == dec20 }
        let event25 = merged.resetEvents.first { $0.detectedAt == dec25 }
        let event27 = merged.resetEvents.first { $0.detectedAt == dec27 }

        XCTAssertEqual(event20?.kind, .scheduled)
        XCTAssertEqual(event25?.kind, .unexpected)
        XCTAssertEqual(event27?.kind, .scheduled)
        XCTAssertEqual(event27?.expectedResetAt, dec27Expected)
    }

    func testResetTimelineDisplayRatioAndObservedTooltip() {
        let now = Date()
        let scheduledPartial = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: now,
            previousRemainingRatio: 0.78,
            newRemainingRatio: 0.97,
            kind: .scheduled
        )
        XCTAssertEqual(DashboardQuotasResetsView.resolvedDisplayedNewRatio(for: scheduledPartial), 1.0)
        XCTAssertEqual(
            DashboardQuotasResetsView.observedRatioTooltip(for: scheduledPartial, language: .zhHant),
            "偵測時已消耗部分額度，實際觀測剩餘 97%"
        )

        let scheduledFull = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: now,
            previousRemainingRatio: 0.20,
            newRemainingRatio: 1.0,
            kind: .scheduled
        )
        XCTAssertEqual(DashboardQuotasResetsView.resolvedDisplayedNewRatio(for: scheduledFull), 1.0)
        XCTAssertNil(DashboardQuotasResetsView.observedRatioTooltip(for: scheduledFull, language: .zhHant))

        let unexpectedPartial = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: now,
            previousRemainingRatio: 0.43,
            newRemainingRatio: 0.97,
            kind: .unexpected
        )
        XCTAssertEqual(DashboardQuotasResetsView.resolvedDisplayedNewRatio(for: unexpectedPartial), 0.97)
        XCTAssertNil(DashboardQuotasResetsView.observedRatioTooltip(for: unexpectedPartial, language: .zhHant))
    }

    func testWeeklyBurndownIgnoresUnexpectedRefillPushedResetAtAndPreservesPerUserCycle() throws {
        let iso = ISO8601DateFormatter()

        // User A (Antigravity): scheduled weekly reset on Dec 27 10:02 (+08:00) -> normal cycle ends Jan 03 10:02
        let dec27 = iso.date(from: "2026-12-27T10:02:00+08:00")!
        let dec29SampleTime = iso.date(from: "2026-12-29T18:00:00+08:00")!
        let jan01SampleTime = iso.date(from: "2027-01-01T20:00:00+08:00")!
        let jan02Refill = iso.date(from: "2027-01-02T08:27:00+08:00")!
        let jan02Now = iso.date(from: "2027-01-02T08:33:00+08:00")!
        let jan03NormalEnd = dec27.addingTimeInterval(QuotaWindow.weeklyDuration) // 2027-01-03 10:02
        let jan09PushedEnd = jan02Refill.addingTimeInterval(QuotaWindow.weeklyDuration) // 2027-01-09 08:27

        let userAScheduled = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: dec27,
            previousRemainingRatio: 0.78,
            newRemainingRatio: 1.0,
            expectedResetAt: nil,
            kind: .scheduled
        )
        let userAUnexpected = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: jan02Refill,
            previousRemainingRatio: 0.73,
            newRemainingRatio: 1.0,
            expectedResetAt: nil,
            kind: .unexpected
        )
        let userASamples: [QuotaHistorySample] = [
            QuotaHistorySample(
                timestamp: dec29SampleTime,
                geminiFiveHourRemaining: 0.9,
                geminiWeeklyRemaining: 0.9,
                antigravityFiveHourRemaining: 0.8,
                antigravityWeeklyRemaining: 0.85,
                antigravityWeeklyResetAt: jan03NormalEnd
            ),
            QuotaHistorySample(
                timestamp: jan01SampleTime,
                geminiFiveHourRemaining: 0.8,
                geminiWeeklyRemaining: 0.8,
                antigravityFiveHourRemaining: 0.6,
                antigravityWeeklyRemaining: 0.73,
                antigravityWeeklyResetAt: jan03NormalEnd
            )
        ]
        let userAPushedSnapshot = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 1.0, resetAt: jan02Now.addingTimeInterval(5 * 3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 1.0, resetAt: jan09PushedEnd, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: jan02Now,
            sourceDevice: "Mac"
        )

        let seriesA = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .antigravity,
            currentSnapshot: userAPushedSnapshot,
            quotaSamples: userASamples,
            resetEvents: [userAScheduled, userAUnexpected],
            referenceDate: jan02Now
        ))
        XCTAssertEqual(seriesA.cycleStart, dec27)
        XCTAssertEqual(seriesA.cycleEnd, jan03NormalEnd)
        XCTAssertEqual(seriesA.effectiveStart, dec27)
        XCTAssertTrue(seriesA.points.contains { $0.timestamp == dec29SampleTime })
        XCTAssertTrue(seriesA.points.contains { $0.timestamp == jan01SampleTime })
        XCTAssertEqual(seriesA.unexpectedRefillEvents.map(\.id), [userAUnexpected.id])
        XCTAssertGreaterThan(seriesA.paceDeltaPercent, 80.0)

        // User B (independent per-user/per-service schedule): Gemini scheduled on Dec 29 12:36 -> normal cycle ends Jan 05 12:36
        let dec29Scheduled = iso.date(from: "2026-12-29T12:36:00+08:00")!
        let jan05NormalEnd = dec29Scheduled.addingTimeInterval(QuotaWindow.weeklyDuration)
        let userBScheduled = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: dec29Scheduled,
            previousRemainingRatio: 0.55,
            newRemainingRatio: 1.0,
            expectedResetAt: nil,
            kind: .scheduled
        )
        let userBUnexpected = QuotaResetEvent(
            service: .gemini,
            window: .weekly,
            detectedAt: jan02Refill,
            previousRemainingRatio: 0.70,
            newRemainingRatio: 1.0,
            expectedResetAt: nil,
            kind: .unexpected
        )
        let userBPushedSnapshot = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 1.0, resetAt: jan02Now.addingTimeInterval(5 * 3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 1.0, resetAt: jan09PushedEnd, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: jan02Now,
            sourceDevice: "Mac"
        )
        let seriesB = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .gemini,
            currentSnapshot: userBPushedSnapshot,
            quotaSamples: [],
            resetEvents: [userAScheduled, userAUnexpected, userBScheduled, userBUnexpected],
            referenceDate: jan02Now
        ))
        XCTAssertEqual(seriesB.cycleStart, dec29Scheduled)
        XCTAssertEqual(seriesB.cycleEnd, jan05NormalEnd)
        XCTAssertEqual(seriesB.unexpectedRefillEvents.map(\.id), [userBUnexpected.id])

        // Fresh-install fallback: no prior .scheduled event recorded yet, only .unexpected with expectedResetAt = Jan 03
        let freshInstallUnexpected = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: jan02Refill,
            previousRemainingRatio: 0.73,
            newRemainingRatio: 1.0,
            expectedResetAt: jan03NormalEnd,
            kind: .unexpected
        )
        let freshSeries = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .antigravity,
            currentSnapshot: userAPushedSnapshot,
            quotaSamples: userASamples,
            resetEvents: [freshInstallUnexpected],
            referenceDate: jan02Now
        ))
        XCTAssertEqual(freshSeries.cycleStart, dec27)
        XCTAssertEqual(freshSeries.cycleEnd, jan03NormalEnd)

        // Rollover after normal cycle ends (Jan 03 11:00): naturally advances to Jan 03 – Jan 10
        let jan03AfterEnd = iso.date(from: "2027-01-03T11:00:00+08:00")!
        let jan10NextEnd = jan03NormalEnd.addingTimeInterval(QuotaWindow.weeklyDuration)
        let postRolloverSnapshot = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.95, resetAt: jan03AfterEnd.addingTimeInterval(4 * 3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.98, resetAt: jan10NextEnd, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: jan03AfterEnd,
            sourceDevice: "Mac"
        )
        let postRolloverSeries = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .antigravity,
            currentSnapshot: postRolloverSnapshot,
            quotaSamples: userASamples,
            resetEvents: [userAScheduled, userAUnexpected],
            referenceDate: jan03AfterEnd
        ))
        XCTAssertEqual(postRolloverSeries.cycleStart, jan03NormalEnd)
        XCTAssertEqual(postRolloverSeries.cycleEnd, jan10NextEnd)

        // Layer 3 detector guard: < 6.5d refill after scheduled weekly reset is .unexpected even when live resetAt jumps to now + 7d
        let prevBeforeRefill = QuotaHistorySample(
            timestamp: jan02Refill.addingTimeInterval(-600),
            geminiFiveHourRemaining: 0.9,
            geminiWeeklyRemaining: 0.9,
            antigravityFiveHourRemaining: 0.8,
            antigravityWeeklyRemaining: 0.73,
            antigravityWeeklyResetAt: nil,
            antigravityDataSource: .accountSession
        )
        let currAfterRefill = QuotaHistorySample(
            timestamp: jan02Refill,
            geminiFiveHourRemaining: 0.9,
            geminiWeeklyRemaining: 0.9,
            antigravityFiveHourRemaining: 1.0,
            antigravityWeeklyRemaining: 1.0,
            antigravityWeeklyResetAt: jan09PushedEnd,
            antigravityDataSource: .accountSession
        )
        let detected = QuotaResetDetector.detectResets(
            previous: prevBeforeRefill,
            current: currAfterRefill,
            recentResetEvents: [userAScheduled]
        )
        let weeklyDetected = detected.first { $0.service == .antigravity && $0.window == .weekly }
        XCTAssertEqual(weeklyDetected?.kind, .unexpected)
    }

    func testUnexpectedWeeklyBurstDeduplicationKeepsEarliestEvent() throws {
        let iso = ISO8601DateFormatter()
        let dec25 = iso.date(from: "2026-12-25T08:16:00+08:00")!
        let dec27 = iso.date(from: "2026-12-27T10:02:00+08:00")!
        let jan02First = iso.date(from: "2027-01-02T08:27:00+08:00")!
        let jan02Bounce = iso.date(from: "2027-01-02T09:01:00+08:00")!
        let jan02Gemini = iso.date(from: "2027-01-02T08:30:00+08:00")!

        let eventDec25 = QuotaResetEvent(
            service: .antigravity, window: .weekly, detectedAt: dec25,
            previousRemainingRatio: 0.43, newRemainingRatio: 1.0, kind: .unexpected
        )
        let eventDec27 = QuotaResetEvent(
            service: .antigravity, window: .weekly, detectedAt: dec27,
            previousRemainingRatio: 0.78, newRemainingRatio: 1.0, kind: .scheduled
        )
        let eventJan02First = QuotaResetEvent(
            service: .antigravity, window: .weekly, detectedAt: jan02First,
            previousRemainingRatio: 0.73, newRemainingRatio: 1.0, kind: .unexpected
        )
        let eventJan02Bounce = QuotaResetEvent(
            service: .antigravity, window: .weekly, detectedAt: jan02Bounce,
            previousRemainingRatio: 0.75, newRemainingRatio: 1.0, kind: .unexpected
        )
        let eventJan02Gemini = QuotaResetEvent(
            service: .gemini, window: .weekly, detectedAt: jan02Gemini,
            previousRemainingRatio: 0.60, newRemainingRatio: 1.0, kind: .unexpected
        )

        let reconciled = QuotaResetDetector.reconcileHistoricalWeeklyEvents(
            [eventDec25, eventDec27, eventJan02First, eventJan02Bounce, eventJan02Gemini],
            referenceDate: jan02Bounce
        )

        XCTAssertTrue(reconciled.contains { $0.id == eventDec25.id })
        XCTAssertTrue(reconciled.contains { $0.id == eventDec27.id })
        XCTAssertTrue(reconciled.contains { $0.id == eventJan02First.id })
        XCTAssertFalse(reconciled.contains { $0.id == eventJan02Bounce.id })
        XCTAssertTrue(reconciled.contains { $0.id == eventJan02Gemini.id })

        // Idempotency
        XCTAssertEqual(
            QuotaResetDetector.reconcileHistoricalWeeklyEvents(reconciled, referenceDate: jan02Bounce),
            reconciled
        )
    }

    func testWeeklyBurndownDoesNotShiftBackwardWhenHealthySnapshotMatchesScheduledCycle() throws {
        let iso = ISO8601DateFormatter()
        let dec26DriftedExpected = iso.date(from: "2026-12-26T22:30:00+08:00")!
        let dec27Detected = iso.date(from: "2026-12-27T10:02:00+08:00")!
        let jan02Refill = iso.date(from: "2027-01-02T08:27:00+08:00")!
        let jan02Now = iso.date(from: "2027-01-02T10:46:00+08:00")!
        let jan02DriftedExpected = iso.date(from: "2027-01-02T22:30:00+08:00")!
        let jan03LiveResetAt = iso.date(from: "2027-01-03T09:58:00+08:00")!
        let dec27ExpectedStart = jan03LiveResetAt.addingTimeInterval(-QuotaWindow.weeklyDuration)

        let liveSnapshot = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.98, resetAt: jan02Now.addingTimeInterval(4 * 3600 + 52 * 60), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 1.0, resetAt: jan03LiveResetAt, windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: jan02Now,
            sourceDevice: "Mac"
        )

        // Case A: latestScheduled has a drifted expectedResetAt ~11.5h earlier (12/26 22:30),
        // while live snapshot resetAt (01/03 09:58) already aligns with detectedAt + 7d (01/03 10:02).
        let scheduledWithDriftedExpected = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: dec27Detected,
            previousRemainingRatio: 0.78,
            newRemainingRatio: 1.0,
            expectedResetAt: dec26DriftedExpected,
            kind: .scheduled
        )
        let unexpectedWithDriftedExpected = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: jan02Refill,
            previousRemainingRatio: 0.73,
            newRemainingRatio: 1.0,
            expectedResetAt: jan02DriftedExpected,
            kind: .unexpected
        )
        let seriesA = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .antigravity,
            currentSnapshot: liveSnapshot,
            quotaSamples: [],
            resetEvents: [scheduledWithDriftedExpected, unexpectedWithDriftedExpected],
            referenceDate: jan02Now
        ))
        XCTAssertEqual(seriesA.cycleStart, dec27ExpectedStart)
        XCTAssertEqual(seriesA.cycleEnd, jan03LiveResetAt)

        // Case B: latestScheduled has nil expectedResetAt, must NOT fall through to Step 2
        // and let unexpectedWithDriftedExpected pull cycleEnd backward to 01/02.
        let scheduledNilExpected = QuotaResetEvent(
            service: .antigravity,
            window: .weekly,
            detectedAt: dec27Detected,
            previousRemainingRatio: 0.78,
            newRemainingRatio: 1.0,
            expectedResetAt: nil,
            kind: .scheduled
        )
        let seriesB = try XCTUnwrap(WeeklyQuotaBurndownCalculator.buildSeries(
            for: .antigravity,
            currentSnapshot: liveSnapshot,
            quotaSamples: [],
            resetEvents: [scheduledNilExpected, unexpectedWithDriftedExpected],
            referenceDate: jan02Now
        ))
        XCTAssertEqual(seriesB.cycleStart, dec27ExpectedStart)
        XCTAssertEqual(seriesB.cycleEnd, jan03LiveResetAt)
    }
}
