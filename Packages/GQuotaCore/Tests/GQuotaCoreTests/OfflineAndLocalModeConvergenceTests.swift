import XCTest
import SwiftUI
@testable import GQuotaCore
@testable import GQuotaUI

@MainActor
final class OfflineAndLocalModeConvergenceTests: XCTestCase {
    func testUnauthenticatedDefaultsToLocalModeAndRedirectsQuotasResets() {
        let now = Date()
        let unauthBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            preferences: WidgetPreferences(),
            isSignedIn: false,
            updatedAt: now
        )

        XCTAssertTrue(DashboardShellView<EmptyView>.isEffectiveLocalMode(for: unauthBundle))
        XCTAssertEqual(DashboardShellView<EmptyView>.resolvedSelection(.quotasResets, for: unauthBundle), .overview)
        XCTAssertEqual(DashboardShellView<EmptyView>.resolvedSelection(.settings, for: unauthBundle), .settings)
        XCTAssertEqual(DashboardShellView<EmptyView>.resolvedSelection(.sessions, for: unauthBundle), .sessions)

        XCTAssertEqual(MenuBarPopoverContentView.displayMode(for: unauthBundle), .localSummary)
    }

    func testPartialAuthKeepsQuotaCardsModeInPopover() {
        let now = Date()
        let healthyAgy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.65, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.80, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let partialBundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: healthyAgy,
            preferences: WidgetPreferences(),
            isSignedIn: false,
            updatedAt: now
        )

        XCTAssertEqual(MenuBarPopoverContentView.displayMode(for: partialBundle), .quotaCards)
    }

    func testSignedInOfflineWithStaleCachePreservesQuotaCardsLayout() {
        let now = Date()
        let cachedAt = now.addingTimeInterval(-3600)
        let staleGemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.78, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .stale,
            syncedAt: cachedAt,
            sourceDevice: "Mac"
        )
        let staleAgy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.42, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.85, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .stale,
            syncedAt: cachedAt,
            sourceDevice: "Mac"
        )
        let bundle = QuotaSnapshotBundle(
            gemini: staleGemini,
            antigravity: staleAgy,
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            geminiErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            antigravityErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            updatedAt: now
        )
        let data = DashboardPresentationData(bundle: bundle, referenceDate: now)

        XCTAssertFalse(DashboardShellView<EmptyView>.isEffectiveLocalMode(for: bundle))
        XCTAssertEqual(DashboardShellView<EmptyView>.resolvedSelection(.quotasResets, for: bundle), .quotasResets)
        XCTAssertEqual(DashboardQuotasResetsView.layoutMode(for: data), .quotaCards)
        XCTAssertEqual(MenuBarPopoverContentView.displayMode(for: bundle), .quotaCards)
        XCTAssertTrue(staleGemini.hasUsableQuota)
        XCTAssertTrue(staleAgy.hasUsableQuota)
    }

    func testSignedInOfflineWithoutCacheCollapsesToCompactOfflineBanner() {
        let now = Date()
        let parseErrGemini = QuotaSnapshot.parseError(service: .gemini, now: now, device: "Mac")
        let parseErrAgy = QuotaSnapshot.parseError(service: .antigravity, now: now, device: "Mac")
        let bundle = QuotaSnapshotBundle(
            gemini: parseErrGemini,
            antigravity: parseErrAgy,
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            geminiErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            antigravityErrorDetail: "WebKit NSURLErrorDomain (-1005)",
            updatedAt: now
        )
        let data = DashboardPresentationData(bundle: bundle, referenceDate: now)

        XCTAssertFalse(parseErrGemini.hasUsableQuota)
        XCTAssertFalse(parseErrAgy.hasUsableQuota)
        XCTAssertFalse(DashboardShellView<EmptyView>.isEffectiveLocalMode(for: bundle))
        XCTAssertEqual(DashboardShellView<EmptyView>.resolvedSelection(.quotasResets, for: bundle), .quotasResets)
        XCTAssertEqual(DashboardQuotasResetsView.layoutMode(for: data), .offlineEmpty)
        XCTAssertEqual(MenuBarPopoverContentView.displayMode(for: bundle), .signedInOfflineEmpty)
    }

    func testQuotaErrorFormatterNormalizesRawWebKitErrorsAndPreservesOtherMessages() {
        XCTAssertTrue(QuotaErrorFormatter.isNetworkError("WebKit NSURLErrorDomain (-1005)"))
        XCTAssertTrue(QuotaErrorFormatter.isNetworkError("WebKit NSURLErrorDomain (-1001)"))
        XCTAssertFalse(QuotaErrorFormatter.isNetworkError("No Antigravity quota response intercepted"))

        let zhHant1005 = QuotaErrorFormatter.friendlyMessage(from: "WebKit NSURLErrorDomain (-1005)", language: .zhHant)
        XCTAssertEqual(zhHant1005, GQuotaL10n.string(.errorNetworkConnectionLost, language: .zhHant))
        XCTAssertFalse(zhHant1005?.contains("NSURLErrorDomain") ?? true)

        let en1001 = QuotaErrorFormatter.friendlyMessage(from: "WebKit NSURLErrorDomain (-1001)", language: .en)
        XCTAssertEqual(en1001, GQuotaL10n.string(.errorNetworkTimedOut, language: .en))

        let combined = QuotaErrorFormatter.combinedFriendlyError(
            geminiDetail: "WebKit NSURLErrorDomain (-1005)",
            antigravityDetail: "WebKit NSURLErrorDomain (-1005)",
            language: .zhHant
        )
        XCTAssertEqual(combined, GQuotaL10n.string(.errorNetworkConnectionLost, language: .zhHant))

        XCTAssertEqual(
            QuotaErrorFormatter.friendlyMessage(from: "HTTP 429", language: .en),
            "HTTP 429"
        )
    }

    func testCloudQuotaSyncToggleDefaultsOnAndPausesCloudWithoutSigningOut() {
        let now = Date()
        let defaultPrefs = WidgetPreferences()
        XCTAssertTrue(defaultPrefs.syncCloudQuotas)

        var pausedPrefs = WidgetPreferences()
        pausedPrefs.syncCloudQuotas = false
        pausedPrefs.showMenuBarPercentage = true

        let healthyGemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.72, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.88, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let pausedBundle = QuotaSnapshotBundle(
            gemini: healthyGemini,
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            preferences: pausedPrefs,
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            accountDisplayLabel: "Synced",
            updatedAt: now
        )

        XCTAssertTrue(pausedBundle.isSignedIn)
        XCTAssertTrue(DashboardShellView<EmptyView>.isEffectiveLocalMode(for: pausedBundle))
        XCTAssertEqual(DashboardShellView<EmptyView>.resolvedSelection(.quotasResets, for: pausedBundle), .overview)
        XCTAssertEqual(MenuBarPopoverContentView.displayMode(for: pausedBundle), .localSummary)
        XCTAssertNil(MenuBarPopoverContentView.headerSubtitle(for: pausedBundle, displayMode: .localSummary, language: .zhHant))
        XCTAssertNil(PaceCalculator.menuBarPercentageText(bundle: pausedBundle))
    }

    func testPopoverHeaderSubtitleShowsUsingCachedDataWhenStale() {
        let now = Date()
        let cachedAt = now.addingTimeInterval(-3600)
        let staleGemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.79, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.92, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .stale,
            syncedAt: cachedAt,
            sourceDevice: "Mac"
        )
        let healthyAgy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.75, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.59, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )

        let staleBundle = QuotaSnapshotBundle(
            gemini: staleGemini,
            antigravity: healthyAgy,
            preferences: WidgetPreferences(),
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            accountDisplayLabel: "已同步",
            updatedAt: now
        )
        XCTAssertEqual(
            MenuBarPopoverContentView.headerSubtitle(for: staleBundle, displayMode: .quotaCards, language: .zhHant),
            GQuotaL10n.string(.popoverSubtitleUsingCachedData, language: .zhHant)
        )
        XCTAssertEqual(
            MenuBarPopoverContentView.headerSubtitle(for: staleBundle, displayMode: .quotaCards, language: .en),
            "Using cached data"
        )

        let liveBundle = QuotaSnapshotBundle(
            gemini: healthyAgy,
            antigravity: healthyAgy,
            preferences: WidgetPreferences(),
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            accountDisplayLabel: "已同步",
            updatedAt: now
        )
        XCTAssertEqual(
            MenuBarPopoverContentView.headerSubtitle(for: liveBundle, displayMode: .quotaCards, language: .zhHant),
            "已同步"
        )
    }
}
