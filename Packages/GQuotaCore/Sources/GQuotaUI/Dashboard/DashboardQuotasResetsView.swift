import SwiftUI
import Charts
import GQuotaCore

/// Detailed live quota breakdown, weekly quota burndown chart, and reset event timeline.
public struct DashboardQuotasResetsView: View {
    public enum LayoutMode: Equatable, Sendable {
        case loading
        case offlineEmpty
        case quotaCards
    }

    public let data: DashboardPresentationData
    public let onSignIn: () -> Void
    public let onRetry: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    @State private var selectedBurndownService: PoolKind
    @State private var hoveredPoint: WeeklyBurndownPoint?

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public static func layoutMode(for data: DashboardPresentationData) -> LayoutMode {
        let hasAnyQuota = data.bundle.gemini.hasUsableQuota || data.bundle.antigravity.hasUsableQuota
        if hasAnyQuota {
            return .quotaCards
        }
        if data.isRefreshingQuota
            && data.bundle.gemini.dataSource == .authRequired
            && data.bundle.antigravity.dataSource == .authRequired {
            return .loading
        }
        return .offlineEmpty
    }

    public init(
        data: DashboardPresentationData,
        initialBurndownService: PoolKind = .gemini,
        onSignIn: @escaping () -> Void = {},
        onRetry: (() -> Void)? = nil
    ) {
        self.data = data
        self._selectedBurndownService = State(initialValue: initialBurndownService)
        self.onSignIn = onSignIn
        self.onRetry = onRetry
    }

    public var body: some View {
        let timelineEntries = QuotaResetDetector.resolvedTimelineEntries(
            from: data.resetEvents,
            bundle: data.bundle,
            range: data.selectedRange,
            referenceDate: data.referenceDate
        )
        let mode = Self.layoutMode(for: data)

        GeometryReader { viewport in
            DashboardScrollContainer {
                switch mode {
                case .loading:
                    VStack(alignment: .leading, spacing: 10) {
                        loadingStateBanner
                        if !timelineEntries.isEmpty {
                            resetTimelineCard(entries: timelineEntries, showEmptyPlaceholder: false)
                        }
                    }
                    .padding(DashboardLayout.pagePadding)

                case .offlineEmpty:
                    VStack(alignment: .leading, spacing: 10) {
                        offlineEmptyBanner
                        if !timelineEntries.isEmpty {
                            resetTimelineCard(entries: timelineEntries, showEmptyPlaceholder: false)
                        }
                        if hasLocalTokenSummaryData {
                            localTokenSummaryCard
                        }
                    }
                    .padding(DashboardLayout.pagePadding)

                case .quotaCards:
                    DashboardAdaptiveBentoLayout(
                        spacing: 10,
                        minTotalHeight: max(0, viewport.size.height - DashboardLayout.pagePadding * 2),
                        flexibleIndex: 1,
                        maxFlexibleHeight: 360
                    ) {
                        HStack(alignment: .top, spacing: 12) {
                            detailedQuotaCard(data.bundle.gemini)
                            detailedQuotaCard(data.bundle.antigravity)
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        weeklyBurndownCard

                        resetTimelineCard(entries: timelineEntries, showEmptyPlaceholder: true)
                    }
                    .padding(DashboardLayout.pagePadding)
                }
            }
        }
        .onAppear {
            selectAvailableBurndownServiceIfNeeded()
        }
        .onChange(of: data.bundle) { _, _ in
            selectAvailableBurndownServiceIfNeeded()
        }
    }

    private var hasLocalTokenSummaryData: Bool {
        data.efficiency.totalTokens > 0
            || data.bundle.antigravity.localTokens.todayTokens > 0
            || data.bundle.antigravity.localTokens.weekTokens > 0
    }

    private func selectAvailableBurndownServiceIfNeeded() {
        let currentSnapshot = data.bundle.snapshot(for: selectedBurndownService)
        guard !currentSnapshot.hasUsableQuota else { return }
        let fallback: PoolKind = selectedBurndownService == .gemini ? .antigravity : .gemini
        if data.bundle.snapshot(for: fallback).hasUsableQuota {
            selectedBurndownService = fallback
        }
    }

    private var loadingStateBanner: some View {
        DashboardBentoCard(padding: 16) {
            HStack(spacing: 10) {
                PureLoadingSpinner(size: 14, tint: AuroraPalette.accentColor(for: .gemini))
                Text(GQuotaL10n.string(.uiUpdatingData, language: lang))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                Spacer()
            }
        }
    }

    private var offlineEmptyBanner: some View {
        let combinedError = QuotaErrorFormatter.combinedFriendlyError(
            geminiDetail: data.bundle.geminiErrorDetail,
            antigravityDetail: data.bundle.antigravityErrorDetail,
            language: lang
        )
        let isNetwork = QuotaErrorFormatter.isNetworkError(data.bundle.geminiErrorDetail)
            || QuotaErrorFormatter.isNetworkError(data.bundle.antigravityErrorDetail)

        return DashboardBentoCard(padding: 14) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(AuroraPalette.statusTint(for: .stale).opacity(colorScheme == .dark ? 0.18 : 0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: isNetwork ? "wifi.slash" : "exclamationmark.icloud")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AuroraPalette.statusTint(for: .stale))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(GQuotaL10n.string(.uiOfflineBannerTitle, language: lang))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    Text(combinedError ?? GQuotaL10n.string(.uiOfflineBannerDefaultBody, language: lang))
                        .font(.system(size: 12))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if let onRetry {
                    Button(action: onRetry) {
                        HStack(spacing: 5) {
                            if data.isRefreshingQuota {
                                PureLoadingSpinner(size: 11, tint: AuroraPalette.primaryText(for: colorScheme))
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(GQuotaL10n.string(.uiRetry, language: lang))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(AuroraPalette.trackFill(for: colorScheme))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(data.isRefreshingQuota)
                }
            }
        }
    }

    private var localTokenSummaryCard: some View {
        let todayTokens = data.bundle.antigravity.localTokens.todayTokens
        let weekTokens = data.bundle.antigravity.localTokens.weekTokens

        return DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DashboardPalette.antigravityTeal)
                    Text(GQuotaL10n.string(.popoverLocalSummaryTitle, language: lang))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    Spacer()
                }

                HStack(spacing: 12) {
                    localMetricBox(
                        label: GQuotaL10n.string(.popoverLocalToday, language: lang),
                        value: TokenFormatter.formatCompactCount(todayTokens)
                    )
                    localMetricBox(
                        label: GQuotaL10n.string(.popoverLocalWeek, language: lang),
                        value: TokenFormatter.formatCompactCount(weekTokens)
                    )
                    localMetricBox(
                        label: GQuotaL10n.string(.popoverLocal30DCost, language: lang),
                        value: TokenCostEstimator.formatUSD(data.efficiency.totalEstimatedCostUSD)
                    )
                    localMetricBox(
                        label: GQuotaL10n.string(.popoverLocalCacheHit, language: lang),
                        value: TokenFormatter.formatPercent(data.efficiency.cacheHitRate)
                    )
                }
            }
        }
    }

    private func localMetricBox(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(colorScheme == .dark ? 0.55 : 0.45))
        )
    }

    @ViewBuilder
    private func resetTimelineCard(entries: [ResetTimelineEntry], showEmptyPlaceholder: Bool) -> some View {
        if !entries.isEmpty || showEmptyPlaceholder {
            DashboardBentoCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(GQuotaL10n.string(.dashboardResetTimelineTitle, language: lang))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        Spacer()
                        Text("\(entries.count)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    }

                    if entries.isEmpty {
                        Text(GQuotaL10n.string(.dashboardNoResetDetected, language: lang))
                            .font(.system(size: 12.5))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .center)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                resetTimelineRow(entry)
                                if index < entries.count - 1 {
                                    Divider()
                                        .overlay(AuroraPalette.dividerColor(for: colorScheme))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Weekly Quota Burndown Card

    private var weeklyBurndownCard: some View {
        let selectedSnapshot = data.bundle.snapshot(for: selectedBurndownService)
        let series = WeeklyQuotaBurndownCalculator.buildSeries(
            for: selectedBurndownService,
            currentSnapshot: selectedSnapshot,
            quotaSamples: data.quotaSamples,
            resetEvents: data.resetEvents,
            referenceDate: data.referenceDate
        )
        let accentColor = burndownAccentColor(for: selectedBurndownService)

        return DashboardBentoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text(GQuotaL10n.string(.dashboardQuotasBurndownTitle, language: lang))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                        if let series {
                            Text("\(Self.dayMonthFormatter.string(from: series.cycleStart)) – \(Self.dayMonthFormatter.string(from: series.cycleEnd))")
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        }
                    }

                    Spacer()

                    if let series {
                        paceDeltaBadge(for: series)
                    }

                    DashboardSegmentedControl(
                        options: PoolKind.allCases.map { ($0, $0.displayName) },
                        selection: $selectedBurndownService
                    )
                }

                if let series {
                    HStack(spacing: 14) {
                        legendLineItem(
                            label: GQuotaL10n.string(.dashboardQuotasBurndownActual, language: lang),
                            color: accentColor,
                            dashed: false
                        )
                        legendLineItem(
                            label: GQuotaL10n.string(.dashboardQuotasBurndownIdeal, language: lang),
                            color: AuroraPalette.secondaryText(for: colorScheme).opacity(0.55),
                            dashed: true
                        )
                        legendLineItem(
                            label: GQuotaL10n.string(.dashboardQuotasBurndownNow, language: lang),
                            color: accentColor.opacity(0.65),
                            dashed: true
                        )
                        Spacer()
                    }

                    weeklyBurndownChart(series: series, accentColor: accentColor)
                } else {
                    burndownUnavailablePlaceholder(snapshot: selectedSnapshot)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: selectedBurndownService) { _, _ in
            hoveredPoint = nil
        }
    }

    @ViewBuilder
    private func weeklyBurndownChart(series: WeeklyBurndownSeries, accentColor: Color) -> some View {
        let dayTicks = cycleDayTicks(from: series.cycleStart, to: series.cycleEnd)
        let cycleSpan = max(1.0, series.cycleEnd.timeIntervalSince(series.cycleStart))
        let nowProgress = QuotaWindow.clamp(series.referenceDate.timeIntervalSince(series.cycleStart) / cycleSpan)
        let nowLabelAlignment: Alignment = nowProgress < 0.12 ? .leading : (nowProgress > 0.88 ? .trailing : .center)
        let labeledRefillIDs: Set<UUID> = {
            var kept = Set<UUID>()
            var lastLabeledProgress: Double?
            for event in series.unexpectedRefillEvents.sorted(by: { $0.detectedAt < $1.detectedAt }) {
                let progress = QuotaWindow.clamp(event.detectedAt.timeIntervalSince(series.cycleStart) / cycleSpan)
                if let last = lastLabeledProgress, progress - last < 0.15 {
                    continue
                }
                kept.insert(event.id)
                lastLabeledProgress = progress
            }
            return kept
        }()

        Chart {
            LineMark(
                x: .value("Time", series.cycleStart),
                y: .value("Remaining", 100.0),
                series: .value("Series", "Ideal")
            )
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.45))
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))

            LineMark(
                x: .value("Time", series.cycleEnd),
                y: .value("Remaining", 0.0),
                series: .value("Series", "Ideal")
            )
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.45))
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))

            ForEach(series.points) { point in
                AreaMark(
                    x: .value("Time", point.timestamp),
                    yStart: .value("Base", 0.0),
                    yEnd: .value("Remaining", point.remainingPercent)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            accentColor.opacity(colorScheme == .dark ? 0.30 : 0.24),
                            accentColor.opacity(0.02)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Time", point.timestamp),
                    y: .value("Remaining", point.remainingPercent),
                    series: .value("Series", "Actual")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(AuroraPalette.primaryGradient(for: series.service, scheme: colorScheme))
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }

            ForEach(series.unexpectedRefillEvents) { refillEvent in
                let eventProgress = QuotaWindow.clamp(refillEvent.detectedAt.timeIntervalSince(series.cycleStart) / cycleSpan)
                let nearNow = abs(nowProgress - eventProgress) < 0.18
                let shouldShowLabel = labeledRefillIDs.contains(refillEvent.id)
                let refillLabelAlignment: Alignment = {
                    if eventProgress < 0.15 { return .leading }
                    if eventProgress > 0.85 { return .trailing }
                    if nearNow {
                        return eventProgress <= nowProgress ? .trailing : .leading
                    }
                    return .center
                }()

                RuleMark(x: .value("UnexpectedRefill", refillEvent.detectedAt))
                    .foregroundStyle(DashboardPalette.costAmber.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                    .annotation(
                        position: .top,
                        alignment: refillLabelAlignment,
                        spacing: nearNow ? 16 : 4,
                        overflowResolution: .init(x: .fit(to: .plot), y: .disabled)
                    ) {
                        if shouldShowLabel {
                            Text(GQuotaL10n.string(.dashboardResetUnexpected, language: lang))
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(DashboardPalette.costAmber)
                                .fixedSize()
                        }
                    }
            }

            RuleMark(x: .value("Now", series.referenceDate))
                .foregroundStyle(accentColor.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(
                    position: .top,
                    alignment: nowLabelAlignment,
                    spacing: 4,
                    overflowResolution: .init(x: .fit(to: .plot), y: .disabled)
                ) {
                    Text(GQuotaL10n.string(.dashboardQuotasBurndownNow, language: lang))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(accentColor)
                        .fixedSize()
                }

            PointMark(
                x: .value("Time", series.referenceDate),
                y: .value("Remaining", series.currentRemainingPercent)
            )
            .foregroundStyle(accentColor)
            .symbolSize(46)

            if let hoveredPoint {
                let idealAtHover = series.idealRemainingRatio(at: hoveredPoint.timestamp)
                let deltaPct = Int(((hoveredPoint.remainingRatio - idealAtHover) * 100.0).rounded())
                let deltaText = deltaPct >= 0 ? "+\(deltaPct)%" : "\(deltaPct)%"

                RuleMark(x: .value("Hovered", hoveredPoint.timestamp))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .zIndex(5)

                PointMark(
                    x: .value("Time", hoveredPoint.timestamp),
                    y: .value("Remaining", hoveredPoint.remainingPercent)
                )
                .foregroundStyle(accentColor)
                .symbolSize(58)
                .annotation(
                    position: .top,
                    alignment: .center,
                    spacing: 8,
                    overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))
                ) {
                    HStack(spacing: 10) {
                        Text(QuotaResetDetector.formatSummaryTimestamp(hoveredPoint.timestamp))
                            .fontWeight(.bold)
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        Text("\(GQuotaL10n.string(.dashboardQuotasBurndownActual, language: lang)) \(TokenFormatter.formatPercent(hoveredPoint.remainingRatio))")
                            .foregroundStyle(accentColor)
                            .fontWeight(.semibold)
                        Text("\(GQuotaL10n.string(.dashboardQuotasBurndownIdeal, language: lang)) \(TokenFormatter.formatPercent(idealAtHover))")
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        Text(deltaText)
                            .fontWeight(.bold)
                            .foregroundStyle(deltaPct >= 0 ? DashboardPalette.antigravityText(for: colorScheme) : DashboardPalette.costAmber)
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
        .chartXScale(domain: series.cycleStart...series.cycleEnd)
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: dayTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(AuroraPalette.dividerColor(for: colorScheme).opacity(0.6))
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(Self.dayMonthFormatter.string(from: date))
                            .font(.system(size: 10, design: .rounded))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(AuroraPalette.dividerColor(for: colorScheme))
                AxisValueLabel {
                    if let pct = value.as(Double.self) {
                        Text("\(Int(pct))%")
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
                            let hoveredDate = proxy.value(atX: relativeX, as: Date.self) else {
                                hoveredPoint = nil
                                return
                            }
                            hoveredPoint = nearestBurndownPoint(to: hoveredDate, in: series)
                        case .ended:
                            hoveredPoint = nil
                        }
                    }
            }
        }
        .frame(minHeight: 168, idealHeight: 168, maxHeight: .infinity)
        .padding(.top, 16)
    }

    private func paceDeltaBadge(for series: WeeklyBurndownSeries) -> some View {
        let delta = Int(series.paceDeltaPercent.rounded())
        let isHeadroom = delta >= 0
        let label = isHeadroom
            ? GQuotaL10n.format(.dashboardQuotasBurndownHeadroomFormat, language: lang, "+\(delta)%")
            : GQuotaL10n.format(.dashboardQuotasBurndownFastFormat, language: lang, "\(delta)%")
        let headroomTint = selectedBurndownService == .gemini
            ? DashboardPalette.geminiIndigo
            : DashboardPalette.antigravityText(for: colorScheme)
        return StatusBadgeCapsule(
            label: label,
            tint: isHeadroom ? headroomTint : DashboardPalette.costAmber
        )
    }

    @ViewBuilder
    private func burndownUnavailablePlaceholder(snapshot: QuotaSnapshot) -> some View {
        let rawError = snapshot.service == .gemini ? data.bundle.geminiErrorDetail : data.bundle.antigravityErrorDetail
        let friendlyError = QuotaErrorFormatter.friendlyMessage(from: rawError, language: lang)

        VStack(spacing: 8) {
            if snapshot.dataSource == .authRequired {
                Text(GQuotaL10n.string(
                    snapshot.service == .gemini ? .uiSignInGeminiRequired : .uiSignInAntigravityRequired,
                    language: lang
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                Button(GQuotaL10n.string(.popoverSignIn, language: lang), action: onSignIn)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else if snapshot.dataSource == .parseError {
                Text(friendlyError ?? GQuotaL10n.string(.dashboardQuotasBurndownUnavailable, language: lang))
                    .font(.system(size: 12.5))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    .multilineTextAlignment(.center)
                if let onRetry {
                    Button(GQuotaL10n.string(.uiRetry, language: lang), action: onRetry)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(data.isRefreshingQuota)
                }
            } else {
                Text(GQuotaL10n.string(.dashboardQuotasBurndownUnavailable, language: lang))
                    .font(.system(size: 12.5))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 72, idealHeight: 72, maxHeight: .infinity, alignment: .center)
    }

    private func legendLineItem(label: String, color: Color, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            if dashed {
                HStack(spacing: 2) {
                    Capsule().fill(color).frame(width: 5, height: 2)
                    Capsule().fill(color).frame(width: 5, height: 2)
                }
            } else {
                Capsule().fill(color).frame(width: 12, height: 2.5)
            }
            Text(label)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
        }
    }

    private func burndownAccentColor(for service: PoolKind) -> Color {
        switch service {
        case .gemini:
            return DashboardPalette.geminiIndigo
        case .antigravity:
            return DashboardPalette.antigravityTeal
        }
    }

    private func cycleDayTicks(from start: Date, to end: Date) -> [Date] {
        let cal = Calendar.current
        let startDay = cal.startOfDay(for: start)
        var current = startDay < start ? (cal.date(byAdding: .day, value: 1, to: startDay) ?? start) : startDay
        var ticks: [Date] = []
        while current <= end {
            ticks.append(current)
            guard let next = cal.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return ticks
    }

    private func nearestBurndownPoint(to date: Date, in series: WeeklyBurndownSeries) -> WeeklyBurndownPoint? {
        guard date <= series.referenceDate.addingTimeInterval(3600) else {
            return nil
        }
        return series.points.min { lhs, rhs in
            abs(lhs.timestamp.timeIntervalSince(date)) < abs(rhs.timestamp.timeIntervalSince(date))
        }
    }

    private static let dayMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar.current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Calendar.current.timeZone
        f.dateFormat = "MM/dd"
        return f
    }()

    // MARK: - Live Cards & Timeline

    private func detailedQuotaCard(_ snapshot: QuotaSnapshot) -> some View {
        let rawError = snapshot.service == .gemini ? data.bundle.geminiErrorDetail : data.bundle.antigravityErrorDetail
        let friendlyError = QuotaErrorFormatter.friendlyMessage(from: rawError, language: lang)

        return DashboardBentoCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    PoolLogoBadge(pool: snapshot.service, size: 15)
                    Text(snapshot.service.displayName)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    Spacer()
                    if snapshot.dataSource == .stale {
                        let syncText = QuotaErrorFormatter.formatSyncTimestamp(
                            snapshot.syncedAt,
                            relativeTo: data.referenceDate
                        )
                        let staleLabel = GQuotaL10n.format(
                            QuotaErrorFormatter.isNetworkError(rawError) ? .uiOfflineLastSyncedFormat : .uiLastSyncedFormat,
                            language: lang,
                            syncText
                        )
                        HStack(spacing: 6) {
                            StatusBadgeCapsule(
                                label: staleLabel,
                                tint: AuroraPalette.statusTint(for: .stale),
                                isSubtle: true
                            )
                            if let onRetry {
                                Button(action: onRetry) {
                                    Group {
                                        if data.isRefreshingQuota {
                                            PureLoadingSpinner(size: 11, tint: AuroraPalette.secondaryText(for: colorScheme))
                                        } else {
                                            Image(systemName: "arrow.clockwise")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                        }
                                    }
                                    .frame(width: 22, height: 22)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.8))
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(data.isRefreshingQuota)
                                .help(GQuotaL10n.string(.uiRetry, language: lang))
                            }
                        }
                    } else if !snapshot.dataSource.isHealthy {
                        StatusDotPill(source: snapshot.dataSource, compact: false)
                    }
                }

                if snapshot.dataSource == .authRequired {
                    VStack(spacing: 8) {
                        Text(GQuotaL10n.string(
                            snapshot.service == .gemini ? .uiSignInGeminiRequired : .uiSignInAntigravityRequired,
                            language: lang
                        ))
                        .font(.system(size: 12))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        Button(GQuotaL10n.string(.popoverSignIn, language: lang), action: onSignIn)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, minHeight: 84)
                } else if snapshot.dataSource == .parseError {
                    VStack(spacing: 8) {
                        Text(friendlyError ?? GQuotaL10n.string(.uiQuotaUnavailableDetail, language: lang))
                            .font(.system(size: 12))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            .multilineTextAlignment(.center)
                        if let onRetry {
                            Button(action: onRetry) {
                                HStack(spacing: 4) {
                                    if data.isRefreshingQuota {
                                        PureLoadingSpinner(size: 10, tint: AuroraPalette.primaryText(for: colorScheme))
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    Text(GQuotaL10n.string(.uiRetry, language: lang))
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(AuroraPalette.trackFill(for: colorScheme))
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(data.isRefreshingQuota)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 84)
                } else {
                    windowRow(
                        label: GQuotaL10n.string(.label5H, language: lang),
                        window: snapshot.fiveHour,
                        service: snapshot.service
                    )
                    Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                    windowRow(
                        label: GQuotaL10n.string(.labelWeek, language: lang),
                        window: snapshot.weekly,
                        service: snapshot.service
                    )

                    if let secondary = snapshot.secondaryPool {
                        Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                        HStack {
                            Text(secondary.displayName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            Spacer()
                            let s5 = PaceCalculator.displayRatio(remainingRatio: secondary.fiveHour.remainingRatio, mode: data.bundle.preferences.displayMode)
                            let sw = PaceCalculator.displayRatio(remainingRatio: secondary.weekly.remainingRatio, mode: data.bundle.preferences.displayMode)
                            Text("\(GQuotaL10n.string(.label5H, language: lang)) \(TokenFormatter.formatPercent(s5)) · \(GQuotaL10n.string(.labelWeek, language: lang)) \(TokenFormatter.formatPercent(sw))")
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func windowRow(label: String, window: QuotaWindow, service: PoolKind) -> some View {
        let mode = data.bundle.preferences.displayMode
        let ratio = PaceCalculator.displayRatio(remainingRatio: window.remainingRatio, mode: mode)
        let isSafe = PaceCalculator.isWithinSafeZone(for: window, mode: mode, at: data.referenceDate)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                if !isSafe {
                    StatusBadgeCapsule(
                        label: GQuotaL10n.string(.dashboardPaceFast, language: lang),
                        tint: DashboardPalette.costAmber
                    )
                }

                Spacer()

                Text(TokenFormatter.formatPercent(ratio))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AuroraPalette.trackFill(for: colorScheme))
                    Capsule()
                        .fill(AuroraPalette.primaryGradient(for: service, scheme: colorScheme))
                        .frame(width: max(4, geo.size.width * ratio))
                }
            }
            .frame(height: 7)

            QuotaCountdownLabel(
                resetAt: window.resetAt,
                referenceDate: data.referenceDate,
                prefix: GQuotaL10n.string(.labelResetPrefix, language: lang),
                isLoading: data.isRefreshingQuota
            )
            .font(.system(size: 11, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
        }
    }

    private func resetTimelineRow(_ entry: ResetTimelineEntry) -> some View {
        HStack(spacing: 12) {
            PoolLogoBadge(pool: entry.service, size: 14)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.service.displayName)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    Text(windowLabel(entry.window))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }

                Text(formattedResetTimestamp(entry.timestamp))
                    .font(.system(size: 11, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            }

            Spacer()

            switch entry {
            case .recorded(let event):
                let displayedNewRatio = Self.resolvedDisplayedNewRatio(for: event)
                let observedTooltip = Self.observedRatioTooltip(for: event, language: lang)
                Text("\(TokenFormatter.formatPercent(event.previousRemainingRatio)) → \(TokenFormatter.formatPercent(displayedNewRatio))")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    .help(observedTooltip ?? "")

                if event.kind == .scheduled {
                    SubtleMetadataTag(
                        label: GQuotaL10n.string(.dashboardResetScheduled, language: lang),
                        fontSize: 10.5
                    )
                } else {
                    StatusBadgeCapsule(
                        label: GQuotaL10n.string(.dashboardResetUnexpected, language: lang),
                        tint: DashboardPalette.costAmber
                    )
                }

            case .inferredWeekly:
                SubtleMetadataTag(
                    label: GQuotaL10n.string(.dashboardResetInferred, language: lang),
                    fontSize: 10.5
                )
            }
        }
        .padding(.vertical, 6)
    }

    nonisolated static func resolvedDisplayedNewRatio(for event: QuotaResetEvent) -> Double {
        event.kind == .scheduled ? 1.0 : event.newRemainingRatio
    }

    nonisolated static func observedRatioTooltip(for event: QuotaResetEvent, language: AppLanguage) -> String? {
        guard event.kind == .scheduled, event.newRemainingRatio < 0.995 else { return nil }
        return GQuotaL10n.format(
            .dashboardResetObservedRemainingFormat,
            language: language,
            TokenFormatter.formatPercent(event.newRemainingRatio)
        )
    }

    private func windowLabel(_ window: QuotaWindowKind) -> String {
        switch window {
        case .fiveHour: return GQuotaL10n.string(.dashboardResetWindow5H, language: lang)
        case .weekly: return GQuotaL10n.string(.dashboardResetWindowWeek, language: lang)
        }
    }

    private func formattedResetTimestamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = lang.locale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }
}
