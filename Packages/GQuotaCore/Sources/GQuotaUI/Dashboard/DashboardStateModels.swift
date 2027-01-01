import SwiftUI
import GQuotaCore

/// Sidebar destinations for the native GQuota Dashboard window.
public enum DashboardNavItem: String, CaseIterable, Hashable, Identifiable, Sendable {
    case overview
    case quotasResets
    case sessions
    case models
    case projects
    case daily
    case monthly
    case settings

    public var id: String { rawValue }

    public static var overviewGroup: [DashboardNavItem] {
        [.overview, .quotasResets]
    }

    public static var analysisGroup: [DashboardNavItem] {
        [.sessions, .models, .projects, .daily, .monthly]
    }

    public var symbolName: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .quotasResets: return "gauge.with.dots.needle.33percent"
        case .sessions: return "bubble.left.and.bubble.right"
        case .models: return "cpu"
        case .projects: return "folder"
        case .daily: return "calendar"
        case .monthly: return "chart.bar"
        case .settings: return "gearshape"
        }
    }

    public func title(for language: AppLanguage) -> String {
        switch self {
        case .overview: return GQuotaL10n.string(.dashboardNavOverview, language: language)
        case .quotasResets: return GQuotaL10n.string(.dashboardNavQuotasResets, language: language)
        case .sessions: return GQuotaL10n.string(.dashboardNavSessions, language: language)
        case .models: return GQuotaL10n.string(.dashboardNavModels, language: language)
        case .projects: return GQuotaL10n.string(.dashboardNavProjects, language: language)
        case .daily: return GQuotaL10n.string(.dashboardNavDaily, language: language)
        case .monthly: return GQuotaL10n.string(.dashboardNavMonthly, language: language)
        case .settings: return GQuotaL10n.string(.dashboardNavSettings, language: language)
        }
    }
}

/// Complete, immutable snapshot of Dashboard state passed into pure SwiftUI Dashboard views
/// so both the live macOS window and deterministic headless preview tests render identically.
public struct DashboardPresentationData: Equatable, Sendable {
    public let bundle: QuotaSnapshotBundle
    public let selectedRange: UsageDateRangeFilter
    public let selectedSource: UsageSourceFilter
    public let hasAuthorizedLocalDirectory: Bool
    public let syncStatus: LocalArchiveSyncStatus
    public let efficiency: DashboardEfficiencyMetrics
    public let dailyBuckets: [DailyUsageBucket]
    public let currentMonthDailyBuckets: [DailyUsageBucket]
    public let monthlyBuckets: [MonthlyUsageBucket]
    public let modelSummaries: [ModelUsageSummary]
    public let projectSummaries: [ProjectUsageSummary]
    public let sessions: [SessionTokenRecord]
    public let quotaSamples: [QuotaHistorySample]
    public let resetEvents: [QuotaResetEvent]
    public let isRescanning: Bool
    public let isRefreshingQuota: Bool
    public let referenceDate: Date

    public init(
        bundle: QuotaSnapshotBundle,
        selectedRange: UsageDateRangeFilter = .thirtyDays,
        selectedSource: UsageSourceFilter = .all,
        hasAuthorizedLocalDirectory: Bool = true,
        syncStatus: LocalArchiveSyncStatus = .empty,
        efficiency: DashboardEfficiencyMetrics = .empty,
        dailyBuckets: [DailyUsageBucket] = [],
        currentMonthDailyBuckets: [DailyUsageBucket] = [],
        monthlyBuckets: [MonthlyUsageBucket] = [],
        modelSummaries: [ModelUsageSummary] = [],
        projectSummaries: [ProjectUsageSummary] = [],
        sessions: [SessionTokenRecord] = [],
        quotaSamples: [QuotaHistorySample] = [],
        resetEvents: [QuotaResetEvent] = [],
        isRescanning: Bool = false,
        isRefreshingQuota: Bool = false,
        referenceDate: Date = Date()
    ) {
        self.bundle = bundle
        self.selectedRange = selectedRange
        self.selectedSource = selectedSource
        self.hasAuthorizedLocalDirectory = hasAuthorizedLocalDirectory
        self.syncStatus = syncStatus
        self.efficiency = efficiency
        self.dailyBuckets = dailyBuckets
        self.currentMonthDailyBuckets = currentMonthDailyBuckets
        self.monthlyBuckets = monthlyBuckets
        self.modelSummaries = modelSummaries
        self.projectSummaries = projectSummaries
        self.sessions = sessions
        self.quotaSamples = quotaSamples
        self.resetEvents = resetEvents
        self.isRescanning = isRescanning
        self.isRefreshingQuota = isRefreshingQuota
        self.referenceDate = referenceDate
    }
}

/// Shared plot-area coordinate conversion helper for Swift Charts `.chartOverlay` hover handlers.
public enum ChartHoverGeometryHelper {
    public static func relativePlotX(
        locationX: CGFloat,
        plotAnchor: Anchor<CGRect>?,
        geometry: GeometryProxy
    ) -> CGFloat? {
        guard let plotAnchor else { return nil }
        let plotFrame = geometry[plotAnchor]
        let relativeX = locationX - plotFrame.origin.x
        guard relativeX >= 0, relativeX <= plotFrame.width else {
            return nil
        }
        return relativeX
    }
}

/// Shared Dashboard visual tokens extending `AuroraPalette`.
public enum DashboardPalette {
    public static let geminiIndigo = Color(red: 0.36, green: 0.44, blue: 0.96)
    public static let antigravityTeal = Color(red: 0.10, green: 0.76, blue: 0.68)
    public static let outputLavender = Color(red: 0.58, green: 0.44, blue: 0.96)
    public static let costAmber = Color(red: 0xF5 / 255.0, green: 0x9E / 255.0, blue: 0x0B / 255.0)

    /// Luminous Antigravity teal aligned to the unified Aurora gradient midpoint.
    public static func antigravityText(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.18, green: 0.86, blue: 0.72)
            : DashboardPalette.antigravityTeal
    }

    /// Violet-indigo accent for Gemini reset markers (separated from Antigravity emerald).
    public static func geminiMarkerTint(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.58, green: 0.46, blue: 0.99)
            : Color(red: 0.459, green: 0.329, blue: 0.949) // #7554F2
    }

    /// Unified Aurora gradients shared across all Dashboard charts, progress bars, and indicators.
    public static func geminiGradient(for scheme: ColorScheme, vertical: Bool = false) -> LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [
                Color(red: 0.22, green: 0.74, blue: 0.98),
                Color(red: 0.39, green: 0.45, blue: 0.98),
                Color(red: 0.58, green: 0.42, blue: 0.98)
            ]
            : [
                Color(red: 0.22, green: 0.52, blue: 0.98),
                Color(red: 0.38, green: 0.40, blue: 0.95),
                Color(red: 0.52, green: 0.32, blue: 0.94)
            ]
        return LinearGradient(
            colors: colors,
            startPoint: vertical ? .bottom : .leading,
            endPoint: vertical ? .top : .trailing
        )
    }

    public static func antigravityGradient(for scheme: ColorScheme, vertical: Bool = false) -> LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [
                Color(red: 0.18, green: 0.86, blue: 0.66),
                Color(red: 0.18, green: 0.84, blue: 0.78),
                Color(red: 0.28, green: 0.76, blue: 0.92)
            ]
            : [
                Color(red: 0.06, green: 0.74, blue: 0.56),
                Color(red: 0.10, green: 0.78, blue: 0.68),
                Color(red: 0.16, green: 0.70, blue: 0.82)
            ]
        return LinearGradient(
            colors: colors,
            startPoint: vertical ? .bottom : .leading,
            endPoint: vertical ? .top : .trailing
        )
    }

    public static func outputGradient(for scheme: ColorScheme, vertical: Bool = false) -> LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [
                Color(red: 0.54, green: 0.42, blue: 0.98),
                Color(red: 0.68, green: 0.52, blue: 0.99)
            ]
            : [
                Color(red: 0.48, green: 0.36, blue: 0.95),
                Color(red: 0.64, green: 0.48, blue: 0.97)
            ]
        return LinearGradient(
            colors: colors,
            startPoint: vertical ? .bottom : .leading,
            endPoint: vertical ? .top : .trailing
        )
    }

    public static func costAmberGradient(for scheme: ColorScheme, vertical: Bool = false) -> LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [
                Color(red: 0.96, green: 0.62, blue: 0.09),
                Color(red: 0.99, green: 0.76, blue: 0.24)
            ]
            : [
                Color(red: 0.94, green: 0.58, blue: 0.04),
                Color(red: 0.98, green: 0.72, blue: 0.16)
            ]
        return LinearGradient(
            colors: colors,
            startPoint: vertical ? .bottom : .leading,
            endPoint: vertical ? .top : .trailing
        )
    }

    /// Neutral, wallpaper-independent sidebar surface matching `canvasBackground`.
    public static func sidebarBackground(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color(red: 0.945, green: 0.945, blue: 0.953) // #F1F1F3
        case .dark:
            return Color(red: 0.118, green: 0.118, blue: 0.122) // #1E1E1F neutral macOS graphite
        @unknown default:
            return Color(red: 0.945, green: 0.945, blue: 0.953)
        }
    }

    /// Clean neutral detail canvas surface harmonized with `sidebarBackground`.
    public static func canvasBackground(for scheme: ColorScheme) -> Color {
        switch scheme {
        case .light:
            return Color(red: 0.961, green: 0.961, blue: 0.969) // #F5F5F7
        case .dark:
            return Color(red: 0.098, green: 0.098, blue: 0.106) // #19191B neutral macOS graphite
        @unknown default:
            return Color(red: 0.961, green: 0.961, blue: 0.969)
        }
    }
}

private struct DashboardScrollEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

public extension EnvironmentValues {
    var dashboardScrollEnabled: Bool {
        get { self[DashboardScrollEnabledKey.self] }
        set { self[DashboardScrollEnabledKey.self] = newValue }
    }
}

public enum DashboardLayout {
    public static let pagePadding: CGFloat = 16
}

/// Wraps content in `ScrollView` for live macOS windows while allowing direct top-aligned rendering in `ImageRenderer`.
public struct DashboardScrollContainer<Content: View>: View {
    @Environment(\.dashboardScrollEnabled) private var scrollEnabled
    private let showsIndicators: Bool
    @ViewBuilder private let content: () -> Content

    public init(showsIndicators: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.showsIndicators = showsIndicators
        self.content = content
    }

    public var body: some View {
        if scrollEnabled {
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                content()
            }
            .scrollIndicators(showsIndicators ? .automatic : .hidden)
        } else {
            VStack(spacing: 0) {
                content()
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
    }
}

/// Vertical Bento layout that keeps fixed cards at their natural compact height and lets one
/// designated chart card (`flexibleIndex`) expand to absorb remaining viewport height (up to
/// `maxFlexibleHeight`), eliminating awkward bottom gaps without distorting proportions on
/// ultra-tall windows while preserving vertical scrolling on shorter windows.
public struct DashboardAdaptiveBentoLayout: Layout {
    public let spacing: CGFloat
    public let minTotalHeight: CGFloat
    public let flexibleIndex: Int
    public let maxFlexibleHeight: CGFloat

    public init(
        spacing: CGFloat = 10,
        minTotalHeight: CGFloat,
        flexibleIndex: Int,
        maxFlexibleHeight: CGFloat = 360
    ) {
        self.spacing = spacing
        self.minTotalHeight = minTotalHeight
        self.flexibleIndex = flexibleIndex
        self.maxFlexibleHeight = maxFlexibleHeight
    }

    private func resolvedHeights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        var heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        guard !heights.isEmpty else { return [] }
        let totalSpacing = spacing * CGFloat(max(0, heights.count - 1))
        let naturalTotal = heights.reduce(0, +) + totalSpacing
        let extra = max(0, minTotalHeight - naturalTotal)
        if extra > 0, heights.indices.contains(flexibleIndex) {
            let current = heights[flexibleIndex]
            heights[flexibleIndex] = max(current, min(maxFlexibleHeight, current + extra))
        }
        return heights
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 900
        let heights = resolvedHeights(width: width, subviews: subviews)
        let totalSpacing = spacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: width, height: heights.reduce(0, +) + totalSpacing)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = resolvedHeights(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (idx, view) in subviews.enumerated() {
            let h = heights[idx]
            view.place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: h)
            )
            y += h + spacing
        }
    }
}

/// Pure SwiftUI segmented pill control matching macOS Sequoia segmented aesthetics
/// and rendering reliably in both live windows and headless `ImageRenderer` snapshots.
public struct DashboardSegmentedControl<Option: Hashable & Identifiable>: View {
    public let options: [(Option, String)]
    @Binding public var selection: Option
    @Environment(\.colorScheme) private var colorScheme

    public init(options: [(Option, String)], selection: Binding<Option>) {
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0.id) { option, title in
                let isSelected = selection == option
                Button {
                    selection = option
                } label: {
                    Text(title)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(
                            isSelected
                                ? AuroraPalette.primaryText(for: colorScheme)
                                : AuroraPalette.secondaryText(for: colorScheme)
                        )
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? AuroraPalette.cardFill(for: colorScheme) : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06) : .clear, radius: 1, y: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.7))
        )
    }
}

/// Subtle macOS-native hairline rounded-rect tag for neutral metadata labels (e.g. "週期推算", "正常週期重置").
public struct SubtleMetadataTag: View {
    public let label: String
    public var fontSize: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(label: String, fontSize: CGFloat = 10.5) {
        self.label = label
        self.fontSize = fontSize
    }

    public var body: some View {
        Text(label)
            .font(.system(size: fontSize, weight: .medium, design: .rounded))
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(AuroraPalette.secondaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.10 : 0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(AuroraPalette.secondaryText(for: colorScheme).opacity(colorScheme == .dark ? 0.22 : 0.16), lineWidth: 0.75)
            )
    }
}

/// Reusable frosted Bento card container matching `AuroraPalette`.
public struct DashboardBentoCard<Content: View>: View {
    private let padding: CGFloat
    @ViewBuilder private let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    public init(padding: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    public var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AuroraPalette.cardFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(AuroraPalette.cardBorder(for: colorScheme), lineWidth: 0.75)
            )
    }
}

/// Pure SwiftUI circular indeterminate spinner that animates smoothly in live macOS windows
/// and renders cleanly in headless `ImageRenderer` snapshots without AppKit `NSProgressIndicator` placeholders.
public struct PureLoadingSpinner: View {
    public let size: CGFloat
    public let lineWidth: CGFloat
    public let tint: Color
    @State private var isAnimating = false

    public init(size: CGFloat = 13, lineWidth: CGFloat = 1.8, tint: Color = .secondary) {
        self.size = size
        self.lineWidth = lineWidth
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.32)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(isAnimating ? 360 : 0))
                .animation(.linear(duration: 0.85).repeatForever(autoreverses: false), value: isAnimating)
        }
        .frame(width: size, height: size)
        .onAppear {
            isAnimating = true
        }
    }
}

/// Shared authorization guide card shown in local analysis tabs when `~/.gemini/antigravity` is not yet authorized.
public struct LocalDirectoryAuthBanner: View {
    public let language: AppLanguage
    public let onAuthorize: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    public init(language: AppLanguage, onAuthorize: @escaping () -> Void) {
        self.language = language
        self.onAuthorize = onAuthorize
    }

    public var body: some View {
        DashboardBentoCard(padding: 24) {
            VStack(spacing: 12) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(DashboardPalette.antigravityTeal)

                Text(GQuotaL10n.string(.dashboardAuthGuideTitle, language: language))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))

                Text(GQuotaL10n.string(.dashboardAuthGuideBody, language: language))
                    .font(.system(size: 12.5))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)

                Button(action: onAuthorize) {
                    Text(GQuotaL10n.string(.dashboardAuthGuideCTA, language: language))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(DashboardPalette.antigravityTeal)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }
}

/// Weekly reset marker displayed on an activity heatmap day cell.
public struct HeatmapResetMarker: Equatable, Sendable {
    public let service: PoolKind
    public let resetAt: Date

    public init(service: PoolKind, resetAt: Date) {
        self.service = service
        self.resetAt = resetAt
    }

    public var tint: Color {
        switch service {
        case .gemini:
            return DashboardPalette.geminiIndigo
        case .antigravity:
            return DashboardPalette.antigravityTeal
        }
    }

    public func resolvedTint(for scheme: ColorScheme) -> Color {
        switch service {
        case .gemini:
            return DashboardPalette.geminiMarkerTint(for: scheme)
        case .antigravity:
            return DashboardPalette.antigravityText(for: scheme)
        }
    }
}

/// Reusable GitHub-style blue-teal dual-tone activity heatmap grid with month/weekday labels,
/// optional reset markers, and instant floating SwiftUI hover tooltips.
public struct ActivityHeatmapGridView: View {
    public let dailyBuckets: [DailyUsageBucket]
    public let weeksCount: Int
    public let referenceDate: Date
    public let language: AppLanguage
    public var selectedDateKey: String?
    public var resetMarkers: [String: [HeatmapResetMarker]]
    public var showResetLegend: Bool
    public var maxCellSize: CGFloat
    public var onSelectDate: ((DailyUsageBucket?) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredTarget: HoveredCellTarget?
    @State private var tooltipSize: CGSize = CGSize(width: 190, height: 34)

    private struct HoveredCellTarget: Equatable {
        let weekIdx: Int
        let dayIdx: Int
        let dateKey: String
        let bucket: DailyUsageBucket?
        let markers: [HeatmapResetMarker]
    }

    public init(
        dailyBuckets: [DailyUsageBucket],
        weeksCount: Int = 16,
        referenceDate: Date = Date(),
        language: AppLanguage,
        selectedDateKey: String? = nil,
        resetMarkers: [String: [HeatmapResetMarker]] = [:],
        showResetLegend: Bool = false,
        maxCellSize: CGFloat = 18,
        onSelectDate: ((DailyUsageBucket?) -> Void)? = nil
    ) {
        self.dailyBuckets = dailyBuckets
        self.weeksCount = max(4, weeksCount)
        self.referenceDate = referenceDate
        self.language = language
        self.selectedDateKey = selectedDateKey
        self.resetMarkers = resetMarkers
        self.showResetLegend = showResetLegend
        self.maxCellSize = max(6, maxCellSize)
        self.onSelectDate = onSelectDate
    }

    public var body: some View {
        let grid = buildGrid()
        let maxTokens = max(1, dailyBuckets.map(\.totalTokens).max() ?? 1)
        let monthLabels = computeMonthLabels(for: grid)
        let weekdayWidth: CGFloat = language == .en ? 22 : 14
        let spacing: CGFloat = 3
        let monthHeaderHeight: CGFloat = 13
        let monthHeaderGap: CGFloat = 4

        VStack(alignment: .leading, spacing: 4) {
            // Unified matrix layout guarantees month headers and 7xN day cells share identical column geometry.
            HeatmapMatrixLayout(
                weeksCount: grid.count,
                weekdayWidth: weekdayWidth,
                spacing: spacing,
                monthHeaderHeight: monthHeaderHeight,
                monthHeaderGap: monthHeaderGap,
                maxCellSize: maxCellSize
            ) {
                ForEach(0..<grid.count, id: \.self) { weekIdx in
                    if let label = monthLabels[weekIdx] {
                        Text(label)
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.75))
                            .fixedSize()
                    } else {
                        Color.clear
                            .frame(width: 1, height: 1)
                    }
                }

                ForEach(0..<7, id: \.self) { dayIdx in
                    Text(weekdayLabel(for: dayIdx))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.72))
                        .frame(width: weekdayWidth, alignment: .trailing)

                    ForEach(0..<grid.count, id: \.self) { weekIdx in
                        let cell = grid[weekIdx][dayIdx]
                        let ratio = cell.bucket.map { Double($0.totalTokens) / Double(maxTokens) } ?? 0
                        let isSelected = selectedDateKey != nil && cell.dateKey == selectedDateKey
                        let isHovered = hoveredTarget?.dateKey == cell.dateKey
                        let markers = cell.isFuture ? [] : (resetMarkers[cell.dateKey] ?? [])

                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(cellFill(ratio: ratio, isFuture: cell.isFuture))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        cellBorderColor(isSelected: isSelected, isHovered: isHovered, markers: markers),
                                        lineWidth: (isSelected || isHovered) ? 1.5 : (markers.isEmpty ? 0 : 1.3)
                                    )
                            )
                            .overlay(alignment: .topTrailing) {
                                if !markers.isEmpty {
                                    HStack(spacing: 1) {
                                        ForEach(Array(markers.enumerated()), id: \.offset) { _, marker in
                                            Circle()
                                                .fill(marker.resolvedTint(for: colorScheme))
                                                .frame(width: 6, height: 6)
                                                .overlay(
                                                    Circle()
                                                        .stroke(AuroraPalette.cardFill(for: colorScheme), lineWidth: 1.2)
                                                )
                                        }
                                    }
                                    .offset(x: 2, y: -2)
                                }
                            }
                            .scaleEffect(isHovered ? 1.14 : 1.0)
                            .zIndex(isHovered ? 5 : 0)
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                guard !cell.isFuture else { return }
                                if hovering {
                                    hoveredTarget = HoveredCellTarget(
                                        weekIdx: weekIdx,
                                        dayIdx: dayIdx,
                                        dateKey: cell.dateKey,
                                        bucket: cell.bucket,
                                        markers: markers
                                    )
                                } else if hoveredTarget?.dateKey == cell.dateKey {
                                    hoveredTarget = nil
                                }
                            }
                            .onTapGesture {
                                guard !cell.isFuture else { return }
                                onSelectDate?(cell.bucket)
                            }
                    }
                }
            }
            .overlay {
                if let target = hoveredTarget {
                    GeometryReader { geo in
                        let cell = HeatmapMatrixLayout.resolvedCellSize(
                            totalWidth: geo.size.width,
                            weeksCount: grid.count,
                            weekdayWidth: weekdayWidth,
                            spacing: spacing,
                            maxCellSize: maxCellSize
                        )
                        let gridStartX = weekdayWidth + spacing
                        let colStep = cell + spacing
                        let rawCenterX = gridStartX + CGFloat(target.weekIdx) * colStep + cell * 0.5

                        let gridStartY = monthHeaderHeight + monthHeaderGap
                        let rowStep = cell + spacing
                        let cellTopY = gridStartY + CGFloat(target.dayIdx) * rowStep
                        let cellBottomY = cellTopY + cell

                        let halfW = tooltipSize.width / 2
                        let halfH = tooltipSize.height / 2
                        let clampedX = min(max(halfW + 2, rawCenterX), max(halfW + 2, geo.size.width - halfW - 2))
                        let showBelow = target.dayIdx <= 1
                        let posY = showBelow
                            ? min(geo.size.height - halfH - 2, cellBottomY + halfH + 6)
                            : max(halfH + 2, cellTopY - halfH - 6)

                        hoverTooltipView(for: target)
                            .background(
                                GeometryReader { tipGeo in
                                    Color.clear
                                        .onAppear { tooltipSize = tipGeo.size }
                                        .onChange(of: target.dateKey) { _, _ in
                                            tooltipSize = tipGeo.size
                                        }
                                }
                            )
                            .position(x: clampedX, y: posY)
                    }
                    .allowsHitTesting(false)
                    .zIndex(20)
                }
            }

            // Legend row
            HStack(spacing: 8) {
                if showResetLegend {
                    HStack(spacing: 10) {
                        resetLegendItem(
                            color: DashboardPalette.geminiMarkerTint(for: colorScheme),
                            label: GQuotaL10n.string(.dashboardActivityResetLegendGemini, language: language)
                        )
                        resetLegendItem(
                            color: DashboardPalette.antigravityText(for: colorScheme),
                            label: GQuotaL10n.string(.dashboardActivityResetLegendAgy, language: language)
                        )
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Text(GQuotaL10n.string(.dashboardActivityScaleLow, language: language))
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(cellFill(ratio: level, isFuture: false))
                            .frame(width: 10, height: 10)
                    }
                    Text(GQuotaL10n.string(.dashboardActivityScaleHigh, language: language))
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }
            }
            .padding(.top, 2)
        }
    }

    private func hoverTooltipView(for target: HoveredCellTarget) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(target.dateKey)
                    .fontWeight(.bold)
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                if let bucket = target.bucket {
                    Text("\(TokenFormatter.formatCompactCount(bucket.totalTokens)) Tokens")
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    Text(TokenCostEstimator.formatUSD(bucket.estimatedCostUSD))
                        .fontWeight(.semibold)
                        .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                } else {
                    Text("0 Tokens")
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }
            }


        }
        .font(.system(size: 10.5, design: .rounded))
        .monospacedDigit()
        .fixedSize()
        .padding(.horizontal, 9)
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
            color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.16),
            radius: 8,
            x: 0,
            y: 3
        )
    }

    private func resetLegendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .lineLimit(1)
        }
    }

    private func cellBorderColor(isSelected: Bool, isHovered: Bool, markers: [HeatmapResetMarker]) -> Color {
        if isSelected || isHovered {
            return AuroraPalette.primaryText(for: colorScheme)
        }
        if let first = markers.first {
            return first.resolvedTint(for: colorScheme)
        }
        return Color.clear
    }

    private struct CellData {
        let date: Date
        let dateKey: String
        let bucket: DailyUsageBucket?
        let isFuture: Bool
    }

    private func buildGrid() -> [[CellData]] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Calendar.current.timeZone
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = cal.timeZone
        fmt.dateFormat = "yyyy-MM-dd"

        let map = Dictionary(dailyBuckets.map { ($0.dateKey, $0) }, uniquingKeysWith: { _, latest in latest })
        let todayStart = cal.startOfDay(for: referenceDate)
        let weekday = cal.component(.weekday, from: todayStart) // 1=Sun ... 7=Sat
        let endOfGrid = cal.date(byAdding: .day, value: (7 - weekday), to: todayStart) ?? todayStart
        let totalDays = weeksCount * 7
        let startOfGrid = cal.date(byAdding: .day, value: -(totalDays - 1), to: endOfGrid) ?? todayStart

        var columns: [[CellData]] = []
        for w in 0..<weeksCount {
            var col: [CellData] = []
            for d in 0..<7 {
                let offset = w * 7 + d
                let date = cal.date(byAdding: .day, value: offset, to: startOfGrid) ?? todayStart
                let key = fmt.string(from: date)
                let isFuture = date > todayStart
                col.append(CellData(date: date, dateKey: key, bucket: map[key], isFuture: isFuture))
            }
            columns.append(col)
        }
        return columns
    }

    private func computeMonthLabels(for grid: [[CellData]]) -> [String?] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Calendar.current.timeZone
        var lastMonth = -1
        var labels: [String?] = Array(repeating: nil, count: grid.count)
        for (weekIdx, weekCol) in grid.enumerated() {
            guard let firstDate = weekCol.first?.date else { continue }
            let month = cal.component(.month, from: firstDate)
            guard month != lastMonth else { continue }
            lastMonth = month
            if language == .en {
                let idx = max(0, min(11, month - 1))
                labels[weekIdx] = Self.enMonthNames[idx]
            } else {
                labels[weekIdx] = "\(month)月"
            }
        }
        // Avoid crowding the leading partial month when the next month starts within 2 columns.
        if grid.count > 2, labels[0] != nil, (labels[1] != nil || labels[2] != nil) {
            labels[0] = nil
        }
        return labels
    }

    private func weekdayLabel(for dayIdx: Int) -> String {
        switch language {
        case .en:
            switch dayIdx {
            case 0: return "Sun"
            case 2: return "Tue"
            case 4: return "Thu"
            case 6: return "Sat"
            default: return ""
            }
        case .zhHant, .zhHans:
            switch dayIdx {
            case 0: return "日"
            case 2: return "二"
            case 4: return "四"
            case 6: return "六"
            default: return ""
            }
        }
    }

    private func cellFill(ratio: Double, isFuture: Bool) -> LinearGradient {
        if isFuture {
            return LinearGradient(colors: [.clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        if ratio <= 0 {
            let empty = AuroraPalette.trackFill(for: colorScheme).opacity(colorScheme == .dark ? 0.65 : 0.85)
            return LinearGradient(colors: [empty], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        let alpha: Double
        if ratio < 0.25 {
            alpha = colorScheme == .dark ? 0.18 : 0.16
        } else if ratio < 0.50 {
            alpha = colorScheme == .dark ? 0.34 : 0.30
        } else if ratio < 0.75 {
            alpha = colorScheme == .dark ? 0.52 : 0.46
        } else {
            alpha = colorScheme == .dark ? 0.70 : 0.64
        }
        let startColor = colorScheme == .dark
            ? Color(red: 0.18, green: 0.86, blue: 0.66).opacity(alpha)
            : Color(red: 0.06, green: 0.74, blue: 0.56).opacity(alpha)
        let endColor = colorScheme == .dark
            ? Color(red: 0.28, green: 0.76, blue: 0.92).opacity(alpha)
            : Color(red: 0.16, green: 0.70, blue: 0.82).opacity(alpha)
        return LinearGradient(colors: [startColor, endColor], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func tooltip(for cell: CellData, markers: [HeatmapResetMarker]) -> String {
        var lines: [String] = []
        if let b = cell.bucket {
            lines.append("\(b.dateKey) · \(TokenFormatter.formatCompactCount(b.totalTokens)) Tokens · \(TokenCostEstimator.formatUSD(b.estimatedCostUSD))")
        } else {
            lines.append("\(cell.dateKey) · 0 Tokens")
        }
        for marker in markers {
            let timeText = Self.timeFormatter.string(from: marker.resetAt)
            let resetLine = GQuotaL10n.format(
                .dashboardActivityResetTooltipFormat,
                language: language,
                marker.service.displayName,
                timeText
            )
            lines.append("● \(resetLine)")
        }
        return lines.joined(separator: "\n")
    }

    private static let enMonthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()
}

/// Deterministic SwiftUI `Layout` aligning heatmap month labels, weekday labels, and 7xN square cells.
private struct HeatmapMatrixLayout: Layout {
    let weeksCount: Int
    let weekdayWidth: CGFloat
    let spacing: CGFloat
    let monthHeaderHeight: CGFloat
    let monthHeaderGap: CGFloat
    let maxCellSize: CGFloat

    static func resolvedCellSize(
        totalWidth: CGFloat,
        weeksCount: Int,
        weekdayWidth: CGFloat,
        spacing: CGFloat,
        maxCellSize: CGFloat
    ) -> CGFloat {
        let cols = max(1, weeksCount)
        let available = max(80, totalWidth - weekdayWidth - spacing)
        let raw = (available - spacing * CGFloat(cols - 1)) / CGFloat(cols)
        let stepped = floor(raw * 2) / 2
        return max(6, min(maxCellSize, stepped))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let cols = max(1, weeksCount)
        let fallbackWidth = weekdayWidth + spacing + CGFloat(cols) * maxCellSize + CGFloat(cols - 1) * spacing
        let totalWidth = proposal.width ?? fallbackWidth
        let cell = Self.resolvedCellSize(
            totalWidth: totalWidth,
            weeksCount: cols,
            weekdayWidth: weekdayWidth,
            spacing: spacing,
            maxCellSize: maxCellSize
        )
        let totalHeight = monthHeaderHeight + monthHeaderGap + 7 * cell + 6 * spacing
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = max(1, weeksCount)
        let expectedCount = cols + 7 * (1 + cols)
        guard subviews.count >= expectedCount else { return }

        let cell = Self.resolvedCellSize(
            totalWidth: bounds.width,
            weeksCount: cols,
            weekdayWidth: weekdayWidth,
            spacing: spacing,
            maxCellSize: maxCellSize
        )
        let gridOriginX = bounds.minX + weekdayWidth + spacing
        let gridOriginY = bounds.minY + monthHeaderHeight + monthHeaderGap
        let step = cell + spacing

        // Month header labels (indices 0 ..< cols)
        for weekIdx in 0..<cols {
            subviews[weekIdx].place(
                at: CGPoint(x: gridOriginX + CGFloat(weekIdx) * step, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: nil, height: monthHeaderHeight)
            )
        }

        // 7 rows of [weekdayLabel, cell_0, ..., cell_{cols-1}]
        for dayIdx in 0..<7 {
            let rowBase = cols + dayIdx * (1 + cols)
            let rowY = gridOriginY + CGFloat(dayIdx) * step
            subviews[rowBase].place(
                at: CGPoint(x: bounds.minX, y: rowY + cell * 0.5),
                anchor: .leading,
                proposal: ProposedViewSize(width: weekdayWidth, height: cell)
            )
            for weekIdx in 0..<cols {
                subviews[rowBase + 1 + weekIdx].place(
                    at: CGPoint(x: gridOriginX + CGFloat(weekIdx) * step, y: rowY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: cell, height: cell)
                )
            }
        }
    }
}
