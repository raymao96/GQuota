import SwiftUI
import Charts
import GQuotaCore

/// Three-layer Bento overview matching native macOS Sequoia aesthetics and `AuroraPalette`.
public struct DashboardOverviewView: View {
    public enum OverviewTrendMode: CaseIterable, Identifiable, Sendable {
        case dailyBurn
        case breakEven
        public var id: Self { self }
    }

    public let data: DashboardPresentationData
    public let showSignInBanner: Bool
    public let onDismissSignInBanner: (() -> Void)?
    public let onSignIn: () -> Void
    public let onAuthorizeDirectory: () -> Void
    public let onOpenQuotasResets: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    @State private var trendChartMode: OverviewTrendMode
    @State private var breakdownDimension: BreakdownDimension = .projects
    @State private var hoveredDateKey: String?
    @State private var hoveredBreakEvenDateKey: String?

    private enum BreakdownDimension: CaseIterable, Identifiable {
        case projects
        case models
        case dates
        var id: Self { self }
    }

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        data: DashboardPresentationData,
        initialTrendMode: OverviewTrendMode = .dailyBurn,
        showSignInBanner: Bool = false,
        onDismissSignInBanner: (() -> Void)? = nil,
        onSignIn: @escaping () -> Void = {},
        onAuthorizeDirectory: @escaping () -> Void = {},
        onOpenQuotasResets: @escaping () -> Void = {}
    ) {
        self.data = data
        self._trendChartMode = State(initialValue: initialTrendMode)
        self.showSignInBanner = showSignInBanner
        self.onDismissSignInBanner = onDismissSignInBanner
        self.onSignIn = onSignIn
        self.onAuthorizeDirectory = onAuthorizeDirectory
        self.onOpenQuotasResets = onOpenQuotasResets
    }

    private var isSubscriptionAvailable: Bool {
        data.bundle.isSignedIn
    }

    private var isLocalMode: Bool {
        !data.bundle.isSignedIn
    }

    private var isShowingSignInBanner: Bool {
        false
    }

    public var body: some View {
        let breakEvenSummary = MonthlyBreakEvenCalculator.buildRollingSummary(
            dailyBuckets: data.dailyBuckets,
            monthlyFeeUSD: isSubscriptionAvailable ? data.bundle.preferences.subscriptionMonthlyFeeUSD : 0,
            range: data.selectedRange,
            referenceDate: data.referenceDate
        )

        DashboardScrollContainer {
            VStack(spacing: 10) {
                // Row 1: Three equal-height Bento cards
                HStack(alignment: .top, spacing: 10) {
                    apiEquivalentBentoCard(breakEvenSummary: breakEvenSummary)
                    tokensAndCacheBentoCard
                    if isLocalMode {
                        localWorkloadBentoCard
                    } else {
                        quotaGlanceBentoCard
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                // Row 2: Full-width Swift Charts trend card
                trendChartBentoCard(breakEvenSummary: breakEvenSummary)

                // Row 3: Two equal-width Bento cards
                HStack(alignment: .top, spacing: 10) {
                    costBreakdownCard
                    activityAndResetsCard
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
        }
        .onChange(of: data.bundle.isSignedIn) { _, signedIn in
            if !signedIn {
                trendChartMode = .dailyBurn
            }
        }
    }

    private var signInHeroBanner: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                DashboardPalette.geminiIndigo.opacity(colorScheme == .dark ? 0.28 : 0.14),
                                DashboardPalette.antigravityTeal.opacity(colorScheme == .dark ? 0.22 : 0.12)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 24, height: 24)
                FourPointSparkleShape()
                    .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: colorScheme))
                    .frame(width: 13, height: 13)
            }

            HStack(spacing: 8) {
                Text(GQuotaL10n.string(.dashboardSignInBannerTitle, language: lang))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    .fixedSize(horizontal: true, vertical: false)
                Text(GQuotaL10n.string(.dashboardSignInBannerSubtitle, language: lang))
                    .font(.system(size: 11))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            Button(action: onSignIn) {
                Text(GQuotaL10n.string(.uiSignInWithGoogle, language: lang))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 5)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(DashboardPalette.geminiIndigo)

            if let onDismissSignInBanner {
                Button(action: onDismissSignInBanner) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.8))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DashboardPalette.geminiIndigo.opacity(colorScheme == .dark ? 0.14 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(DashboardPalette.geminiIndigo.opacity(colorScheme == .dark ? 0.34 : 0.20), lineWidth: 1)
        )
    }

    // MARK: - Row 1 Cards

    private func apiEquivalentBentoCard(breakEvenSummary: MonthlyBreakEvenSummary) -> some View {
        let rangeLabel = rangeTitle(for: data.selectedRange)
        let metrics = data.efficiency

        return DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: "dollarsign.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(DashboardPalette.antigravityTeal)
                    Text(GQuotaL10n.format(.dashboardEstCostTitleFormat, language: lang, rangeLabel))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Image(systemName: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.75))
                        .help(GQuotaL10n.string(.dashboardCostDisclaimer, language: lang))
                        .accessibilityLabel(GQuotaL10n.string(.dashboardCostDisclaimer, language: lang))
                }

                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(TokenCostEstimator.formatUSD(metrics.totalEstimatedCostUSD))
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text("USD")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.75))
                                .lineLimit(1)
                        }

                        if isSubscriptionAvailable {
                            subscriptionCostText(monthlyFeeUSD: data.bundle.preferences.subscriptionMonthlyFeeUSD)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }

                    Spacer(minLength: 4)

                    if isSubscriptionAvailable && breakEvenSummary.monthlyFeeUSD > 0 {
                        VStack(alignment: .trailing, spacing: 5) {
                            roiStatusBadge(summary: breakEvenSummary)
                            roiDeltaBadge(summary: breakEvenSummary)
                        }
                    }
                }

                Spacer(minLength: 2)
                Divider()
                    .overlay(AuroraPalette.dividerColor(for: colorScheme))

                HStack(spacing: 10) {
                    kpiMetricColumn(
                        label: GQuotaL10n.string(.dashboardKpiDailyAvg, language: lang),
                        value: TokenCostEstimator.formatUSD(metrics.dailyAverageCostUSD)
                    )
                    if isSubscriptionAvailable {
                        kpiMetricColumn(
                            label: GQuotaL10n.string(.dashboardKpiMonthCumulative, language: lang),
                            value: TokenCostEstimator.formatUSD(breakEvenSummary.monthlyFeeUSD)
                        )
                    } else {
                        kpiMetricColumn(
                            label: GQuotaL10n.string(.dashboardMonthlyActiveDays, language: lang),
                            value: "\(metrics.activeDaysCount)"
                        )
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tokensAndCacheBentoCard: some View {
        let metrics = data.efficiency
        let totalInput = data.dailyBuckets.reduce(0) { $0 + $1.inputTokens }
        let totalCached = data.dailyBuckets.reduce(0) { $0 + $1.cachedTokens }
        let totalOutput = data.dailyBuckets.reduce(0) { $0 + $1.outputTokens + $1.thinkingTokens }
        let breakdownTotal = totalInput + totalCached + totalOutput

        return DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 13.5))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                    Text(GQuotaL10n.string(.dashboardOverviewTokensCacheTitle, language: lang))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(TokenFormatter.formatCompactCount(metrics.totalTokens))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("Tokens")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }

                VStack(alignment: .leading, spacing: 5) {
                    GeometryReader { geo in
                        let width = max(1, geo.size.width)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(AuroraPalette.trackFill(for: colorScheme))
                            if breakdownTotal > 0 {
                                HStack(spacing: 1.5) {
                                    if totalInput > 0 {
                                        Rectangle()
                                            .fill(DashboardPalette.geminiIndigo)
                                            .frame(width: max(3, width * (Double(totalInput) / Double(breakdownTotal))))
                                    }
                                    if totalCached > 0 {
                                        Rectangle()
                                            .fill(DashboardPalette.antigravityTeal)
                                            .frame(width: max(3, width * (Double(totalCached) / Double(breakdownTotal))))
                                    }
                                    if totalOutput > 0 {
                                        Rectangle()
                                            .fill(DashboardPalette.outputLavender)
                                            .frame(width: max(3, width * (Double(totalOutput) / Double(breakdownTotal))))
                                    }
                                }
                                .frame(width: width, alignment: .leading)
                                .clipShape(Capsule())
                            }
                        }
                    }
                    .frame(height: 7)

                    HStack(spacing: 8) {
                        compactLegendDot(
                            label: "\(GQuotaL10n.string(.dashboardSeriesInput, language: lang)) \(sharePercentLabel(totalInput, total: breakdownTotal))",
                            color: DashboardPalette.geminiIndigo
                        )
                        compactLegendDot(
                            label: "\(GQuotaL10n.string(.dashboardSeriesCached, language: lang)) \(sharePercentLabel(totalCached, total: breakdownTotal))",
                            color: DashboardPalette.antigravityTeal
                        )
                        compactLegendDot(
                            label: "\(GQuotaL10n.string(.dashboardSeriesOutput, language: lang)) \(sharePercentLabel(totalOutput, total: breakdownTotal))",
                            color: DashboardPalette.outputLavender
                        )
                    }
                }

                Spacer(minLength: 2)
                Divider()
                    .overlay(AuroraPalette.dividerColor(for: colorScheme))

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(GQuotaL10n.string(.dashboardKpiCache, language: lang))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            MiniTealProgressRing(ratio: metrics.cacheHitRate, size: 15)
                            Text(TokenFormatter.formatPercent(metrics.cacheHitRate))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    kpiMetricColumn(
                        label: GQuotaL10n.string(.dashboardKpiAvgPerMillion, language: lang),
                        value: "\(TokenCostEstimator.formatUSD(metrics.blendedCostPerMillionTokensUSD))/M"
                    )
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var localWorkloadBentoCard: some View {
        let sessionCount = max(data.efficiency.totalSessionsCount, data.sessions.count)
        let desktopCount = data.sessions.filter { $0.clientSource == .desktop }.count
        let cliCount = data.sessions.filter { $0.clientSource == .cli }.count
        let sessionCalls = data.sessions.reduce(0) { $0 + $1.callCount }
        let totalCalls = sessionCalls > 0 ? sessionCalls : data.dailyBuckets.reduce(0) { $0 + $1.callCount }
        let avgCostPerSession = sessionCount > 0 ? data.efficiency.totalEstimatedCostUSD / Double(sessionCount) : 0
        let formattedCalls = Self.integerFormatter.string(from: NSNumber(value: totalCalls)) ?? "\(totalCalls)"

        return DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                    Text(GQuotaL10n.string(.dashboardLocalWorkloadTitle, language: lang))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(Self.integerFormatter.string(from: NSNumber(value: sessionCount)) ?? "\(sessionCount)")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(GQuotaL10n.string(.dashboardLocalWorkloadSessionsUnit, language: lang))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            .lineLimit(1)
                    }

                    Text(GQuotaL10n.format(.dashboardLocalWorkloadSourceSplitFormat, language: lang, desktopCount, cliCount))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        .lineLimit(1)
                }

                Spacer(minLength: 2)
                Divider()
                    .overlay(AuroraPalette.dividerColor(for: colorScheme))

                HStack(spacing: 10) {
                    kpiMetricColumn(
                        label: GQuotaL10n.string(.dashboardLocalWorkloadTotalCalls, language: lang),
                        value: formattedCalls
                    )
                    kpiMetricColumn(
                        label: GQuotaL10n.string(.dashboardLocalWorkloadAvgPerSession, language: lang),
                        value: TokenCostEstimator.formatUSD(avgCostPerSession)
                    )
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var quotaGlanceBentoCard: some View {
        DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.dots.needle.33percent")
                        .font(.system(size: 13.5))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                    Text(GQuotaL10n.string(.dashboardOverviewQuotaGlanceTitle, language: lang))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button(action: onOpenQuotasResets) {
                        HStack(spacing: 2) {
                            Text(GQuotaL10n.string(.dashboardOverviewQuotaDetailsLink, language: lang))
                            Text("›")
                        }
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                quotaGlanceSection(snapshot: data.bundle.gemini)

                Divider()
                    .overlay(AuroraPalette.dividerColor(for: colorScheme).opacity(0.65))

                quotaGlanceSection(snapshot: data.bundle.antigravity)
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func quotaGlanceSection(snapshot: QuotaSnapshot) -> some View {
        let mode = data.bundle.preferences.displayMode
        let bothSignedOut = !data.bundle.isSignedIn
            && data.bundle.gemini.dataSource == .authRequired
            && data.bundle.antigravity.dataSource == .authRequired
        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 5) {
                PoolLogoBadge(pool: snapshot.service, size: 12)
                Text(snapshot.service.displayName)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                Spacer(minLength: 4)
                if !snapshot.dataSource.isHealthy {
                    StatusDotPill(
                        source: snapshot.dataSource,
                        compact: !(snapshot.dataSource == .authRequired && bothSignedOut)
                    )
                }
            }

            if snapshot.dataSource == .authRequired {
                HStack(spacing: 6) {
                    if !bothSignedOut {
                        Image(systemName: "person.crop.circle.badge.exclamationmark")
                            .font(.system(size: 11))
                            .foregroundStyle(AuroraPalette.statusTint(for: .authRequired))
                    }
                    Text(GQuotaL10n.string(
                        snapshot.service == .gemini ? .uiSignInGeminiRequired : .uiSignInAntigravityRequired,
                        language: lang
                    ))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    if !bothSignedOut {
                        Button(GQuotaL10n.string(.popoverSignIn, language: lang), action: onSignIn)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .tint(snapshot.service == .gemini ? DashboardPalette.geminiIndigo : DashboardPalette.antigravityTeal)
                    }
                }
                .padding(.vertical, 3)
            } else if snapshot.dataSource == .parseError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(AuroraPalette.statusTint(for: .parseError))
                    Text(GQuotaL10n.string(.uiQuotaUnavailableShort, language: lang))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        .lineLimit(1)
                }
                .padding(.vertical, 3)
            } else {
                compactPaceBarRow(
                    label: GQuotaL10n.string(.label5H, language: lang),
                    pool: snapshot.service,
                    window: snapshot.fiveHour,
                    mode: mode,
                    isPrimary: true
                )
                compactPaceBarRow(
                    label: GQuotaL10n.string(.labelWeek, language: lang),
                    pool: snapshot.service,
                    window: snapshot.weekly,
                    mode: mode,
                    isPrimary: false
                )

                if let secondary = snapshot.secondaryPool {
                    let secFH = PaceCalculator.displayRatio(remainingRatio: secondary.fiveHour.remainingRatio, mode: mode)
                    let secWK = PaceCalculator.displayRatio(remainingRatio: secondary.weekly.remainingRatio, mode: mode)
                    HStack(spacing: 4) {
                        Text(secondary.displayName)
                        Spacer(minLength: 4)
                        Text("\(TokenFormatter.formatPercent(secFH)) · \(TokenFormatter.formatPercent(secWK))")
                            .monospacedDigit()
                    }
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.9))
                    .lineLimit(1)
                }
            }
        }
        .help(quotaTooltipText(for: snapshot))
    }

    private func compactPaceBarRow(
        label: String,
        pool: PoolKind,
        window: QuotaWindow,
        mode: QuotaDisplayMode,
        isPrimary: Bool
    ) -> some View {
        let ratio = PaceCalculator.displayRatio(remainingRatio: window.remainingRatio, mode: mode)
        let paceMarker = PaceCalculator.paceMarkerRatio(for: window, mode: mode, at: data.referenceDate)
        let barHeight: CGFloat = isPrimary ? 7 : 5
        let gradient = isPrimary
            ? AuroraPalette.primaryGradient(for: pool, scheme: colorScheme)
            : AuroraPalette.weeklyPastelGradient(for: pool, scheme: colorScheme)

        return HStack(spacing: 7) {
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 34, alignment: .leading)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = max(ratio > 0 ? barHeight : 0, width * ratio)
                let markerX = min(max(2, width * paceMarker), width - 2)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AuroraPalette.trackFill(for: colorScheme))
                        .frame(height: barHeight)

                    Capsule()
                        .fill(gradient)
                        .frame(width: fillWidth, height: barHeight)

                    RoundedRectangle(cornerRadius: 1)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.95) : Color(red: 0.16, green: 0.20, blue: 0.28).opacity(0.92))
                        .frame(width: isPrimary ? 1.8 : 1.4, height: barHeight + 3.5)
                        .shadow(color: colorScheme == .dark ? Color.black.opacity(0.45) : Color.white.opacity(0.7), radius: 1, x: 0, y: 0)
                        .offset(x: markerX - 1)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: barHeight + 4)

            Text(TokenFormatter.formatPercent(ratio))
                .font(.system(size: isPrimary ? 11 : 10, weight: isPrimary ? .bold : .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isPrimary ? AuroraPalette.primaryText(for: colorScheme) : AuroraPalette.secondaryText(for: colorScheme))
                .frame(width: 34, alignment: .trailing)
        }
        .help(QuotaCountdownLabel.resolvedText(
            resetAt: window.resetAt,
            referenceDate: data.referenceDate,
            prefix: GQuotaL10n.string(.labelResetPrefix, language: lang),
            isLoading: data.isRefreshingQuota,
            language: lang
        ))
    }

    @ViewBuilder
    private func roiStatusBadge(summary: MonthlyBreakEvenSummary) -> some View {
        if summary.monthlyFeeUSD > 0, let roi = summary.roiMultiple {
            if roi >= 1.0 {
                StatusBadgeCapsule(
                    label: GQuotaL10n.format(.dashboardBreakEvenRoiFormat, language: lang, String(format: "%.1f", roi)),
                    tint: DashboardPalette.antigravityTeal
                )
            } else {
                let progress = min(99, max(0, Int((roi * 100).rounded())))
                StatusBadgeCapsule(
                    label: GQuotaL10n.format(.dashboardBreakEvenProgressFormat, language: lang, progress),
                    tint: DashboardPalette.geminiIndigo
                )
            }
        }
    }

    private func subscriptionCostText(monthlyFeeUSD: Double) -> Text {
        let safeFee = monthlyFeeUSD.isFinite ? max(0, monthlyFeeUSD) : 0
        guard safeFee > 0 else {
            return Text(GQuotaL10n.string(.dashboardOverviewFreePlanBadge, language: lang))
        }
        let feeText = String(format: "$%.2f", safeFee)
        return Text(GQuotaL10n.format(.dashboardOverviewPlanCostFormat, language: lang, feeText))
    }

    private func roiDeltaBadge(summary: MonthlyBreakEvenSummary) -> some View {
        let reached = summary.currentCumulativeUSD >= summary.monthlyFeeUSD
        let label: String
        if reached {
            let saved = summary.currentCumulativeUSD - summary.monthlyFeeUSD
            label = GQuotaL10n.format(.dashboardOverviewSavedFormat, language: lang, TokenCostEstimator.formatUSD(saved))
        } else {
            label = GQuotaL10n.format(.dashboardOverviewRemainingFormat, language: lang, TokenCostEstimator.formatUSD(summary.remainingToBreakEvenUSD))
        }
        return Text(label)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.82))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(AuroraPalette.secondaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.14 : 0.08))
            )
    }

    private func compactLegendDot(label: String, color: Color) -> some View {
        HStack(spacing: 3.5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func sharePercentLabel(_ part: Int, total: Int) -> String {
        guard total > 0 else { return "0%" }
        return TokenFormatter.formatPercent(Double(part) / Double(total))
    }

    private func quotaTooltipText(for snapshot: QuotaSnapshot) -> String {
        let fh = QuotaCountdownLabel.resolvedText(
            resetAt: snapshot.fiveHour.resetAt,
            referenceDate: data.referenceDate,
            isLoading: data.isRefreshingQuota,
            language: lang
        )
        let wk = QuotaCountdownLabel.resolvedText(
            resetAt: snapshot.weekly.resetAt,
            referenceDate: data.referenceDate,
            isLoading: data.isRefreshingQuota,
            language: lang
        )
        return GQuotaL10n.format(.ringTooltipFormat, language: lang, snapshot.service.displayName, fh, wk)
    }

    private func kpiMetricColumn(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Row 2 Trend Chart

    private func trendChartBentoCard(breakEvenSummary: MonthlyBreakEvenSummary) -> some View {
        let effectiveMode: OverviewTrendMode = isSubscriptionAvailable ? trendChartMode : .dailyBurn

        return DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: isShowingSignInBanner ? 6 : 8) {
                HStack(spacing: 10) {
                    Text(
                        effectiveMode == .dailyBurn
                            ? GQuotaL10n.string(.dashboardTrendTitle, language: lang)
                            : GQuotaL10n.string(.dashboardBreakEvenTitle, language: lang)
                    )
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                    Spacer()

                    if effectiveMode == .dailyBurn {
                        HStack(spacing: 10) {
                            legendDot(label: GQuotaL10n.string(.dashboardSeriesInput, language: lang), color: DashboardPalette.geminiIndigo)
                            legendDot(label: GQuotaL10n.string(.dashboardSeriesCached, language: lang), color: DashboardPalette.antigravityTeal)
                            legendDot(label: GQuotaL10n.string(.dashboardSeriesOutput, language: lang), color: DashboardPalette.outputLavender)
                            legendDot(label: GQuotaL10n.string(.dashboardSeriesCost, language: lang), color: DashboardPalette.costAmber)
                        }
                    } else {
                        breakEvenSummaryHeaderPills(summary: breakEvenSummary)
                    }

                    if isSubscriptionAvailable {
                        DashboardSegmentedControl(
                            options: [
                                (.dailyBurn, GQuotaL10n.string(.dashboardTrendModeCost, language: lang)),
                                (.breakEven, GQuotaL10n.string(.dashboardTrendModeBreakEven, language: lang))
                            ],
                            selection: $trendChartMode
                        )
                    }
                }

                if effectiveMode == .dailyBurn {
                    tokenAndCostChart
                } else {
                    monthlyBreakEvenChart(summary: breakEvenSummary)
                }
            }
        }
    }

    @ViewBuilder
    private func breakEvenSummaryHeaderPills(summary: MonthlyBreakEvenSummary) -> some View {
        HStack(spacing: 8) {
            legendDot(
                label: "\(GQuotaL10n.string(.dashboardBreakEvenCumulativeLabel, language: lang)) \(TokenCostEstimator.formatUSD(summary.currentCumulativeUSD))",
                color: DashboardPalette.antigravityTeal
            )

            if summary.monthlyFeeUSD > 0 {
                legendDot(
                    label: "\(GQuotaL10n.string(.dashboardBreakEvenLineLabel, language: lang)) \(TokenCostEstimator.formatUSD(summary.monthlyFeeUSD))",
                    color: DashboardPalette.costAmber
                )

                roiStatusBadge(summary: summary)

                if let reachedDay = summary.breakEvenDayNumber {
                    StatusBadgeCapsule(
                        label: GQuotaL10n.format(.dashboardBreakEvenReachedFormat, language: lang, reachedDay),
                        tint: DashboardPalette.antigravityTeal
                    )
                } else {
                    StatusBadgeCapsule(
                        label: GQuotaL10n.format(.dashboardBreakEvenRemainingFormat, language: lang, TokenCostEstimator.formatUSD(summary.remainingToBreakEvenUSD)),
                        tint: DashboardPalette.costAmber
                    )
                }
            } else {
                StatusBadgeCapsule(
                    label: GQuotaL10n.string(.dashboardBreakEvenFreePlan, language: lang),
                    tint: DashboardPalette.antigravityTeal
                )
            }
        }
    }

    @ViewBuilder
    private var tokenAndCostChart: some View {
        if !data.hasAuthorizedLocalDirectory && data.dailyBuckets.isEmpty {
            compactAuthPlaceholder
        } else if data.dailyBuckets.isEmpty {
            emptyChartPlaceholder
        } else {
            let chartBuckets = rollingDailyBuckets()
            let maxTokens = Double(max(1, chartBuckets.map(\.totalTokens).max() ?? 1))
            let maxCost = max(0.01, chartBuckets.map(\.estimatedCostUSD).max() ?? 0.01)
            let hoveredBucket = hoveredDateKey.flatMap { key in chartBuckets.first { $0.dateKey == key } }

            Chart {
                ForEach(chartBuckets) { bucket in
                    BarMark(
                        x: .value("Date", bucket.dateKey),
                        y: .value("Tokens", bucket.inputTokens)
                    )
                    .foregroundStyle(DashboardPalette.geminiIndigo)

                    BarMark(
                        x: .value("Date", bucket.dateKey),
                        y: .value("Tokens", bucket.cachedTokens)
                    )
                    .foregroundStyle(DashboardPalette.antigravityTeal)

                    BarMark(
                        x: .value("Date", bucket.dateKey),
                        y: .value("Tokens", bucket.outputTokens + bucket.thinkingTokens)
                    )
                    .foregroundStyle(DashboardPalette.outputLavender)

                    let scaledCost = (bucket.estimatedCostUSD / maxCost) * maxTokens
                    LineMark(
                        x: .value("Date", bucket.dateKey),
                        y: .value("CostScaled", scaledCost),
                        series: .value("Series", "Cost")
                    )
                    .foregroundStyle(DashboardPalette.costAmber)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    PointMark(
                        x: .value("Date", bucket.dateKey),
                        y: .value("CostScaled", scaledCost)
                    )
                    .foregroundStyle(DashboardPalette.costAmber)
                    .symbolSize(hoveredDateKey == bucket.dateKey ? 42 : 18)
                }

                if let hoveredBucket {
                    let anchorY = max(
                        Double(hoveredBucket.totalTokens),
                        (hoveredBucket.estimatedCostUSD / maxCost) * maxTokens
                    )
                    RuleMark(x: .value("Selected", hoveredBucket.dateKey))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .zIndex(5)

                    PointMark(
                        x: .value("Date", hoveredBucket.dateKey),
                        y: .value("HoverAnchor", anchorY)
                    )
                    .opacity(0)
                    .annotation(
                        position: .top,
                        alignment: .center,
                        spacing: 8,
                        overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))
                    ) {
                        HStack(spacing: 10) {
                            Text(hoveredBucket.dateKey)
                                .fontWeight(.bold)
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                            Text("In \(TokenFormatter.formatCompactCount(hoveredBucket.inputTokens))")
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            Text("Cache \(TokenFormatter.formatCompactCount(hoveredBucket.cachedTokens))")
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            Text("Out \(TokenFormatter.formatCompactCount(hoveredBucket.outputTokens + hoveredBucket.thinkingTokens))")
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            Text(TokenCostEstimator.formatUSD(hoveredBucket.estimatedCostUSD))
                                .fontWeight(.bold)
                                .foregroundStyle(DashboardPalette.costAmber)
                        }
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(AuroraPalette.cardFill(for: colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(AuroraPalette.cardBorder(for: colorScheme), lineWidth: 1)
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.14),
                            radius: 8,
                            x: 0,
                            y: 3
                        )
                    }
                    .zIndex(10)
                }
            }
            .chartYScale(domain: 0...(maxTokens * 1.28))
            .chartXAxis {
                AxisMarks(values: sampledDateKeys(from: chartBuckets.map(\.dateKey))) { value in
                    AxisValueLabel {
                        if let key = value.as(String.self) {
                            Text(shortDateLabel(key))
                                .font(.system(size: 10, design: .rounded))
                                .fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                        .foregroundStyle(AuroraPalette.dividerColor(for: colorScheme))
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            Text(TokenFormatter.formatCompactCount(Int(num)))
                                .font(.system(size: 10, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                }
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            let usd = (num / maxTokens) * maxCost
                            Text(TokenCostEstimator.formatUSD(usd))
                                .font(.system(size: 10, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(DashboardPalette.costAmber)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                guard let relativeX = ChartHoverGeometryHelper.relativePlotX(
                                    locationX: location.x,
                                    plotAnchor: proxy.plotFrame,
                                    geometry: geometry
                                ) else {
                                    hoveredDateKey = nil
                                    return
                                }
                                hoveredDateKey = proxy.value(atX: relativeX, as: String.self)
                            case .ended:
                                hoveredDateKey = nil
                            }
                        }
                }
            }
            .frame(height: isShowingSignInBanner ? 96 : 126)
        }
    }

    @ViewBuilder
    private func monthlyBreakEvenChart(summary: MonthlyBreakEvenSummary) -> some View {
        if !data.hasAuthorizedLocalDirectory && summary.points.allSatisfy({ $0.dailyCostUSD <= 0 }) {
            compactAuthPlaceholder
        } else if summary.points.isEmpty {
            emptyChartPlaceholder
        } else {
            let maxY = max(0.5, max(summary.currentCumulativeUSD, summary.monthlyFeeUSD) * 1.28)
            let firstDay = summary.points.first?.dayNumber ?? 1
            let lastDay = summary.points.last?.dayNumber ?? 1
            let dayToDateKey = Dictionary(uniqueKeysWithValues: summary.points.map { ($0.dayNumber, $0.dateKey) })
            let sampledDays = sampledDayNumbers(from: summary.points.map(\.dayNumber))
            let hoveredPoint = hoveredBreakEvenDateKey.flatMap { key in
                summary.points.first { $0.dateKey == key }
            }

            Chart {
                ForEach(summary.points) { point in
                    AreaMark(
                        x: .value("Day", point.dayNumber),
                        y: .value("Cumulative", point.cumulativeCostUSD)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                DashboardPalette.antigravityTeal.opacity(0.32),
                                DashboardPalette.antigravityTeal.opacity(0.03)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Day", point.dayNumber),
                        y: .value("Cumulative", point.cumulativeCostUSD)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(DashboardPalette.antigravityTeal)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                    if hoveredBreakEvenDateKey == point.dateKey || point.dateKey == summary.breakEvenDateKey {
                        PointMark(
                            x: .value("Day", point.dayNumber),
                            y: .value("Cumulative", point.cumulativeCostUSD)
                        )
                        .foregroundStyle(point.dateKey == summary.breakEvenDateKey ? DashboardPalette.costAmber : DashboardPalette.antigravityTeal)
                        .symbolSize(hoveredBreakEvenDateKey == point.dateKey ? 48 : 34)
                    }
                }

                if summary.monthlyFeeUSD > 0 {
                    RuleMark(y: .value("BreakEven", summary.monthlyFeeUSD))
                        .foregroundStyle(DashboardPalette.costAmber)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("\(GQuotaL10n.string(.dashboardBreakEvenLineLabel, language: lang)) \(TokenCostEstimator.formatUSD(summary.monthlyFeeUSD))")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(DashboardPalette.costAmber)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(AuroraPalette.cardFill(for: colorScheme).opacity(0.9))
                                )
                        }
                }

                if let hoveredPoint {
                    RuleMark(x: .value("Selected", hoveredPoint.dayNumber))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .zIndex(5)

                    PointMark(
                        x: .value("Day", hoveredPoint.dayNumber),
                        y: .value("HoverAnchor", hoveredPoint.cumulativeCostUSD)
                    )
                    .opacity(0)
                    .annotation(
                        position: .top,
                        alignment: .center,
                        spacing: 8,
                        overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))
                    ) {
                        HStack(spacing: 10) {
                            Text(hoveredPoint.dateKey)
                                .fontWeight(.bold)
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                            Text(GQuotaL10n.format(.dashboardBreakEvenDailyDeltaFormat, language: lang, TokenCostEstimator.formatUSD(hoveredPoint.dailyCostUSD)))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            Text("\(GQuotaL10n.string(.dashboardBreakEvenCumulativeLabel, language: lang)) \(TokenCostEstimator.formatUSD(hoveredPoint.cumulativeCostUSD))")
                                .fontWeight(.bold)
                                .foregroundStyle(DashboardPalette.antigravityTeal)
                        }
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(AuroraPalette.cardFill(for: colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(AuroraPalette.cardBorder(for: colorScheme), lineWidth: 1)
                        )
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.14),
                            radius: 8,
                            x: 0,
                            y: 3
                        )
                    }
                    .zIndex(10)
                }
            }
            .chartXScale(domain: firstDay...max(firstDay, lastDay))
            .chartYScale(domain: 0...maxY)
            .chartXAxis {
                AxisMarks(values: sampledDays) { value in
                    let day = value.as(Int.self) ?? firstDay
                    let key = dayToDateKey[day] ?? ""
                    let anchor: UnitPoint = day == lastDay ? .topTrailing : (day == firstDay ? .topLeading : .top)
                    AxisValueLabel(anchor: anchor) {
                        Text(shortDateLabel(key))
                            .font(.system(size: 10, design: .rounded))
                            .fixedSize()
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                        .foregroundStyle(AuroraPalette.dividerColor(for: colorScheme))
                    AxisValueLabel {
                        if let usd = value.as(Double.self) {
                            Text(TokenCostEstimator.formatUSD(usd))
                                .font(.system(size: 10, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                guard let relativeX = ChartHoverGeometryHelper.relativePlotX(
                                    locationX: location.x,
                                    plotAnchor: proxy.plotFrame,
                                    geometry: geometry
                                ),
                                let rawDay = proxy.value(atX: relativeX, as: Double.self) else {
                                    hoveredBreakEvenDateKey = nil
                                    return
                                }
                                let clampedDay = min(lastDay, max(firstDay, Int(rawDay.rounded())))
                                hoveredBreakEvenDateKey = dayToDateKey[clampedDay]
                            case .ended:
                                hoveredBreakEvenDateKey = nil
                            }
                        }
                }
            }
            .frame(height: 126)
        }
    }

    // MARK: - Row 3 Cards

    private var costBreakdownCard: some View {
        DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(GQuotaL10n.string(.dashboardRankingTitle, language: lang))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    Spacer()
                    DashboardSegmentedControl(
                        options: [
                            (.projects, GQuotaL10n.string(.dashboardRankingProjects, language: lang)),
                            (.models, GQuotaL10n.string(.dashboardRankingModels, language: lang)),
                            (.dates, GQuotaL10n.string(.dashboardRankingDates, language: lang))
                        ],
                        selection: $breakdownDimension
                    )
                }

                let rows = breakdownRows()
                if rows.isEmpty {
                    Text(GQuotaL10n.string(.dashboardNoData, language: lang))
                        .font(.system(size: 12))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
                } else {
                    VStack(spacing: 8) {
                        ForEach(rows.prefix(5)) { row in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(row.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 8)
                                    Text("\(TokenCostEstimator.formatUSD(row.cost)) · \(TokenFormatter.formatPercent(row.share))")
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(AuroraPalette.trackFill(for: colorScheme))
                                        Capsule()
                                            .fill(row.tint)
                                            .frame(width: max(4, geo.size.width * QuotaWindow.clamp(row.share)))
                                    }
                                }
                                .frame(height: 5)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activityAndResetsCard: some View {
        let weeklyResets = QuotaResetDetector.resolvedLatestWeeklyResets(
            from: data.resetEvents,
            bundle: data.bundle,
            referenceDate: data.referenceDate
        )
        let resetMarkers: [String: [HeatmapResetMarker]] = isLocalMode ? [:] : buildWeeklyResetMarkers(from: weeklyResets)
        let peakDayTokens = data.dailyBuckets.map(\.totalTokens).max() ?? 0

        return DashboardBentoCard(padding: 11) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(GQuotaL10n.string(.dashboardActivityTitle, language: lang))
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                            .lineLimit(1)
                        Text(GQuotaL10n.format(.dashboardActivitySubtitleFormat, language: lang, 20))
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.8))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if peakDayTokens > 0 {
                        Text(GQuotaL10n.format(
                            .dashboardActivityPeakDayFormat,
                            language: lang,
                            TokenFormatter.formatCompactCount(peakDayTokens)
                        ))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.65))
                        )
                        .lineLimit(1)
                    }
                }

                ActivityHeatmapGridView(
                    dailyBuckets: data.dailyBuckets,
                    weeksCount: 20,
                    referenceDate: data.referenceDate,
                    language: lang,
                    resetMarkers: resetMarkers,
                    showResetLegend: false
                )

                Divider()
                    .overlay(AuroraPalette.dividerColor(for: colorScheme))

                if isLocalMode {
                    localActivityStatsFooter
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(GQuotaL10n.string(.dashboardLatestWeeklyResetLabel, language: lang))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(GQuotaL10n.string(.dashboardActivityResetHint, language: lang))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.72))
                                .lineLimit(1)
                        }

                        weeklyResetSummaryRow(
                            service: .gemini,
                            tint: DashboardPalette.geminiIndigo,
                            resolution: weeklyResets.gemini
                        )
                        weeklyResetSummaryRow(
                            service: .antigravity,
                            tint: DashboardPalette.costAmber,
                            resolution: weeklyResets.antigravity
                        )
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var localActivityStatsFooter: some View {
        let activeDays = max(data.efficiency.activeDaysCount, data.dailyBuckets.filter { $0.totalTokens > 0 }.count)
        let streakDays = computeActiveStreakDays()
        let avgDailyTokens = activeDays > 0 ? Double(data.efficiency.totalTokens) / Double(activeDays) : 0

        return HStack(spacing: 0) {
            localActivityStatColumn(
                label: GQuotaL10n.string(.dashboardActivityStreakLabel, language: lang),
                value: GQuotaL10n.format(.dashboardActivityDaysCountFormat, language: lang, streakDays)
            )
            Divider()
                .overlay(AuroraPalette.dividerColor(for: colorScheme))
                .frame(height: 28)
            localActivityStatColumn(
                label: GQuotaL10n.string(.dashboardActivityTotalActiveLabel, language: lang),
                value: GQuotaL10n.format(.dashboardActivityDaysCountFormat, language: lang, activeDays)
            )
            Divider()
                .overlay(AuroraPalette.dividerColor(for: colorScheme))
                .frame(height: 28)
            localActivityStatColumn(
                label: GQuotaL10n.string(.dashboardActivityDailyAvgTokensLabel, language: lang),
                value: TokenFormatter.formatCompactCount(Int(avgDailyTokens.rounded()))
            )
        }
        .padding(.vertical, 4)
    }

    private func localActivityStatColumn(label: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
    }

    private func computeActiveStreakDays(calendar: Calendar = .current) -> Int {
        let activeKeys = Set(data.dailyBuckets.filter { $0.totalTokens > 0 }.map(\.dateKey))
        guard !activeKeys.isEmpty else { return 0 }

        let fmt = DateFormatter()
        fmt.calendar = calendar
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = calendar.timeZone
        fmt.dateFormat = "yyyy-MM-dd"

        var cursor = calendar.startOfDay(for: data.referenceDate)
        if !activeKeys.contains(fmt.string(from: cursor)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor),
                  activeKeys.contains(fmt.string(from: yesterday)) else {
                return 0
            }
            cursor = yesterday
        }

        var streak = 0
        while activeKeys.contains(fmt.string(from: cursor)) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    private static let integerFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private func buildWeeklyResetMarkers(
        from weeklyResets: (gemini: WeeklyResetDisplayResolution?, antigravity: WeeklyResetDisplayResolution?)
    ) -> [String: [HeatmapResetMarker]] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Calendar.current.timeZone
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = cal.timeZone
        fmt.dateFormat = "yyyy-MM-dd"

        var markers: [String: [HeatmapResetMarker]] = [:]
        func appendResolution(_ resolution: WeeklyResetDisplayResolution?, service: PoolKind) {
            let resetDate: Date?
            switch resolution {
            case .recorded(let event):
                resetDate = event.detectedAt
            case .inferred(_, let date):
                resetDate = date
            case nil:
                resetDate = nil
            }
            guard let resetDate else { return }
            let key = fmt.string(from: resetDate)
            markers[key, default: []].append(HeatmapResetMarker(service: service, resetAt: resetDate))
        }

        appendResolution(weeklyResets.gemini, service: .gemini)
        appendResolution(weeklyResets.antigravity, service: .antigravity)
        return markers
    }

    private func relativeDaysLabel(for date: Date) -> String {
        let cal = Calendar.current
        let fromDay = cal.startOfDay(for: date)
        let toDay = cal.startOfDay(for: data.referenceDate)
        let days = max(0, cal.dateComponents([.day], from: fromDay, to: toDay).day ?? 0)
        if days == 0 {
            return GQuotaL10n.string(.dashboardActivityToday, language: lang)
        }
        return GQuotaL10n.format(.dashboardActivityDaysAgoFormat, language: lang, days)
    }

    private func weeklyResetSummaryRow(
        service: PoolKind,
        tint: Color,
        resolution: WeeklyResetDisplayResolution?
    ) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(resolution == nil ? tint.opacity(0.45) : tint)
                .frame(width: 6.5, height: 6.5)

            Text(service.displayName)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                .frame(width: 72, alignment: .leading)
                .lineLimit(1)

            switch resolution {
            case .recorded(let event):
                Text(QuotaResetDetector.formatSummaryTimestamp(event.detectedAt))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    .lineLimit(1)

                Text("· \(relativeDaysLabel(for: event.detectedAt))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.8))
                    .lineLimit(1)

                Spacer(minLength: 4)

                StatusBadgeCapsule(
                    label: GQuotaL10n.string(
                        event.kind == .scheduled ? .dashboardResetScheduled : .dashboardResetUnexpected,
                        language: lang
                    ),
                    tint: event.kind == .scheduled
                        ? DashboardPalette.antigravityTeal
                        : DashboardPalette.costAmber
                )

            case .inferred(_, let resetAt):
                Text(QuotaResetDetector.formatSummaryTimestamp(resetAt))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    .lineLimit(1)

                Text("· \(relativeDaysLabel(for: resetAt))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.8))
                    .lineLimit(1)

                Spacer(minLength: 4)

                StatusBadgeCapsule(
                    label: GQuotaL10n.string(.dashboardResetInferred, language: lang),
                    tint: AuroraPalette.secondaryText(for: colorScheme)
                )

            case nil:
                Text("—")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

                Spacer(minLength: 4)

                StatusBadgeCapsule(
                    label: GQuotaL10n.string(.dashboardNoWeeklyResetRecord, language: lang),
                    tint: AuroraPalette.secondaryText(for: colorScheme)
                )
            }
        }
    }

    // MARK: - Helpers

    private struct BreakdownRow: Identifiable {
        let id: String
        let title: String
        let cost: Double
        let share: Double
        let tint: Color
    }

    private func breakdownRows() -> [BreakdownRow] {
        switch breakdownDimension {
        case .projects:
            return data.projectSummaries.map {
                BreakdownRow(id: $0.id, title: $0.projectName, cost: $0.estimatedCostUSD, share: $0.costShareRatio, tint: DashboardPalette.geminiIndigo)
            }
        case .models:
            return data.modelSummaries.map {
                BreakdownRow(id: $0.id, title: $0.modelName, cost: $0.estimatedCostUSD, share: $0.costShareRatio, tint: DashboardPalette.antigravityTeal)
            }
        case .dates:
            let totalCost = max(0.000001, data.dailyBuckets.reduce(0.0) { $0 + $1.estimatedCostUSD })
            let totalTokens = max(1, data.dailyBuckets.reduce(0) { $0 + $1.totalTokens })
            let sorted = data.dailyBuckets.sorted {
                if abs($0.estimatedCostUSD - $1.estimatedCostUSD) > 1e-6 {
                    return $0.estimatedCostUSD > $1.estimatedCostUSD
                }
                return $0.totalTokens > $1.totalTokens
            }
            return sorted.map { day in
                let share = data.efficiency.totalEstimatedCostUSD > 0
                    ? day.estimatedCostUSD / totalCost
                    : Double(day.totalTokens) / Double(totalTokens)
                return BreakdownRow(id: day.dateKey, title: day.dateKey, cost: day.estimatedCostUSD, share: share, tint: DashboardPalette.outputLavender)
            }
        }
    }

    private var emptyChartPlaceholder: some View {
        Text(GQuotaL10n.string(.dashboardNoData, language: lang))
            .font(.system(size: 12.5))
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .center)
    }

    private var compactAuthPlaceholder: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(DashboardPalette.antigravityTeal)
                Text(GQuotaL10n.string(.dashboardAuthGuideTitle, language: lang))
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
            }
            Text(GQuotaL10n.string(.dashboardAuthGuideBody, language: lang))
                .font(.system(size: 11.5))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Button(action: onAuthorizeDirectory) {
                Text(GQuotaL10n.string(.dashboardAuthGuideCTA, language: lang))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(DashboardPalette.antigravityTeal)
        }
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .center)
    }

    private func legendDot(label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
        }
    }

    private func rollingDailyBuckets(calendar: Calendar = .current) -> [DailyUsageBucket] {
        let days = max(1, data.selectedRange.dayCount ?? 90)
        let dayFmt = DateFormatter()
        dayFmt.calendar = calendar
        dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.timeZone = calendar.timeZone
        dayFmt.dateFormat = "yyyy-MM-dd"

        var byKey: [String: DailyUsageBucket] = [:]
        for bucket in data.dailyBuckets {
            byKey[bucket.dateKey] = bucket
        }

        let startOfToday = calendar.startOfDay(for: data.referenceDate)
        let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: startOfToday) ?? startOfToday

        return (0..<days).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: startDate) ?? startDate
            let key = dayFmt.string(from: date)
            return byKey[key] ?? DailyUsageBucket(
                dateKey: key,
                date: date,
                inputTokens: 0,
                outputTokens: 0,
                totalTokens: 0,
                estimatedCostUSD: 0
            )
        }
    }

    private func rangeTitle(for range: UsageDateRangeFilter) -> String {
        switch range {
        case .sevenDays: return GQuotaL10n.string(.dashboardRange7D, language: lang)
        case .thirtyDays: return GQuotaL10n.string(.dashboardRange30D, language: lang)
        case .ninetyDays: return GQuotaL10n.string(.dashboardRange90D, language: lang)
        case .all: return GQuotaL10n.string(.dashboardRange90D, language: lang)
        }
    }

    private func sampledDateKeys(from keys: [String]) -> [String] {
        guard keys.count > 6 else { return keys }
        let strideStep = max(1, keys.count / 5)
        return keys.enumerated().compactMap { idx, val in
            (idx % strideStep == 0 || idx == keys.count - 1) ? val : nil
        }
    }

    private func sampledDayNumbers(from days: [Int]) -> [Int] {
        guard days.count > 6 else { return days }
        let strideStep = max(1, days.count / 5)
        return days.enumerated().compactMap { idx, val in
            (idx % strideStep == 0 || idx == days.count - 1) ? val : nil
        }
    }

    private func shortDateLabel(_ dateKey: String) -> String {
        if dateKey.count >= 10 {
            return String(dateKey.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
        }
        return dateKey
    }
}

private struct MiniTealProgressRing: View {
    let ratio: Double
    let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Circle()
                .stroke(AuroraPalette.trackFill(for: colorScheme), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: max(0.02, QuotaWindow.clamp(ratio)))
                .stroke(DashboardPalette.antigravityTeal, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}
