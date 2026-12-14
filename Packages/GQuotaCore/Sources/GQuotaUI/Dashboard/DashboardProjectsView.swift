import SwiftUI
import GQuotaCore

/// Project/workspace aggregated usage list; selecting a project jumps straight to filtered Sessions.
public struct DashboardProjectsView: View {
    public let data: DashboardPresentationData
    public let onSelectProject: (String) -> Void
    public let onAuthorizeDirectory: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        data: DashboardPresentationData,
        onSelectProject: @escaping (String) -> Void = { _ in },
        onAuthorizeDirectory: @escaping () -> Void = {}
    ) {
        self.data = data
        self.onSelectProject = onSelectProject
        self.onAuthorizeDirectory = onAuthorizeDirectory
    }

    public var body: some View {
        DashboardScrollContainer {
            VStack(spacing: 14) {
                if !data.hasAuthorizedLocalDirectory && data.projectSummaries.isEmpty {
                    LocalDirectoryAuthBanner(language: lang, onAuthorize: onAuthorizeDirectory)
                } else if data.projectSummaries.isEmpty {
                    DashboardBentoCard(padding: 24) {
                        Text(GQuotaL10n.string(.dashboardNoData, language: lang))
                            .font(.system(size: 13))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 140)
                    }
                } else {
                    DashboardBentoCard(padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(data.projectSummaries.enumerated()), id: \.element.id) { index, project in
                                projectRow(project)
                                if index < data.projectSummaries.count - 1 {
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

    private func projectRow(_ project: ProjectUsageSummary) -> some View {
        Button {
            onSelectProject(project.projectName)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(DashboardPalette.geminiIndigo)

                    Text(project.projectName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                        .lineLimit(1)

                    Text(GQuotaL10n.format(.dashboardProjectSessionsFormat, language: lang, project.sessionCount))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.6)))

                    Spacer()

                    Text("\(TokenCostEstimator.formatUSD(project.estimatedCostUSD)) · \(TokenFormatter.formatPercent(project.costShareRatio))")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }

                HStack(spacing: 12) {
                    Text("\(TokenFormatter.formatCompactCount(project.totalTokens)) Token")
                    Text(Self.dateFormatter.string(from: project.lastActiveAt))
                    Spacer()
                    Text(GQuotaL10n.string(.dashboardProjectViewSessions, language: lang))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                }
                .font(.system(size: 11, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(AuroraPalette.trackFill(for: colorScheme))
                        Capsule()
                            .fill(DashboardPalette.geminiIndigo)
                            .frame(width: max(4, geo.size.width * project.costShareRatio))
                    }
                }
                .frame(height: 5)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
