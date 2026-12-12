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
            MenuBarPopoverContentView(bundle: barsBundleLight, referenceDate: now)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_light.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: barsBundleDark, referenceDate: now)
                .environment(\.gquotaLanguage, .en),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_dark.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: ringsBundleLight, referenceDate: now)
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
            MenuBarPopoverContentView(bundle: barsBundleLightZhHant, referenceDate: now)
                .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_light_zh_hant.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: barsBundleLightZhHans, referenceDate: now)
                .environment(\.gquotaLanguage, .zhHans),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_light_zh_hans.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: ringsBundleDarkZhHant, referenceDate: now)
                .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_rings_dark_zh_hant.png")
        )
        try renderPNG(
            MenuBarPopoverContentView(bundle: ringsBundleDarkZhHans, referenceDate: now)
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
                referenceDate: now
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
            MenuBarPopoverContentView(bundle: unauthBundle, referenceDate: now)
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
                referenceDate: now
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
                referenceDate: now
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
                referenceDate: now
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
                referenceDate: now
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
                referenceDate: now
            )
            .environment(\.gquotaLanguage, .zhHant),
            to: previewsDir.appendingPathComponent("menubar_popover_bars_progressive_loading_zh_hant.png")
        )

        // Verify template NSImage generation succeeds cleanly
        let templateImage = SparkRingTemplateRenderer.makeTemplateImage(ratio: 0.75)
        XCTAssertNotNil(templateImage)
        XCTAssertEqual(templateImage?.isTemplate, true)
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
        return repoRoot
            .appendingPathComponent("docs", isDirectory: true)
            .appendingPathComponent("previews", isDirectory: true)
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
