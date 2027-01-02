import XCTest
import SwiftUI
import AppKit
@testable import GQuotaCore
@testable import GQuotaUI

final class PreviewRendererTests: XCTestCase {
    @MainActor
    func testRenderHeadlessPreviewPNGs() throws {
        let previewsDir = Self.resolvePreviewsDirectory()
        try FileManager.default.createDirectory(at: previewsDir, withIntermediateDirectories: true)

        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:00:00Z")!

        // Style A sample bundle (matches visual spec: Gemini 78%/64%, AGY 42%/85%)
        let ringsBundleLight = makeRingsSampleBundle(now: now, theme: .light)
        let ringsBundleDark = makeRingsSampleBundle(now: now, theme: .dark)

        try renderPNG(
            StyleACompactMediumView(bundle: ringsBundleLight, referenceDate: now)
                .frame(width: 360, height: 176)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_a_rings_medium_light.png")
        )
        try renderPNG(
            StyleACompactMediumView(bundle: ringsBundleDark, referenceDate: now)
                .frame(width: 360, height: 176)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_a_rings_medium_dark.png")
        )
        try renderPNG(
            StyleADetailedLargeView(bundle: ringsBundleLight, referenceDate: now)
                .frame(width: 360, height: 356)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_a_rings_large_light.png")
        )
        try renderPNG(
            StyleADetailedLargeView(bundle: ringsBundleDark, referenceDate: now)
                .frame(width: 360, height: 356)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_a_rings_large_dark.png")
        )

        // Style B sample bundle (matches visual spec: Gemini 82%/58%, AGY 35%/74%)
        let barsBundleLight = makeBarsSampleBundle(now: now, theme: .light, mode: .remaining)
        let barsBundleDark = makeBarsSampleBundle(now: now, theme: .dark, mode: .remaining)
        let barsBundleUsed = makeBarsSampleBundle(now: now, theme: .light, mode: .used)

        try renderPNG(
            StyleBWidgetView(bundle: barsBundleLight, referenceDate: now)
                .frame(width: 356, height: 274)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_b_bars_widget_light.png")
        )
        try renderPNG(
            StyleBWidgetView(bundle: barsBundleDark, referenceDate: now)
                .frame(width: 356, height: 274)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_b_bars_widget_dark.png")
        )
        try renderPNG(
            StyleBWidgetView(bundle: barsBundleUsed, referenceDate: now)
                .frame(width: 356, height: 274)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_b_bars_widget_used_mode_light.png")
        )

        // Menu Bar Popover Light / Dark / Rings / Unauthenticated / Session Expired (English)
        try renderPNG(
            MenuBarPopoverContentView(bundle: barsBundleLight, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_light.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: barsBundleDark, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_dark.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: ringsBundleLight, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_rings_light.png")
        )

        // Localized Menu Bar Popover Previews (zh-Hant & zh-Hans)
        let barsBundleLightZhHant = makeBarsSampleBundle(
            now: now,
            theme: .light,
            mode: .remaining,
            accountLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant)
        )
        let barsBundleLightZhHans = makeBarsSampleBundle(
            now: now,
            theme: .light,
            mode: .remaining,
            accountLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHans)
        )
        let ringsBundleDarkZhHant = makeRingsSampleBundle(
            now: now,
            theme: .dark,
            accountLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant)
        )
        let ringsBundleDarkZhHans = makeRingsSampleBundle(
            now: now,
            theme: .dark,
            accountLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHans)
        )

        try renderPNG(
            MenuBarPopoverContentView(bundle: barsBundleLightZhHant, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_light_zh_hant.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: barsBundleLightZhHans, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .zhHans),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_light_zh_hans.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: ringsBundleDarkZhHant, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_rings_dark_zh_hant.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: ringsBundleDarkZhHans, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .zhHans),
            to: previewsDir.appendingPathComponent("menubar_popover_rings_dark_zh_hans.png")
        )

        let partialAuthRingsBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: ringsBundleLight.antigravity,
            preferences: WidgetPreferences(style: .rings, theme: .dark, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: false,
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: partialAuthRingsBundle,
                statusMessage: GQuotaL10n.string(.statusSessionExpired, language: .en),
                referenceDate: now,
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_rings_partial_auth_dark.png")
        )

        let unauthBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            preferences: WidgetPreferences(style: .bars, theme: .light, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: false,
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: unauthBundle, referenceDate: now, onOpenDashboard: {})
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_unauthenticated_light.png")
        )

        let expiredBundle = QuotaSnapshotBundle(
            gemini: barsBundleDark.gemini.withDataSource(.authRequired),
            antigravity: barsBundleDark.antigravity.withDataSource(.stale),
            preferences: WidgetPreferences(style: .bars, theme: .dark, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: false,
            statusMessageForPreview: nil,
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: expiredBundle,
                statusMessage: GQuotaL10n.string(.statusSessionExpired, language: .en),
                referenceDate: now,
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_session_expired_dark.png")
        )

        // Spark Ring 18x18 pt template showcase (one ring per simulated macOS menu bar strip)
        let sparkShowcase = makeSparkRingIconOnlySheet()
        try renderPNG(
            sparkShowcase,
            to: previewsDir.appendingPathComponent("spark_ring_light_dark_sheet.png")
        )

        // Spark Ring Icon Only vs. Icon + Percentage comparison sheet (Light & Dark)
        let sparkPercentageShowcase = makeSparkRingPercentageComparisonSheet()
        try renderPNG(
            sparkPercentageShowcase,
            to: previewsDir.appendingPathComponent("spark_ring_percentage_light_dark_sheet.png")
        )

        // Antigravity Degraded (.parseError) Previews (Popover Bars/Rings & Widgets)
        let agyDegradedTokens = LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000)
        let agyDegradedSnap = QuotaSnapshot.parseError(
            service: .antigravity,
            localTokens: agyDegradedTokens,
            now: now,
            device: "MacBook-Pro"
        )
        let agyDegradedBarsZhHant = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "MacBook-Pro"),
            antigravity: agyDegradedSnap,
            preferences: WidgetPreferences(style: .bars, theme: .light, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: false,
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: agyDegradedBarsZhHant,
                statusMessage: GQuotaL10n.string(.statusAgyCreditsOnlyNote, language: .zhHant),
                referenceDate: now,
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_agy_degraded_light_zh_hant.png")
        )

        let agyDegradedRingsZhHant = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "MacBook-Pro"),
            antigravity: agyDegradedSnap,
            preferences: WidgetPreferences(style: .rings, theme: .dark, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: false,
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: agyDegradedRingsZhHant,
                statusMessage: GQuotaL10n.string(.statusAgyCreditsOnlyNote, language: .zhHant),
                referenceDate: now,
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_rings_agy_degraded_dark_zh_hant.png")
        )

        let agyDegradedBarsEn = QuotaSnapshotBundle(
            gemini: barsBundleLight.gemini,
            antigravity: agyDegradedSnap,
            preferences: WidgetPreferences(style: .bars, theme: .light, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .en),
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: agyDegradedBarsEn,
                statusMessage: GQuotaL10n.string(.statusAgyCreditsOnlyNote, language: .en),
                referenceDate: now,
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_agy_degraded_en.png")
        )

        try renderPNG(
            StyleBWidgetView(bundle: agyDegradedBarsEn, referenceDate: now)
                .frame(width: 356, height: 274)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("style_b_bars_widget_agy_degraded_light.png")
        )

        let agyDegradedLargeDark = QuotaSnapshotBundle(
            gemini: ringsBundleDark.gemini,
            antigravity: agyDegradedSnap,
            preferences: WidgetPreferences(style: .rings, theme: .dark, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant),
            updatedAt: now
        )
        try renderPNG(
            StyleADetailedLargeView(bundle: agyDegradedLargeDark, referenceDate: now)
                .frame(width: 360, height: 356)
                .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("style_a_rings_large_agy_degraded_dark.png")
        )

        // Progressive Reveal (first sign-in: Gemini ready, Antigravity still loading)
        let progressiveLoadingBundle = QuotaSnapshotBundle(
            gemini: barsBundleLightZhHant.gemini,
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "MacBook-Pro"),
            preferences: WidgetPreferences(style: .bars, theme: .light, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant),
            updatedAt: now
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: progressiveLoadingBundle,
                isRefreshing: true,
                isRefreshingGemini: false,
                isRefreshingAntigravity: true,
                referenceDate: now,
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_progressive_loading_zh_hant.png")
        )

        // Verify template NSImage generation succeeds cleanly
        let templateImage = SparkRingTemplateRenderer.makeTemplateImage(ratio: 0.75)
        XCTAssertNotNil(templateImage)
        XCTAssertEqual(templateImage?.isTemplate, true)

        // Dashboard Desktop Views (1180x760 deterministic mock data -> .build/previews/)
        let dashLightZhHant = makeDashboardSampleData(now: now, theme: .light, language: .zhHant)
        let dashDarkZhHant = makeDashboardSampleData(now: now, theme: .dark, language: .zhHant)
        let dashLightEn = makeDashboardSampleData(now: now, theme: .light, language: .en)
        let dashLightZhHans = makeDashboardSampleData(now: now, theme: .light, language: .zhHans)
        let dashUnauthLocal = makeDashboardSampleData(now: now, theme: .light, language: .zhHant, authorizedLocal: false)

        try renderPNG(
            DashboardPreviewFrame(data: dashLightZhHant, selection: .overview) {
                DashboardOverviewView(
                    data: dashLightZhHant,
                    initialTrendMode: .dailyBurn,
                    onSignIn: {},
                    onAuthorizeDirectory: {},
                    onOpenQuotasResets: {}
                )
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_overview_light_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashLightZhHant, selection: .overview) {
                DashboardOverviewView(
                    data: dashLightZhHant,
                    initialTrendMode: .breakEven,
                    onSignIn: {},
                    onAuthorizeDirectory: {},
                    onOpenQuotasResets: {}
                )
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_overview_breakeven_light_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashDarkZhHant, selection: .overview) {
                DashboardOverviewView(
                    data: dashDarkZhHant,
                    initialTrendMode: .dailyBurn,
                    onSignIn: {},
                    onAuthorizeDirectory: {},
                    onOpenQuotasResets: {}
                )
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_overview_dark_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashLightZhHant, selection: .quotasResets) {
                DashboardQuotasResetsView(data: dashLightZhHant)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_quotas_resets_light_zh_hant.png")
        )
        let dashUnexpectedRefillZhHant = makeUnexpectedWeeklyRefillDashboardSampleData(now: now, theme: .light, language: .zhHant)
        try renderPNG(
            DashboardPreviewFrame(data: dashUnexpectedRefillZhHant, selection: .quotasResets) {
                DashboardQuotasResetsView(data: dashUnexpectedRefillZhHant)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_quotas_resets_unexpected_refill_light_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashLightZhHant, selection: .sessions) {
                DashboardSessionsView(data: dashLightZhHant)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_sessions_light_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashDarkZhHant, selection: .daily) {
                DashboardDailyView(data: dashDarkZhHant)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_daily_heatmap_dark_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashLightEn, selection: .models) {
                DashboardModelsView(data: dashLightEn)
            }
            .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("dashboard_models_light_en.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashLightZhHans, selection: .projects) {
                DashboardProjectsView(data: dashLightZhHans)
            }
            .environment(\.gquotaLanguage, .zhHans),
            to: previewsDir.appendingPathComponent("dashboard_projects_light_zh_hans.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashDarkZhHant, selection: .monthly) {
                DashboardMonthlyView(data: dashDarkZhHant)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_monthly_dark_zh_hant.png")
        )
        try renderPNG(
            DashboardPreviewFrame(data: dashUnauthLocal, selection: .sessions) {
                DashboardSessionsView(data: dashUnauthLocal)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_unauth_local_dir_light_zh_hant.png")
        )

        // Scenario A: Unauthenticated defaults to Local Mode Overview (no Quotas & Resets entry)
        let unauthLocalBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "MacBook-Pro"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "MacBook-Pro")
                .withLocalTokens(LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000)),
            preferences: WidgetPreferences(style: .bars, theme: .light, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: false,
            updatedAt: now
        )
        let dashUnauthDefault = makeDashboardSampleData(now: now, theme: .light, language: .zhHant, overrideBundle: unauthLocalBundle)
        try renderPNG(
            DashboardPreviewFrame(data: dashUnauthDefault, selection: .overview) {
                DashboardOverviewView(data: dashUnauthDefault)
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_unauth_local_default_light_zh_hant.png")
        )

        // Scenario B1: Signed in + offline (-1005) with cached .stale quotas
        let cachedSyncDate = now.addingTimeInterval(-35 * 60)
        let offlineCachedBundle = QuotaSnapshotBundle(
            gemini: dashLightZhHant.bundle.gemini.withDataSource(.stale),
            antigravity: dashLightZhHant.bundle.antigravity.withDataSource(.stale),
            preferences: dashLightZhHant.bundle.preferences,
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            geminiErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            antigravityErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant),
            updatedAt: cachedSyncDate
        )
        let dashOfflineCached = makeDashboardSampleData(now: now, theme: .light, language: .zhHant, overrideBundle: offlineCachedBundle)
        try renderPNG(
            DashboardPreviewFrame(data: dashOfflineCached, selection: .quotasResets) {
                DashboardQuotasResetsView(data: dashOfflineCached, onRetry: {})
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_quotas_offline_cached_light_zh_hant.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: offlineCachedBundle,
                statusMessage: QuotaErrorFormatter.friendlyMessage(from: "WebKit NSURLErrorDomain (-1005)", language: .zhHant),
                referenceDate: now,
                localSummary: LocalUsagePopoverSummary(todayTokens: 286_000, weekTokens: 3_100_000, thirtyDayCostUSD: 29.98, cacheHitRate: 0.82),
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_offline_cached_light_zh_hant.png")
        )

        // Scenario B2: Signed in + offline (-1005) with NO cached quotas
        let offlineEmptyBundle = QuotaSnapshotBundle(
            gemini: .parseError(service: .gemini, now: now, device: "MacBook-Pro"),
            antigravity: .parseError(
                service: .antigravity,
                localTokens: LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000),
                now: now,
                device: "MacBook-Pro"
            ),
            preferences: WidgetPreferences(style: .bars, theme: .light, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            geminiErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            antigravityErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant),
            updatedAt: now
        )
        let dashOfflineEmpty = makeDashboardSampleData(now: now, theme: .light, language: .zhHant, overrideBundle: offlineEmptyBundle)
        try renderPNG(
            DashboardPreviewFrame(data: dashOfflineEmpty, selection: .quotasResets) {
                DashboardQuotasResetsView(data: dashOfflineEmpty, onRetry: {})
            }
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("dashboard_quotas_offline_empty_light_zh_hant.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(
                bundle: offlineEmptyBundle,
                statusMessage: QuotaErrorFormatter.friendlyMessage(from: "WebKit NSURLErrorDomain (-1005)", language: .zhHant),
                referenceDate: now,
                localSummary: LocalUsagePopoverSummary(todayTokens: 286_000, weekTokens: 3_100_000, thirtyDayCostUSD: 29.98, cacheHitRate: 0.82),
                onOpenDashboard: {}
            )
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_offline_empty_light_zh_hant.png")
        )
    }

    @MainActor
    private func renderPNG<V: View>(_ view: V, to url: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            throw NSError(domain: "PreviewRendererTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to render CGImage"])
        }
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "PreviewRendererTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        try pngData.write(to: url, options: .atomic)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    private func makeRingsSampleBundle(
        now: Date,
        theme: ThemePreference,
        accountLabel: String = "Google Local Session"
    ) -> QuotaSnapshotBundle {
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.78, resetAt: now.addingTimeInterval(2 * 3600 + 14 * 60), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(3 * 86_400 + 8 * 3600), windowDuration: 604_800),
            trendPoints: [0.95, 0.90, 0.84, 0.78],
            localTokens: .zero,
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.42, resetAt: now.addingTimeInterval(3 * 86_400 + 8 * 3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.85, resetAt: now.addingTimeInterval(5 * 86_400), windowDuration: 604_800),
            secondaryPool: SecondaryPoolQuota(
                displayName: "Claude / GPT",
                fiveHour: QuotaWindow(remainingRatio: 1.0, resetAt: now.addingTimeInterval(5 * 3600), windowDuration: 18_000),
                weekly: QuotaWindow(remainingRatio: 0.52, resetAt: now.addingTimeInterval(5 * 86_400), windowDuration: 604_800)
            ),
            trendPoints: [0.76, 0.61, 0.50, 0.42],
            localTokens: LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        return QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(style: .rings, theme: theme, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            accountDisplayLabel: accountLabel,
            updatedAt: now
        )
    }

    private func makeBarsSampleBundle(
        now: Date,
        theme: ThemePreference,
        mode: QuotaDisplayMode,
        accountLabel: String = "Google Local Session"
    ) -> QuotaSnapshotBundle {
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.82, resetAt: now.addingTimeInterval(2 * 3600 + 5 * 60), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.58, resetAt: now.addingTimeInterval(4 * 86_400 + 11 * 3600), windowDuration: 604_800),
            trendPoints: [0.96, 0.92, 0.88, 0.82],
            localTokens: .zero,
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.35, resetAt: now.addingTimeInterval(2 * 3600 + 5 * 60), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.74, resetAt: now.addingTimeInterval(4 * 86_400 + 11 * 3600), windowDuration: 604_800),
            trendPoints: [0.70, 0.54, 0.42, 0.35],
            localTokens: LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        return QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(style: .bars, theme: theme, displayMode: mode, showLocalTokens: true),
            isSignedIn: true,
            accountDisplayLabel: accountLabel,
            updatedAt: now
        )
    }

    @MainActor
    @ViewBuilder
    private func makeSparkRingIconOnlySheet() -> some View {
        let ratios: [(String, Double)] = [("100%", 1.0), ("78%", 0.78), ("35%", 0.35)]
        VStack(alignment: .leading, spacing: 12) {
            Text("Menu Bar Spark Ring · Icon Only (Default · Single Ring per Bar)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Light Menu Bar")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.9))
                    ForEach(ratios, id: \.0) { label, ratio in
                        HStack(spacing: 8) {
                            Text(label)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.85))
                                .frame(width: 34, alignment: .trailing)
                            self.simulatedMenuBarStrip(ratio: ratio, showPercentage: false, isDark: false)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Dark Menu Bar")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.9))
                    ForEach(ratios, id: \.0) { label, ratio in
                        HStack(spacing: 8) {
                            Text(label)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.85))
                                .frame(width: 34, alignment: .trailing)
                            self.simulatedMenuBarStrip(ratio: ratio, showPercentage: false, isDark: true)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color(white: 0.28))
    }

    @MainActor
    @ViewBuilder
    private func makeSparkRingPercentageComparisonSheet() -> some View {
        let ratios: [(String, Double)] = [("100%", 1.0), ("78%", 0.78), ("35%", 0.35)]
        VStack(alignment: .leading, spacing: 14) {
            Text("Menu Bar Display Modes · Icon Only vs. Icon + Percentage")
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)

            HStack(alignment: .top, spacing: 18) {
                menuBarComparisonColumn(title: "Light Menu Bar", isDark: false, ratios: ratios)
                menuBarComparisonColumn(title: "Dark Menu Bar", isDark: true, ratios: ratios)
            }
        }
        .padding(16)
        .background(Color(white: 0.24))
    }

    @MainActor
    @ViewBuilder
    private func menuBarComparisonColumn(
        title: String,
        isDark: Bool,
        ratios: [(String, Double)]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)

            VStack(alignment: .leading, spacing: 5) {
                Text("Icon Only (Default)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.8))
                simulatedMenuBarStrip(ratio: 0.78, showPercentage: false, isDark: isDark)
            }

            Divider()
                .overlay(Color.white.opacity(0.2))

            VStack(alignment: .leading, spacing: 6) {
                Text("Icon + Percentage (Optional)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.8))
                ForEach(ratios, id: \.0) { _, ratio in
                    self.simulatedMenuBarStrip(ratio: ratio, showPercentage: true, isDark: isDark)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
    }

    @MainActor
    @ViewBuilder
    private func simulatedMenuBarStrip(ratio: Double, showPercentage: Bool, isDark: Bool) -> some View {
        let fg: Color = isDark ? .white : .black
        let bg: Color = isDark ? Color(white: 0.14) : Color(white: 0.94)
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                SparkRingView(ratio: ratio, size: 18, foregroundColor: fg)
                if showPercentage {
                    Text(TokenFormatter.formatPercent(ratio))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(fg)
                }
            }
            Image(systemName: "wifi")
                .font(.system(size: 12.5))
                .foregroundStyle(fg)
            Text("Tue 9:41 AM")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(fg)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minWidth: 196, alignment: .trailing)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(bg))
    }

    private static func resolvePreviewsDirectory() -> URL {
        // .../Packages/GQuotaCore/Tests/GQuotaCoreTests/PreviewRendererTests.swift -> repo root
        let fileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = fileURL
            .deletingLastPathComponent() // GQuotaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // GQuotaCore
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repoRoot
        if let customDir = ProcessInfo.processInfo.environment["GQUOTA_PREVIEW_OUTPUT_DIR"], !customDir.isEmpty {
            if customDir.hasPrefix("/") {
                return URL(fileURLWithPath: customDir, isDirectory: true)
            }
            return repoRoot.appendingPathComponent(customDir, isDirectory: true)
        }
        return repoRoot
            .appendingPathComponent(".build", isDirectory: true)
            .appendingPathComponent("previews", isDirectory: true)
    }

    private func makeDashboardSampleData(
        now: Date,
        theme: ThemePreference,
        language: AppLanguage,
        authorizedLocal: Bool = true,
        overrideBundle: QuotaSnapshotBundle? = nil
    ) -> DashboardPresentationData {
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.94, resetAt: now.addingTimeInterval(2 * 3600 + 14 * 60), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(3 * 86_400 + 8 * 3600), windowDuration: 604_800),
            trendPoints: [0.95, 0.94, 0.94],
            localTokens: .zero,
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.42, resetAt: now.addingTimeInterval(3 * 86_400 + 8 * 3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.85, resetAt: now.addingTimeInterval(5 * 86_400), windowDuration: 604_800),
            secondaryPool: SecondaryPoolQuota(
                displayName: "Claude / GPT",
                fiveHour: QuotaWindow(remainingRatio: 1.0, resetAt: now.addingTimeInterval(5 * 3600), windowDuration: 18_000),
                weekly: QuotaWindow(remainingRatio: 0.52, resetAt: now.addingTimeInterval(5 * 86_400), windowDuration: 604_800)
            ),
            trendPoints: [0.76, 0.61, 0.50, 0.42],
            localTokens: LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        let bundle = overrideBundle ?? QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(style: .rings, theme: theme, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: language),
            updatedAt: now
        )

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = cal.timeZone
        fmt.dateFormat = "yyyy-MM-dd"

        var daily: [DailyUsageBucket] = []
        if authorizedLocal {
            for offset in stride(from: 29, through: 0, by: -1) {
                let d = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: now))!
                let key = fmt.string(from: d)
                let wave = Double((offset * 7 + 3) % 10 + 1)
                let input = Int(wave * 120_000)
                let cacheRead = Int(wave * 480_000)
                let output = Int(wave * 28_000)
                let total = input + cacheRead + output
                let cost = (Double(input) * 2.0 + Double(cacheRead) * 0.2 + Double(output) * 12.0) / 1_000_000.0
                daily.append(DailyUsageBucket(
                    dateKey: key,
                    date: d,
                    inputTokens: input,
                    outputTokens: output,
                    thinkingTokens: output / 5,
                    cacheReadTokens: cacheRead,
                    cacheWriteTokens: input / 4,
                    totalTokens: total,
                    estimatedCostUSD: cost,
                    sessionCount: max(1, Int(wave) / 2),
                    callCount: max(4, Int(wave) * 3)
                ))
            }
        }

        let gquotaCalls: [SessionCallRecord] = [
            SessionCallRecord(
                id: "sess-gquota#1",
                timestamp: now.addingTimeInterval(-3400),
                durationSeconds: 18,
                modelName: "Gemini 3 Pro",
                inputTokens: 140_000,
                outputTokens: 22_000,
                thinkingTokens: 4_000,
                cacheReadTokens: 920_000,
                cacheWriteTokens: 40_000,
                estimatedCostUSD: 0.86
            ),
            SessionCallRecord(
                id: "sess-gquota#2",
                timestamp: now.addingTimeInterval(-2500),
                durationSeconds: 26,
                modelName: "Gemini 3 Pro",
                inputTokens: 150_000,
                outputTokens: 24_000,
                thinkingTokens: 5_000,
                cacheReadTokens: 1_010_000,
                cacheWriteTokens: 40_000,
                estimatedCostUSD: 0.92
            ),
            SessionCallRecord(
                id: "sess-gquota#3",
                timestamp: now.addingTimeInterval(-1400),
                durationSeconds: 14,
                modelName: "Gemini 3 Pro",
                inputTokens: 130_000,
                outputTokens: 22_000,
                thinkingTokens: 3_000,
                cacheReadTokens: 920_000,
                cacheWriteTokens: 30_000,
                estimatedCostUSD: 0.81
            )
        ]

        let sessions: [SessionTokenRecord] = authorizedLocal ? [
            SessionTokenRecord(
                sessionId: "sess-gquota-dashboard",
                startedAt: now.addingTimeInterval(-3400),
                endedAt: now.addingTimeInterval(-900),
                projectName: "GQuota",
                modelName: "Gemini 3 Pro",
                source: "desktop",
                callCount: 24,
                inputTokens: 420_000,
                outputTokens: 68_000,
                thinkingTokens: 12_000,
                cacheReadTokens: 2_850_000,
                cacheWriteTokens: 110_000,
                estimatedCostUSD: 2.59,
                calls: gquotaCalls,
                sessionTitle: "實作 Dashboard 工作階段摘要與配額燃盡曲線",
                sessionSummary: "整合本機唯讀對話標題、任務摘要與專案歸屬解析，並於工作階段詳情頁優先呈現工作內容與重點清單。",
                contentHighlights: [
                    "✓ 新增 SessionTokenRecord 標題與摘要欄位並保持舊快取相容",
                    "✓ 工作階段列表與搜尋框支援任務標題與摘要檢索",
                    "✓ 呼叫明細改為預設折疊以維持視覺聚焦"
                ]
            ),
            SessionTokenRecord(
                sessionId: "sess-codex-bridge",
                startedAt: now.addingTimeInterval(-18_000),
                endedAt: now.addingTimeInterval(-14_200),
                projectName: "AICommandCenter",
                modelName: "Claude Sonnet",
                source: "cli",
                callCount: 18,
                inputTokens: 310_000,
                outputTokens: 54_000,
                thinkingTokens: 0,
                cacheReadTokens: 1_900_000,
                cacheWriteTokens: 80_000,
                estimatedCostUSD: 2.61,
                sessionTitle: "修復 CLI 工作階段專案歸屬與快取統計",
                sessionSummary: "透過本機 workspace_uris 補齊 CLI 工作階段專案名稱並重算成本分佈。",
                contentHighlights: [
                    "✓ 補齊 CLI 工作階段專案名稱歸屬"
                ]
            ),
            SessionTokenRecord(
                sessionId: "sess-widget-polish",
                startedAt: now.addingTimeInterval(-86_400),
                endedAt: now.addingTimeInterval(-84_100),
                projectName: "WidgetKitLab",
                modelName: "Gemini 3 Flash",
                source: "desktop",
                callCount: 11,
                inputTokens: 240_000,
                outputTokens: 42_000,
                thinkingTokens: 4_000,
                cacheReadTokens: 1_100_000,
                cacheWriteTokens: 20_000,
                estimatedCostUSD: 0.32
            )
        ] : []

        let models: [ModelUsageSummary] = authorizedLocal ? [
            ModelUsageSummary(modelName: "Claude Sonnet", callCount: 84, sessionCount: 9, inputTokens: 1_950_000, outputTokens: 310_000, thinkingTokens: 0, cacheReadTokens: 11_400_000, cacheWriteTokens: 420_000, totalTokens: 14_080_000, estimatedCostUSD: 15.50, unpricedTokens: 0, isPriced: true, cacheHitRate: 0.83, costShareRatio: 0.52),
            ModelUsageSummary(modelName: "Gemini 3 Pro", callCount: 112, sessionCount: 14, inputTokens: 2_400_000, outputTokens: 390_000, thinkingTokens: 65_000, cacheReadTokens: 14_200_000, cacheWriteTokens: 380_000, totalTokens: 17_435_000, estimatedCostUSD: 12.10, unpricedTokens: 0, isPriced: true, cacheHitRate: 0.84, costShareRatio: 0.40),
            ModelUsageSummary(modelName: "Gemini 3 Flash", callCount: 66, sessionCount: 7, inputTokens: 1_650_000, outputTokens: 280_000, thinkingTokens: 20_000, cacheReadTokens: 6_200_000, cacheWriteTokens: 90_000, totalTokens: 8_240_000, estimatedCostUSD: 2.38, unpricedTokens: 0, isPriced: true, cacheHitRate: 0.78, costShareRatio: 0.08)
        ] : []

        let projects: [ProjectUsageSummary] = authorizedLocal ? [
            ProjectUsageSummary(projectName: "GQuota", sessionCount: 14, callCount: 130, totalTokens: 19_200_000, inputTokens: 2_800_000, outputTokens: 450_000, cacheReadTokens: 15_950_000, estimatedCostUSD: 14.80, unpricedTokens: 0, lastActiveAt: now.addingTimeInterval(-900), costShareRatio: 0.49),
            ProjectUsageSummary(projectName: "AICommandCenter", sessionCount: 10, callCount: 88, totalTokens: 13_400_000, inputTokens: 2_100_000, outputTokens: 320_000, cacheReadTokens: 10_980_000, estimatedCostUSD: 11.40, unpricedTokens: 0, lastActiveAt: now.addingTimeInterval(-14_200), costShareRatio: 0.38),
            ProjectUsageSummary(projectName: "WidgetKitLab", sessionCount: 6, callCount: 44, totalTokens: 7_155_000, inputTokens: 1_100_000, outputTokens: 210_000, cacheReadTokens: 5_845_000, estimatedCostUSD: 3.78, unpricedTokens: 0, lastActiveAt: now.addingTimeInterval(-84_100), costShareRatio: 0.13)
        ] : []

        let monthly: [MonthlyUsageBucket] = authorizedLocal ? [
            MonthlyUsageBucket(monthKey: "2026-12", monthDate: now, inputTokens: 6_000_000, outputTokens: 980_000, thinkingTokens: 85_000, cacheReadTokens: 31_800_000, cacheWriteTokens: 890_000, totalTokens: 39_755_000, estimatedCostUSD: 29.98, activeDays: 12, sessionCount: 30, dailyAverageCostUSD: 2.50, topModelName: "Claude Sonnet"),
            MonthlyUsageBucket(monthKey: "2026-11", monthDate: now.addingTimeInterval(-30 * 86_400), inputTokens: 4_800_000, outputTokens: 740_000, thinkingTokens: 60_000, cacheReadTokens: 24_100_000, cacheWriteTokens: 610_000, totalTokens: 30_310_000, estimatedCostUSD: 22.15, activeDays: 18, sessionCount: 24, dailyAverageCostUSD: 1.23, topModelName: "Gemini 3 Pro")
        ] : []

        let resetEvents: [QuotaResetEvent] = [
            QuotaResetEvent(service: .gemini, window: .weekly, detectedAt: ISO8601DateFormatter().date(from: "2026-12-05T02:00:00Z")!, previousRemainingRatio: 0.18, newRemainingRatio: 1.0, expectedResetAt: ISO8601DateFormatter().date(from: "2026-12-05T02:00:00Z")!, kind: .scheduled),
            QuotaResetEvent(service: .antigravity, window: .weekly, detectedAt: ISO8601DateFormatter().date(from: "2026-12-06T18:00:00Z")!, previousRemainingRatio: 0.24, newRemainingRatio: 1.0, expectedResetAt: ISO8601DateFormatter().date(from: "2026-12-06T18:00:00Z")!, kind: .scheduled),
            QuotaResetEvent(service: .gemini, window: .fiveHour, detectedAt: now.addingTimeInterval(-4 * 3600), previousRemainingRatio: 0.12, newRemainingRatio: 1.0, expectedResetAt: now.addingTimeInterval(-4 * 3600), kind: .scheduled),
            QuotaResetEvent(service: .antigravity, window: .fiveHour, detectedAt: now.addingTimeInterval(-26 * 3600), previousRemainingRatio: 0.28, newRemainingRatio: 0.96, expectedResetAt: now.addingTimeInterval(-20 * 3600), kind: .unexpected)
        ]

        // Realistic current-cycle 7D weekly burndown samples (plus one prior-cycle sample to exercise filtering)
        let quotaSamples: [QuotaHistorySample] = authorizedLocal ? [
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-04T12:00:00Z")!, geminiFiveHourRemaining: 0.35, geminiWeeklyRemaining: 0.22, antigravityFiveHourRemaining: 0.45, antigravityWeeklyRemaining: 0.28),
            // Gemini cycle starts 2026-12-05T02:00:00Z (faster initial burn over first 2 days, then steady plateau, then mild recent drop)
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-05T02:00:00Z")!, geminiFiveHourRemaining: 0.98, geminiWeeklyRemaining: 1.00, antigravityFiveHourRemaining: 0.38, antigravityWeeklyRemaining: 0.25),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-05T14:00:00Z")!, geminiFiveHourRemaining: 0.72, geminiWeeklyRemaining: 0.91, antigravityFiveHourRemaining: 0.30, antigravityWeeklyRemaining: 0.24),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-06T02:00:00Z")!, geminiFiveHourRemaining: 0.85, geminiWeeklyRemaining: 0.80, antigravityFiveHourRemaining: 0.24, antigravityWeeklyRemaining: 0.24),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!, geminiFiveHourRemaining: 0.64, geminiWeeklyRemaining: 0.74, antigravityFiveHourRemaining: 0.20, antigravityWeeklyRemaining: 0.24),
            // Antigravity cycle starts 2026-12-06T18:00:00Z
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-06T18:00:00Z")!, geminiFiveHourRemaining: 0.90, geminiWeeklyRemaining: 0.71, antigravityFiveHourRemaining: 0.98, antigravityWeeklyRemaining: 1.00),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-07T02:00:00Z")!, geminiFiveHourRemaining: 0.88, geminiWeeklyRemaining: 0.70, antigravityFiveHourRemaining: 0.82, antigravityWeeklyRemaining: 0.95),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-07T14:00:00Z")!, geminiFiveHourRemaining: 0.92, geminiWeeklyRemaining: 0.69, antigravityFiveHourRemaining: 0.68, antigravityWeeklyRemaining: 0.90),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-08T00:00:00Z")!, geminiFiveHourRemaining: 0.96, geminiWeeklyRemaining: 0.68, antigravityFiveHourRemaining: 0.62, antigravityWeeklyRemaining: 0.88),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-08T08:00:00Z")!, geminiFiveHourRemaining: 0.95, geminiWeeklyRemaining: 0.67, antigravityFiveHourRemaining: 0.56, antigravityWeeklyRemaining: 0.87),
            QuotaHistorySample(timestamp: ISO8601DateFormatter().date(from: "2026-12-08T14:00:00Z")!, geminiFiveHourRemaining: 0.94, geminiWeeklyRemaining: 0.65, antigravityFiveHourRemaining: 0.48, antigravityWeeklyRemaining: 0.86),
            QuotaHistorySample(timestamp: now, geminiFiveHourRemaining: 0.94, geminiWeeklyRemaining: 0.64, antigravityFiveHourRemaining: 0.42, antigravityWeeklyRemaining: 0.85)
        ] : []

        let currentMonthDaily = daily.filter { $0.dateKey.hasPrefix("2026-12-") }

        let efficiency = DashboardEfficiencyMetrics(
            totalTokens: authorizedLocal ? 39_755_000 : 0,
            pricedTokens: authorizedLocal ? 39_755_000 : 0,
            unpricedTokens: 0,
            totalEstimatedCostUSD: authorizedLocal ? 29.98 : 0,
            dailyAverageTokens: authorizedLocal ? 1_325_166 : 0,
            dailyAverageCostUSD: authorizedLocal ? 2.50 : 0,
            cacheHitRate: authorizedLocal ? 0.82 : 0,
            blendedCostPerMillionTokensUSD: authorizedLocal ? 0.75 : 0,
            activeDaysCount: authorizedLocal ? 12 : 0,
            totalSessionsCount: authorizedLocal ? 30 : 0
        )

        let syncStatus = LocalArchiveSyncStatus(
            syncedDaysCount: authorizedLocal ? 19 : 0,
            cachedFilesCount: authorizedLocal ? 2 : 0,
            lastUpdatedAt: authorizedLocal ? now : nil,
            parsedSessionsCount: sessions.count
        )

        return DashboardPresentationData(
            bundle: bundle,
            selectedRange: .thirtyDays,
            selectedSource: .all,
            hasAuthorizedLocalDirectory: authorizedLocal,
            syncStatus: syncStatus,
            efficiency: efficiency,
            dailyBuckets: daily,
            currentMonthDailyBuckets: currentMonthDaily,
            monthlyBuckets: monthly,
            modelSummaries: models,
            projectSummaries: projects,
            sessions: sessions,
            quotaSamples: quotaSamples,
            resetEvents: resetEvents,
            isRescanning: false,
            referenceDate: now
        )
    }

    private func makeUnexpectedWeeklyRefillDashboardSampleData(
        now: Date,
        theme: ThemePreference,
        language: AppLanguage
    ) -> DashboardPresentationData {
        let base = makeDashboardSampleData(now: now, theme: theme, language: language)
        let iso = ISO8601DateFormatter()
        let scheduledResetAt = iso.date(from: "2026-12-05T02:00:00Z")!
        let cycleEnd = iso.date(from: "2026-12-12T02:00:00Z")! // now (Dec 08 18:00) + 3d 8h
        let unexpectedRefillAt = iso.date(from: "2026-12-06T20:00:00Z")!

        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: base.bundle.gemini.fiveHour,
            weekly: QuotaWindow(remainingRatio: 0.72, resetAt: cycleEnd, windowDuration: QuotaWindow.weeklyDuration),
            trendPoints: [0.95, 0.94, 0.94],
            localTokens: .zero,
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "MacBook-Pro"
        )
        let updatedBundle = QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: base.bundle.antigravity,
            preferences: base.bundle.preferences,
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            accountDisplayLabel: GQuotaL10n.string(.accountLocalSessionLabel, language: language),
            updatedAt: now
        )

        let resetEvents: [QuotaResetEvent] = [
            QuotaResetEvent(
                service: .gemini,
                window: .weekly,
                detectedAt: scheduledResetAt,
                previousRemainingRatio: 0.18,
                newRemainingRatio: 1.0,
                expectedResetAt: scheduledResetAt,
                kind: .scheduled
            ),
            QuotaResetEvent(
                service: .gemini,
                window: .weekly,
                detectedAt: unexpectedRefillAt,
                previousRemainingRatio: 0.43,
                newRemainingRatio: 1.0,
                expectedResetAt: cycleEnd,
                kind: .unexpected
            ),
            QuotaResetEvent(
                service: .antigravity,
                window: .weekly,
                detectedAt: iso.date(from: "2026-12-06T18:00:00Z")!,
                previousRemainingRatio: 0.24,
                newRemainingRatio: 1.0,
                expectedResetAt: iso.date(from: "2026-12-06T18:00:00Z")!,
                kind: .scheduled
            ),
            QuotaResetEvent(
                service: .gemini,
                window: .fiveHour,
                detectedAt: now.addingTimeInterval(-4 * 3600),
                previousRemainingRatio: 0.12,
                newRemainingRatio: 1.0,
                expectedResetAt: now.addingTimeInterval(-4 * 3600),
                kind: .scheduled
            )
        ]

        let quotaSamples: [QuotaHistorySample] = [
            QuotaHistorySample(timestamp: scheduledResetAt, geminiFiveHourRemaining: 0.98, geminiWeeklyRemaining: 1.00, antigravityFiveHourRemaining: 0.40, antigravityWeeklyRemaining: 0.25),
            QuotaHistorySample(timestamp: iso.date(from: "2026-12-05T14:00:00Z")!, geminiFiveHourRemaining: 0.72, geminiWeeklyRemaining: 0.82, antigravityFiveHourRemaining: 0.34, antigravityWeeklyRemaining: 0.24),
            QuotaHistorySample(timestamp: iso.date(from: "2026-12-06T04:00:00Z")!, geminiFiveHourRemaining: 0.64, geminiWeeklyRemaining: 0.61, antigravityFiveHourRemaining: 0.28, antigravityWeeklyRemaining: 0.24),
            QuotaHistorySample(timestamp: iso.date(from: "2026-12-06T18:00:00Z")!, geminiFiveHourRemaining: 0.46, geminiWeeklyRemaining: 0.43, antigravityFiveHourRemaining: 0.98, antigravityWeeklyRemaining: 1.00),
            QuotaHistorySample(timestamp: unexpectedRefillAt, geminiFiveHourRemaining: 1.00, geminiWeeklyRemaining: 1.00, antigravityFiveHourRemaining: 0.94, antigravityWeeklyRemaining: 0.98),
            QuotaHistorySample(timestamp: iso.date(from: "2026-12-07T08:00:00Z")!, geminiFiveHourRemaining: 0.88, geminiWeeklyRemaining: 0.92, antigravityFiveHourRemaining: 0.76, antigravityWeeklyRemaining: 0.93),
            QuotaHistorySample(timestamp: iso.date(from: "2026-12-07T20:00:00Z")!, geminiFiveHourRemaining: 0.91, geminiWeeklyRemaining: 0.84, antigravityFiveHourRemaining: 0.64, antigravityWeeklyRemaining: 0.89),
            QuotaHistorySample(timestamp: iso.date(from: "2026-12-08T08:00:00Z")!, geminiFiveHourRemaining: 0.94, geminiWeeklyRemaining: 0.78, antigravityFiveHourRemaining: 0.52, antigravityWeeklyRemaining: 0.87),
            QuotaHistorySample(timestamp: now, geminiFiveHourRemaining: 0.94, geminiWeeklyRemaining: 0.72, antigravityFiveHourRemaining: 0.42, antigravityWeeklyRemaining: 0.85)
        ]

        return DashboardPresentationData(
            bundle: updatedBundle,
            selectedRange: base.selectedRange,
            selectedSource: base.selectedSource,
            hasAuthorizedLocalDirectory: base.hasAuthorizedLocalDirectory,
            syncStatus: base.syncStatus,
            efficiency: base.efficiency,
            dailyBuckets: base.dailyBuckets,
            currentMonthDailyBuckets: base.currentMonthDailyBuckets,
            monthlyBuckets: base.monthlyBuckets,
            modelSummaries: base.modelSummaries,
            projectSummaries: base.projectSummaries,
            sessions: base.sessions,
            quotaSamples: quotaSamples,
            resetEvents: resetEvents,
            isRescanning: base.isRescanning,
            referenceDate: now
        )
    }
}

/// Pure SwiftUI preview frame replicating the macOS Sequoia sidebar + toolbar shell for headless `ImageRenderer`.
private struct DashboardPreviewFrame<Content: View>: View {
    let data: DashboardPresentationData
    let selection: DashboardNavItem
    @ViewBuilder let content: () -> Content

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    var body: some View {
        let scheme: ColorScheme = data.bundle.preferences.theme == .dark ? .dark : .light
        let isLocalMode = !data.bundle.isSignedIn
        let overviewItems: [DashboardNavItem] = isLocalMode ? [.overview] : DashboardNavItem.overviewGroup
        let isHealthy = data.bundle.gemini.dataSource.isHealthy || data.bundle.antigravity.dataSource.isHealthy
        let statusTint: Color = isLocalMode
            ? AuroraPalette.secondaryText(for: scheme)
            : (isHealthy ? AuroraPalette.statusTint(for: .accountSession) : AuroraPalette.statusTint(for: .stale))
        let statusLabel: String = isLocalMode
            ? GQuotaL10n.string(.settingsNotSignedInTitle, language: lang)
            : (isHealthy ? GQuotaL10n.string(.dashboardStatusConnected, language: lang) : GQuotaL10n.string(.dashboardStatusSignedInOffline, language: lang))

        HStack(alignment: .top, spacing: 0) {
            // Frosted Sidebar
            VStack(alignment: .leading, spacing: 14) {
                sidebarGroup(title: GQuotaL10n.string(.dashboardGroupOverview, language: lang), items: overviewItems, scheme: scheme)
                sidebarGroup(title: GQuotaL10n.string(.dashboardGroupAnalysis, language: lang), items: DashboardNavItem.analysisGroup, scheme: scheme)
                Spacer()
                Divider().overlay(AuroraPalette.dividerColor(for: scheme))
                HStack(spacing: 8) {
                    Circle().fill(statusTint).frame(width: 7, height: 7)
                    Text(statusLabel)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                    Spacer()
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                }
            }
            .padding(14)
            .frame(width: 214, height: 790, alignment: .top)
            .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.94))

            Divider().overlay(AuroraPalette.dividerColor(for: scheme))

            // Unified Toolbar + Detail Content
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(selection.title(for: lang))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    Spacer()
                    HStack(spacing: 8) {
                        HStack(spacing: 2) {
                            toolbarChip(GQuotaL10n.string(.dashboardSourceAll, language: lang), selected: true, scheme: scheme)
                            toolbarChip(GQuotaL10n.string(.dashboardSourceDesktop, language: lang), selected: false, scheme: scheme)
                            toolbarChip(GQuotaL10n.string(.dashboardSourceCLI, language: lang), selected: false, scheme: scheme)
                        }
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(AuroraPalette.trackFill(for: scheme).opacity(0.6)))

                        HStack(spacing: 2) {
                            toolbarChip(GQuotaL10n.string(.dashboardRange7D, language: lang), selected: false, scheme: scheme)
                            toolbarChip(GQuotaL10n.string(.dashboardRange30D, language: lang), selected: true, scheme: scheme)
                            toolbarChip(GQuotaL10n.string(.dashboardRange90D, language: lang), selected: false, scheme: scheme)
                        }
                        .padding(2)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(AuroraPalette.trackFill(for: scheme).opacity(0.6)))
                    }
                    Spacer()
                    Text(GQuotaL10n.format(.dashboardSyncDaysFormat, language: lang, data.syncStatus.syncedDaysCount, "18:00"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(AuroraPalette.trackFill(for: scheme).opacity(0.65)))
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(AuroraPalette.cardFill(for: scheme).opacity(0.65))

                Divider().overlay(AuroraPalette.dividerColor(for: scheme))

                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                    .environment(\.dashboardScrollEnabled, false)
            }
            .frame(maxWidth: .infinity, minHeight: 790, maxHeight: 790, alignment: .top)
            .clipped()
            .background(AuroraPalette.containerBackground(for: scheme))
        }
        .frame(width: 1180, height: 790, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, scheme)
    }

    private func sidebarGroup(title: String, items: [DashboardNavItem], scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            ForEach(items) { item in
                let isSelected = item == selection
                HStack(spacing: 8) {
                    Image(systemName: item.symbolName)
                        .font(.system(size: 12.5))
                        .frame(width: 18)
                    Text(item.title(for: lang))
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    Spacer()
                }
                .foregroundStyle(isSelected ? DashboardPalette.geminiIndigo : AuroraPalette.primaryText(for: scheme))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? DashboardPalette.geminiIndigo.opacity(scheme == .dark ? 0.22 : 0.12) : Color.clear)
                )
            }
        }
    }

    private func toolbarChip(_ text: String, selected: Bool, scheme: ColorScheme) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(selected ? AuroraPalette.cardFill(for: scheme) : Color.clear)
            )
    }
}

private extension QuotaSnapshotBundle {
    init(
        gemini: QuotaSnapshot,
        antigravity: QuotaSnapshot,
        preferences: WidgetPreferences,
        isSignedIn: Bool,
        statusMessageForPreview: String?,
        updatedAt: Date
    ) {
        self.init(
            gemini: gemini,
            antigravity: antigravity,
            preferences: preferences,
            isSignedIn: isSignedIn,
            accountDisplayLabel: nil,
            updatedAt: updatedAt
        )
    }
}
