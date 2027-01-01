import SwiftUI
import GQuotaCore

/// Full interactive activity heatmap paired with daily token and estimated API cost breakdown.
public struct DashboardDailyView: View {
    public let data: DashboardPresentationData
    public let onAuthorizeDirectory: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    @State private var selectedDay: DailyUsageBucket?

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(data: DashboardPresentationData, onAuthorizeDirectory: @escaping () -> Void = {}) {
        self.data = data
        self.onAuthorizeDirectory = onAuthorizeDirectory
    }

    public var body: some View {
        DashboardScrollContainer {
            VStack(spacing: 14) {
                if !data.hasAuthorizedLocalDirectory && data.dailyBuckets.isEmpty {
                    LocalDirectoryAuthBanner(language: lang, onAuthorize: onAuthorizeDirectory)
                } else {
                    DashboardBentoCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(GQuotaL10n.string(.dashboardDailyHeatmapTitle, language: lang))
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                                Spacer()
                                if let active = selectedDay ?? data.dailyBuckets.last {
                                    Text(GQuotaL10n.format(.dashboardDailySelectedDayFormat, language: lang, active.dateKey))
                                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                                }
                            }

                            ActivityHeatmapGridView(
                                dailyBuckets: data.dailyBuckets,
                                weeksCount: 52,
                                referenceDate: data.referenceDate,
                                language: lang,
                                selectedDateKey: (selectedDay ?? data.dailyBuckets.last)?.dateKey,
                                onSelectDate: { bucket in
                                    selectedDay = bucket
                                }
                            )

                            if let active = selectedDay ?? data.dailyBuckets.last {
                                Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                                HStack(spacing: 18) {
                                    dayMetric(GQuotaL10n.string(.dashboardColDate, language: lang), active.dateKey)
                                    dayMetric(GQuotaL10n.string(.dashboardColSessions, language: lang), "\(active.sessionCount)")
                                    dayMetric(GQuotaL10n.string(.dashboardSessionInput, language: lang), TokenFormatter.formatCompactCount(active.inputTokens))
                                    dayMetric(GQuotaL10n.string(.dashboardSeriesCached, language: lang), TokenFormatter.formatCompactCount(active.cachedTokens))
                                    dayMetric(GQuotaL10n.string(.dashboardSessionOutput, language: lang), TokenFormatter.formatCompactCount(active.outputTokens + active.thinkingTokens))
                                    dayMetric(GQuotaL10n.string(.dashboardColCost, language: lang), TokenCostEstimator.formatUSD(active.estimatedCostUSD))
                                }
                            }
                        }
                    }

                    DashboardBentoCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(GQuotaL10n.string(.dashboardDailyTableTitle, language: lang))
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                            if data.dailyBuckets.isEmpty {
                                Text(GQuotaL10n.string(.dashboardNoData, language: lang))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                    .frame(maxWidth: .infinity, minHeight: 100)
                            } else {
                                let descending = data.dailyBuckets.sorted { $0.date > $1.date }
                                dailyHeaderRow
                                Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                                ForEach(Array(descending.enumerated()), id: \.element.id) { index, bucket in
                                    dailyRow(bucket, isSelected: selectedDay?.dateKey == bucket.dateKey)
                                        .onTapGesture { selectedDay = bucket }
                                    if index < descending.count - 1 {
                                        Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(DashboardLayout.pagePadding)
        }
    }

    private func dayMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
        }
    }

    private var dailyHeaderRow: some View {
        HStack(spacing: 12) {
            Text(GQuotaL10n.string(.dashboardColDate, language: lang))
                .frame(width: 100, alignment: .leading)
            Text(GQuotaL10n.string(.dashboardColSessions, language: lang))
                .frame(width: 72, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardSessionInput, language: lang))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardSeriesCached, language: lang))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardSessionOutput, language: lang))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardColTokens, language: lang))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(GQuotaL10n.string(.dashboardColCost, language: lang))
                .frame(width: 82, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
        .padding(.vertical, 4)
    }

    private func dailyRow(_ bucket: DailyUsageBucket, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Text(bucket.dateKey)
                .frame(width: 100, alignment: .leading)
                .fontWeight(isSelected ? .bold : .medium)
            Text("\(bucket.sessionCount)")
                .frame(width: 72, alignment: .trailing)
            Text(TokenFormatter.formatCompactCount(bucket.inputTokens))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(TokenFormatter.formatCompactCount(bucket.cachedTokens))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(TokenFormatter.formatCompactCount(bucket.outputTokens + bucket.thinkingTokens))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(TokenFormatter.formatCompactCount(bucket.totalTokens))
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(TokenCostEstimator.formatUSD(bucket.estimatedCostUSD))
                .fontWeight(.semibold)
                .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                .frame(width: 82, alignment: .trailing)
        }
        .font(.system(size: 12, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? DashboardPalette.antigravityTeal.opacity(0.12) : Color.clear)
        )
        .contentShape(Rectangle())
    }
}
