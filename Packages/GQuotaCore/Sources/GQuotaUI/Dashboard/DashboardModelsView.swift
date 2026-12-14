import SwiftUI
import Charts
import GQuotaCore

/// Model usage comparison: call counts, token breakdown, cache hit rate, and estimated API cost share.
public struct DashboardModelsView: View {
    public let data: DashboardPresentationData
    public let onAuthorizeDirectory: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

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
                if !data.hasAuthorizedLocalDirectory && data.modelSummaries.isEmpty {
                    LocalDirectoryAuthBanner(language: lang, onAuthorize: onAuthorizeDirectory)
                } else if data.modelSummaries.isEmpty {
                    DashboardBentoCard(padding: 24) {
                        Text(GQuotaL10n.string(.dashboardNoData, language: lang))
                            .font(.system(size: 13))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 140)
                    }
                } else {
                    DashboardBentoCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(GQuotaL10n.string(.dashboardCostDisclaimer, language: lang))
                                .font(.system(size: 11))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

                            let visibleModels = Array(data.modelSummaries.prefix(8))
                            Chart(visibleModels) { item in
                                BarMark(
                                    x: .value("Cost", item.estimatedCostUSD > 0 ? item.estimatedCostUSD : Double(item.totalTokens) / 1_000_000.0),
                                    y: .value("Model", item.modelName),
                                    height: .fixed(18)
                                )
                                .foregroundStyle(
                                    item.modelName.lowercased().contains("claude")
                                        ? DashboardPalette.outputLavender
                                        : DashboardPalette.geminiIndigo
                                )
                                .cornerRadius(5)
                            }
                            .chartYAxis {
                                AxisMarks(preset: .aligned, position: .leading) { value in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                                        .foregroundStyle(AuroraPalette.dividerColor(for: colorScheme).opacity(0.6))
                                    AxisValueLabel(horizontalSpacing: 12) {
                                        if let name = value.as(String.self) {
                                            Text(name)
                                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .frame(maxWidth: 210, alignment: .trailing)
                                        }
                                    }
                                }
                            }
                            .frame(height: CGFloat(max(72, visibleModels.count * 34 + 28)))
                        }
                    }

                    DashboardBentoCard(padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(data.modelSummaries.enumerated()), id: \.element.id) { index, item in
                                modelRow(item)
                                if index < data.modelSummaries.count - 1 {
                                    Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func modelRow(_ item: ModelUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(item.modelName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                Text(GQuotaL10n.format(.dashboardModelCallsFormat, language: lang, item.callCount))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.6)))

                if !item.isPriced || item.unpricedTokens > 0 {
                    StatusBadgeCapsule(
                        label: GQuotaL10n.format(.dashboardUnpricedNoteFormat, language: lang, TokenFormatter.formatCompactCount(item.unpricedTokens)),
                        tint: DashboardPalette.costAmber
                    )
                }

                Spacer()

                Text("\(TokenCostEstimator.formatUSD(item.estimatedCostUSD)) · \(TokenFormatter.formatPercent(item.costShareRatio))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
            }

            HStack(spacing: 14) {
                Text("\(GQuotaL10n.string(.dashboardSessionInput, language: lang)) \(TokenFormatter.formatCompactCount(item.inputTokens))")
                Text("\(GQuotaL10n.string(.dashboardSessionOutput, language: lang)) \(TokenFormatter.formatCompactCount(item.outputTokens + item.thinkingTokens))")
                Text("\(GQuotaL10n.string(.dashboardKpiCache, language: lang)) \(TokenFormatter.formatPercent(item.cacheHitRate))")
                Spacer()
                Text(GQuotaL10n.format(
                    .dashboardTotalTokensFormat,
                    language: lang,
                    TokenFormatter.formatCompactCount(item.totalTokens)
                ))
            }
            .font(.system(size: 11, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AuroraPalette.trackFill(for: colorScheme))
                    Capsule()
                        .fill(DashboardPalette.antigravityTeal)
                        .frame(width: max(4, geo.size.width * item.costShareRatio))
                }
            }
            .frame(height: 5)
        }
        .padding(.vertical, 10)
    }
}
