import SwiftUI
import Charts
import GQuotaCore

/// Cross-month token/cost trend bars (fixed 12-month slots & fixed bar width) paired with monthly summary statistics.
public struct DashboardMonthlyView: View {
    public struct MonthlyChartSlot: Identifiable, Equatable, Sendable {
        public var id: String { monthKey }
        public let monthKey: String
        public let shortLabel: String
        public let estimatedCostUSD: Double
        public let totalTokens: Int
        public let activeDays: Int
        public let hasData: Bool
    }

    public let data: DashboardPresentationData
    public let onAuthorizeDirectory: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @State private var hoveredMonthKey: String?

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(data: DashboardPresentationData, onAuthorizeDirectory: @escaping () -> Void = {}) {
        self.data = data
        self.onAuthorizeDirectory = onAuthorizeDirectory
    }

    /// Generates 12 chronological monthly slots ending at the anchor month (`referenceDate` or latest bucket),
    /// filling empty months with `0` so bar widths and spacing stay consistent.
    nonisolated public static func twelveMonthSlots(
        from buckets: [MonthlyUsageBucket],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [MonthlyChartSlot] {
        let monthFmt = DateFormatter()
        monthFmt.calendar = calendar
        monthFmt.locale = Locale(identifier: "en_US_POSIX")
        monthFmt.timeZone = calendar.timeZone
        monthFmt.dateFormat = "yyyy-MM"

        let shortFmt = DateFormatter()
        shortFmt.calendar = calendar
        shortFmt.locale = Locale(identifier: "en_US_POSIX")
        shortFmt.timeZone = calendar.timeZone
        shortFmt.dateFormat = "yy/MM"

        let byKey = Dictionary(buckets.map { ($0.monthKey, $0) }, uniquingKeysWith: { _, latest in latest })
        let anchorDate = max(referenceDate, buckets.map(\.monthDate).max() ?? referenceDate)
        let anchorComps = calendar.dateComponents([.year, .month], from: anchorDate)
        let anchorMonthStart = calendar.date(from: anchorComps) ?? anchorDate

        return (-11...0).compactMap { offset in
            guard let slotDate = calendar.date(byAdding: .month, value: offset, to: anchorMonthStart) else {
                return nil
            }
            let key = monthFmt.string(from: slotDate)
            let short = shortFmt.string(from: slotDate)
            if let bucket = byKey[key] {
                return MonthlyChartSlot(
                    monthKey: key,
                    shortLabel: short,
                    estimatedCostUSD: bucket.estimatedCostUSD,
                    totalTokens: bucket.totalTokens,
                    activeDays: bucket.activeDays,
                    hasData: true
                )
            }
            return MonthlyChartSlot(
                monthKey: key,
                shortLabel: short,
                estimatedCostUSD: 0,
                totalTokens: 0,
                activeDays: 0,
                hasData: false
            )
        }
    }

    public var body: some View {
        GeometryReader { viewport in
            DashboardScrollContainer {
                if !data.hasAuthorizedLocalDirectory && data.monthlyBuckets.isEmpty {
                    VStack(spacing: 14) {
                        LocalDirectoryAuthBanner(language: lang, onAuthorize: onAuthorizeDirectory)
                    }
                    .padding(DashboardLayout.pagePadding)
                } else if data.monthlyBuckets.isEmpty {
                    VStack(spacing: 14) {
                        DashboardBentoCard(padding: 24) {
                            Text(GQuotaL10n.string(.dashboardNoData, language: lang))
                                .font(.system(size: 13))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                .frame(maxWidth: .infinity, minHeight: 140)
                        }
                    }
                    .padding(DashboardLayout.pagePadding)
                } else {
                    let slots = Self.twelveMonthSlots(from: data.monthlyBuckets, referenceDate: data.referenceDate)
                    let slotLabelMap = Dictionary(uniqueKeysWithValues: slots.map { ($0.monthKey, $0.shortLabel) })
                    let hoveredSlot = hoveredMonthKey.flatMap { key in slots.first { $0.monthKey == key } }
                    let maxCost = max(1.0, slots.map(\.estimatedCostUSD).max() ?? 1.0)

                    DashboardAdaptiveBentoLayout(
                        spacing: 14,
                        minTotalHeight: max(0, viewport.size.height - DashboardLayout.pagePadding * 2),
                        flexibleIndex: 0,
                        maxFlexibleHeight: 360
                    ) {
                    DashboardBentoCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(GQuotaL10n.string(.dashboardMonthlyTrendTitle, language: lang))
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                            Chart {
                                ForEach(slots) { slot in
                                    BarMark(
                                        x: .value("Month", slot.monthKey),
                                        y: .value("Cost", slot.estimatedCostUSD),
                                        width: .fixed(30)
                                    )
                                    .foregroundStyle(
                                        hoveredMonthKey == slot.monthKey
                                            ? DashboardPalette.antigravityGradient(for: colorScheme, vertical: true)
                                            : DashboardPalette.geminiGradient(for: colorScheme, vertical: true)
                                    )
                                    .cornerRadius(5)
                                }

                                if let hoveredSlot {
                                    RuleMark(x: .value("Selected", hoveredSlot.monthKey))
                                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.35))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                        .zIndex(5)

                                    PointMark(
                                        x: .value("Month", hoveredSlot.monthKey),
                                        y: .value("HoverAnchor", hoveredSlot.estimatedCostUSD)
                                    )
                                    .opacity(0)
                                    .annotation(
                                        position: .top,
                                        alignment: .center,
                                        spacing: 8,
                                        overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))
                                    ) {
                                        HStack(spacing: 10) {
                                            Text(hoveredSlot.monthKey)
                                                .fontWeight(.bold)
                                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                                            Text(TokenFormatter.formatCompactCount(hoveredSlot.totalTokens))
                                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                            Text(TokenCostEstimator.formatUSD(hoveredSlot.estimatedCostUSD))
                                                .fontWeight(.bold)
                                                .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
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
                            .chartYScale(domain: 0...(maxCost * 1.25))
                            .chartXAxis {
                                AxisMarks(values: slots.map(\.monthKey)) { val in
                                    AxisValueLabel {
                                        if let key = val.as(String.self) {
                                            Text(slotLabelMap[key] ?? key)
                                                .font(.system(size: 10, design: .rounded))
                                                .monospacedDigit()
                                                .fixedSize()
                                        }
                                    }
                                }
                            }
                            .chartYAxis {
                                AxisMarks(position: .leading) { val in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                                        .foregroundStyle(AuroraPalette.dividerColor(for: colorScheme))
                                    AxisValueLabel {
                                        if let usd = val.as(Double.self) {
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
                                                ) else {
                                                    hoveredMonthKey = nil
                                                    return
                                                }
                                                hoveredMonthKey = proxy.value(atX: relativeX, as: String.self)
                                            case .ended:
                                                hoveredMonthKey = nil
                                            }
                                        }
                                }
                            }
                            .frame(minHeight: 200, idealHeight: 200, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    DashboardBentoCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(GQuotaL10n.string(.dashboardMonthlyTableTitle, language: lang))
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                            monthlyHeaderRow
                            Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))

                            ForEach(Array(data.monthlyBuckets.enumerated()), id: \.element.id) { index, item in
                                monthlyRow(item)
                                if index < data.monthlyBuckets.count - 1 {
                                    Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                                }
                            }
                        }
                    }
                    }
                    .padding(DashboardLayout.pagePadding)
                }
            }
        }
    }

    private var monthlyHeaderRow: some View {
        HStack(spacing: 12) {
            Text(GQuotaL10n.string(.dashboardColMonth, language: lang))
                .frame(width: 86, alignment: .leading)
            Text(GQuotaL10n.string(.dashboardMonthlyActiveDays, language: lang))
                .frame(width: 72, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardColTokens, language: lang))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardKpiDailyAvg, language: lang))
                .frame(width: 82, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardColCost, language: lang))
                .frame(width: 82, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardMonthlyTopModel, language: lang))
                .frame(width: 150, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
        .padding(.vertical, 4)
    }

    private func monthlyRow(_ item: MonthlyUsageBucket) -> some View {
        HStack(spacing: 12) {
            Text(item.monthKey)
                .fontWeight(.semibold)
                .frame(width: 86, alignment: .leading)
            Text("\(item.activeDays)")
                .frame(width: 72, alignment: .trailing)
            Text(TokenFormatter.formatCompactCount(item.totalTokens))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(TokenCostEstimator.formatUSD(item.dailyAverageCostUSD))
                .frame(width: 82, alignment: .trailing)
            Text(TokenCostEstimator.formatUSD(item.estimatedCostUSD))
                .fontWeight(.bold)
                .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                .frame(width: 82, alignment: .trailing)
            Text(item.topModelName ?? "—")
                .font(.system(size: 11.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 150, alignment: .trailing)
        }
        .font(.system(size: 12, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
        .padding(.vertical, 8)
    }
}
