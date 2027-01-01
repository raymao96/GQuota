import SwiftUI
import GQuotaCore
#if canImport(AppKit)
import AppKit
#endif

/// Master-detail session explorer with search, sort, project filter, and token composition breakdown.
public struct DashboardSessionsView: View {
    public let data: DashboardPresentationData
    @Binding public var projectFilter: String?
    public let onAuthorizeDirectory: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @Environment(\.dashboardScrollEnabled) private var scrollEnabled

    @State private var searchText: String = ""
    @State private var sortOrder: SortOrder = .recent
    @State private var selectedSessionId: String?
    @State private var copiedSessionId: String?
    @State private var isCallTimelineExpanded: Bool = false
    #if canImport(AppKit)
    @State private var preferredScrollerStyle: NSScroller.Style = NSScroller.preferredScrollerStyle
    #endif

    private enum SortOrder: CaseIterable, Identifiable {
        case recent
        case cost
        case tokens
        var id: Self { self }
    }

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    private func sortOrderLabel(_ order: SortOrder) -> String {
        switch order {
        case .recent: return GQuotaL10n.string(.dashboardSortRecent, language: lang)
        case .cost: return GQuotaL10n.string(.dashboardSortCost, language: lang)
        case .tokens: return GQuotaL10n.string(.dashboardSortTokens, language: lang)
        }
    }

    public init(
        data: DashboardPresentationData,
        projectFilter: Binding<String?> = .constant(nil),
        onAuthorizeDirectory: @escaping () -> Void = {}
    ) {
        self.data = data
        self._projectFilter = projectFilter
        self.onAuthorizeDirectory = onAuthorizeDirectory
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !data.hasAuthorizedLocalDirectory && data.sessions.isEmpty {
                DashboardScrollContainer {
                    LocalDirectoryAuthBanner(language: lang, onAuthorize: onAuthorizeDirectory)
                        .padding(DashboardLayout.pagePadding)
                }
            } else {
                let filtered = filteredSessions
                HStack(spacing: 14) {
                    // Left master list
                    DashboardBentoCard(padding: 12) {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                    if scrollEnabled {
                                        TextField(GQuotaL10n.string(.dashboardSearchSessions, language: lang), text: $searchText)
                                            .textFieldStyle(.plain)
                                            .font(.system(size: 12))
                                    } else {
                                        Text(GQuotaL10n.string(.dashboardSearchSessions, language: lang))
                                            .font(.system(size: 12))
                                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.55))
                                )

                                Menu {
                                    Button(GQuotaL10n.string(.dashboardSortRecent, language: lang)) { sortOrder = .recent }
                                    Button(GQuotaL10n.string(.dashboardSortCost, language: lang)) { sortOrder = .cost }
                                    Button(GQuotaL10n.string(.dashboardSortTokens, language: lang)) { sortOrder = .tokens }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(sortOrderLabel(sortOrder))
                                            .font(.system(size: 11.5, weight: .medium))
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.system(size: 9.5, weight: .semibold))
                                    }
                                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.55))
                                    )
                                }
                                .buttonStyle(.plain)
                                .fixedSize()
                            }

                            if let projectFilter {
                                HStack(spacing: 6) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(DashboardPalette.geminiIndigo)
                                    Text(projectFilter)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        self.projectFilter = nil
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(DashboardPalette.geminiIndigo.opacity(0.12))
                                )
                            }

                            if filtered.isEmpty {
                                Text(GQuotaL10n.string(.dashboardSessionEmpty, language: lang))
                                    .font(.system(size: 12))
                                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                DashboardScrollContainer {
                                    LazyVStack(spacing: 6) {
                                        ForEach(filtered) { session in
                                            sessionRow(session, isSelected: activeSelection(in: filtered)?.sessionId == session.sessionId)
                                                .onTapGesture {
                                                    selectedSessionId = session.sessionId
                                                }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(minWidth: 310, maxWidth: 360)

                    // Right detail inspector
                    DashboardBentoCard(padding: 0) {
                        if let active = activeSelection(in: filtered) {
                            sessionInspector(active)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        } else {
                            Text(GQuotaL10n.string(.dashboardSessionEmpty, language: lang))
                                .font(.system(size: 12.5))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                .padding(15)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(DashboardLayout.pagePadding)
                .onChange(of: selectedSessionId) { _, _ in
                    isCallTimelineExpanded = false
                }
            }
        }
    }

    private var filteredSessions: [SessionTokenRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = data.sessions.filter { session in
            if let projectFilter, session.projectName != projectFilter {
                return false
            }
            if query.isEmpty {
                return true
            }
            return (session.sessionTitle?.lowercased().contains(query) ?? false)
                || (session.sessionSummary?.lowercased().contains(query) ?? false)
                || session.contentHighlights.contains { $0.lowercased().contains(query) }
                || session.projectName.lowercased().contains(query)
                || session.modelName.lowercased().contains(query)
                || session.sessionId.lowercased().contains(query)
        }

        switch sortOrder {
        case .recent:
            return base.sorted { $0.endedAt > $1.endedAt }
        case .cost:
            return base.sorted { $0.estimatedCostUSD > $1.estimatedCostUSD }
        case .tokens:
            return base.sorted { $0.totalTokens > $1.totalTokens }
        }
    }

    private func activeSelection(in list: [SessionTokenRecord]) -> SessionTokenRecord? {
        if let selectedSessionId, let match = list.first(where: { $0.sessionId == selectedSessionId }) {
            return match
        }
        return list.first
    }

    private func sessionRow(_ session: SessionTokenRecord, isSelected: Bool) -> some View {
        let primaryTitle = session.sessionTitle ?? session.projectName
        let secondaryLine = session.sessionTitle != nil
            ? "\(session.projectName) · \(session.modelName)"
            : session.modelName

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(primaryTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    .lineLimit(1)
                Spacer()
                if session.isPriced {
                    Text(TokenCostEstimator.formatUSD(session.estimatedCostUSD))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                } else {
                    Text(GQuotaL10n.string(.dashboardUnpricedLabel, language: lang))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(DashboardPalette.costAmber)
                }
            }

            HStack(spacing: 6) {
                Text(secondaryLine)
                    .font(.system(size: 11))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    .lineLimit(1)
                Spacer()
                Text(TokenFormatter.formatCompactCount(session.totalTokens))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
            }

            HStack(spacing: 6) {
                Text(Self.dateTimeFormatter.string(from: session.endedAt))
                    .font(.system(size: 10, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.8))
                Spacer()
                Text(session.source.uppercased())
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.75))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? DashboardPalette.geminiIndigo.opacity(colorScheme == .dark ? 0.22 : 0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isSelected ? DashboardPalette.geminiIndigo.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var legacyScrollerReserveWidth: CGFloat {
        guard scrollEnabled else { return 0 }
        #if canImport(AppKit)
        guard preferredScrollerStyle == .legacy else { return 0 }
        return ceil(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)) + 1
        #else
        return 0
        #endif
    }

    private func sessionInspector(_ session: SessionTokenRecord) -> some View {
        let avgCallCost = session.callCount > 0 ? session.estimatedCostUSD / Double(session.callCount) : 0
        let isCopied = copiedSessionId == session.sessionId
        let reserveWidth = legacyScrollerReserveWidth

        return GeometryReader { outer in
            let fixedContentWidth = max(0, outer.size.width - reserveWidth)

            DashboardScrollContainer {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.sessionTitle ?? session.projectName)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(DashboardPalette.geminiIndigo)
                                Text(session.projectName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                                    .lineLimit(1)
                            }

                            Text("·")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.6))

                            Text(session.modelName)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                                .lineLimit(1)

                            Text("·")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.6))

                            Text(session.source.uppercased())
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                        }
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Image(systemName: "clock")
                                    .font(.system(size: 10))
                                Text(sessionTimeRangeText(session))
                                    .font(.system(size: 11, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

                            Button {
                                copySessionId(session.sessionId)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(isCopied ? GQuotaL10n.string(.dashboardSessionIDCopied, language: lang) : shortSessionId(session.sessionId))
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                }
                                .foregroundStyle(isCopied ? DashboardPalette.antigravityText(for: colorScheme) : AuroraPalette.secondaryText(for: colorScheme))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.6))
                                )
                            }
                            .buttonStyle(.plain)
                            .help(GQuotaL10n.string(.dashboardSessionCopyIDHelp, language: lang))
                        }
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 4) {
                        if session.isPriced {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(TokenCostEstimator.formatUSD(session.estimatedCostUSD))
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                                    .fixedSize()
                                Text("USD")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.75))
                                    .fixedSize()
                            }
                            if session.unpricedTokens > 0 {
                                StatusBadgeCapsule(
                                    label: GQuotaL10n.format(.dashboardUnpricedNoteFormat, language: lang, TokenFormatter.formatCompactCount(session.unpricedTokens)),
                                    tint: DashboardPalette.costAmber
                                )
                            }
                        } else {
                            StatusBadgeCapsule(
                                label: GQuotaL10n.string(.dashboardUnpricedLabel, language: lang),
                                tint: DashboardPalette.costAmber
                            )
                        }
                    }
                }

                // Meta summary strip
                HStack(spacing: 8) {
                    metaChip(title: GQuotaL10n.string(.dashboardColTokens, language: lang), value: TokenFormatter.formatCompactCount(session.totalTokens))
                    metaChip(title: GQuotaL10n.string(.dashboardSessionDuration, language: lang), value: formatDuration(session.durationSeconds))
                    metaChip(title: GQuotaL10n.string(.dashboardSessionCalls, language: lang), value: "\(session.callCount)")
                    metaChip(title: GQuotaL10n.string(.dashboardSessionAvgCallCost, language: lang), value: session.isPriced ? TokenCostEstimator.formatUSD(avgCallCost) : "—")
                    metaChip(title: GQuotaL10n.string(.dashboardKpiCache, language: lang), value: TokenFormatter.formatPercent(session.cacheHitRate))
                }

                Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))

                // Segmented Token Composition Bar
                VStack(alignment: .leading, spacing: 6) {
                    tokenSegmentedBar(session)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        tokenStatTile(
                            label: GQuotaL10n.string(.dashboardSessionInput, language: lang),
                            count: session.inputTokens,
                            total: session.totalTokens,
                            color: DashboardPalette.geminiIndigo
                        )
                        tokenStatTile(
                            label: GQuotaL10n.string(.dashboardSessionOutput, language: lang),
                            count: session.outputTokens + session.thinkingTokens,
                            total: session.totalTokens,
                            color: DashboardPalette.outputLavender
                        )
                        tokenStatTile(
                            label: GQuotaL10n.string(.dashboardSessionCacheRead, language: lang),
                            count: session.cacheReadTokens,
                            total: session.totalTokens,
                            color: DashboardPalette.antigravityTeal
                        )
                        tokenStatTile(
                            label: GQuotaL10n.string(.dashboardSessionCacheWrite, language: lang),
                            count: session.cacheWriteTokens,
                            total: session.totalTokens,
                            color: DashboardPalette.costAmber
                        )
                    }
                }

                Divider().overlay(AuroraPalette.dividerColor(for: colorScheme))

                // Work Summary Card (primary content focus)
                workSummaryCard(session)

                // Adaptive Call Timeline (previews top calls when summary leaves room, expands on demand)
                callTimelineSection(session)

                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10.5))
                    Text(GQuotaL10n.string(.dashboardCostDisclaimer, language: lang))
                        .font(.system(size: 10.5))
                }
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme).opacity(0.78))
                    }
                    .padding(.top, 15)
                    .padding(.bottom, 15)
                    .padding(.leading, 15)
                    .padding(.trailing, reserveWidth > 0 ? 8 : 15)
                    .frame(width: fixedContentWidth, alignment: .topLeading)

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        #if canImport(AppKit)
        .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
            preferredScrollerStyle = NSScroller.preferredScrollerStyle
        }
        #endif
    }

    private func defaultPreviewCallCount(for session: SessionTokenRecord) -> Int {
        guard !session.calls.isEmpty else { return 0 }
        let summaryChars = session.sessionSummary?.count ?? 0
        let estimatedSummaryLines = summaryChars > 0 ? min(13, Int(ceil(Double(summaryChars) / 55.0))) : 1
        let highlightWeight = min(5, session.contentHighlights.count) * 2
        let totalWeight = estimatedSummaryLines + highlightWeight
        if totalWeight <= 6 {
            return min(3, session.calls.count)
        } else if totalWeight <= 10 {
            return min(2, session.calls.count)
        } else if totalWeight <= 13 {
            return min(1, session.calls.count)
        }
        return 0
    }

    private func callTimelineSection(_ session: SessionTokenRecord) -> some View {
        let previewCount = defaultPreviewCallCount(for: session)
        let displayedCalls: [SessionCallRecord] = if isCallTimelineExpanded {
            session.calls
        } else {
            Array(session.calls.prefix(previewCount))
        }
        let canToggle = session.calls.count > previewCount || isCallTimelineExpanded

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(GQuotaL10n.string(.dashboardSessionCallTimelineTitle, language: lang))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                if !session.calls.isEmpty {
                    Text(GQuotaL10n.format(.dashboardModelCallsFormat, language: lang, session.calls.count))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }
                Spacer()
                if canToggle {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isCallTimelineExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(GQuotaL10n.string(
                                isCallTimelineExpanded ? .dashboardSessionCollapseCalls : .dashboardSessionShowAllCalls,
                                language: lang
                            ))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            Image(systemName: isCallTimelineExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                    }
                    .buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard canToggle else { return }
                withAnimation(.easeInOut(duration: 0.18)) {
                    isCallTimelineExpanded.toggle()
                }
            }

            if session.calls.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    Text(GQuotaL10n.string(.dashboardSessionNoCallDetails, language: lang))
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.32))
                )
            } else if !displayedCalls.isEmpty {
                LazyVStack(spacing: 6) {
                    ForEach(displayedCalls) { call in
                        callTimelineRow(call)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.26))
        )
    }

    private func workSummaryCard(_ session: SessionTokenRecord) -> some View {
        let hasContent = session.sessionSummary != nil
            || !session.contentHighlights.isEmpty
            || session.sessionTitle != nil

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DashboardPalette.geminiIndigo)
                Text(GQuotaL10n.string(.dashboardSessionSummaryTitle, language: lang))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                Spacer()
            }

            if hasContent {
                VStack(alignment: .leading, spacing: 7) {
                    if session.sessionSummary == nil, let title = session.sessionTitle {
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                            .lineLimit(2)
                    }

                    if let summary = session.sessionSummary {
                        Text(summary)
                            .font(.system(size: 12))
                            .lineSpacing(2.5)
                            .lineLimit(13)
                            .foregroundStyle(AuroraPalette.primaryText(for: colorScheme).opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !session.contentHighlights.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(GQuotaL10n.string(.dashboardSessionHighlightsTitle, language: lang))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

                            ForEach(Array(session.contentHighlights.prefix(5).enumerated()), id: \.offset) { _, item in
                                highlightRow(item)
                            }
                        }
                        .padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.38))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AuroraPalette.dividerColor(for: colorScheme).opacity(0.6), lineWidth: 1)
                )
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 13.5))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                    Text(GQuotaL10n.string(.dashboardSessionNoSummary, language: lang))
                        .font(.system(size: 12))
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.32))
                )
            }
        }
    }

    private func highlightRow(_ rawItem: String) -> some View {
        let displayText = rawItem.hasPrefix("✓ ") ? String(rawItem.dropFirst(2)) : rawItem

        return HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(DashboardPalette.antigravityTeal)
                .padding(.top, 2)
            Text(displayText)
                .font(.system(size: 12))
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme).opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func callTimelineRow(_ call: SessionCallRecord) -> some View {
        let cachedTotal = call.cacheReadTokens + call.cacheWriteTokens
        let outputTotal = call.outputTokens + call.thinkingTokens

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(Self.callTimeFormatter.string(from: call.timestamp))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))

                Text(call.modelName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if call.durationSeconds > 0 {
                    Text(formatDuration(call.durationSeconds))
                        .font(.system(size: 10.5, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }

                if call.isPriced {
                    Text(TokenCostEstimator.formatUSD(call.estimatedCostUSD))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DashboardPalette.antigravityText(for: colorScheme))
                } else {
                    Text(GQuotaL10n.string(.dashboardUnpricedLabel, language: lang))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(DashboardPalette.costAmber)
                }
            }

            HStack(spacing: 10) {
                Text("\(GQuotaL10n.string(.dashboardSessionInput, language: lang)) \(TokenFormatter.formatCompactCount(call.inputTokens))")
                Text("\(GQuotaL10n.string(.dashboardSeriesCached, language: lang)) \(TokenFormatter.formatCompactCount(cachedTotal))")
                Text("\(GQuotaL10n.string(.dashboardSessionOutput, language: lang)) \(TokenFormatter.formatCompactCount(outputTotal))")
                Spacer()
                Text(TokenFormatter.formatCompactCount(call.totalTokens))
                    .fontWeight(.medium)
            }
            .font(.system(size: 10.5, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.35))
        )
    }

    private func metaChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.45))
        )
    }

    private func tokenSegmentedBar(_ session: SessionTokenRecord) -> some View {
        let total = max(1, session.totalTokens)
        let segments: [(Double, LinearGradient)] = [
            (Double(session.inputTokens) / Double(total), DashboardPalette.geminiGradient(for: colorScheme)),
            (Double(session.cacheReadTokens) / Double(total), DashboardPalette.antigravityGradient(for: colorScheme)),
            (Double(session.outputTokens + session.thinkingTokens) / Double(total), DashboardPalette.outputGradient(for: colorScheme)),
            (Double(session.cacheWriteTokens) / Double(total), DashboardPalette.costAmberGradient(for: colorScheme))
        ]

        return GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(0..<segments.count, id: \.self) { idx in
                    let (ratio, gradient) = segments[idx]
                    if ratio > 0.005 {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(gradient)
                            .frame(width: max(4, geo.size.width * ratio - 2))
                    }
                }
            }
        }
        .frame(height: 9)
        .padding(.vertical, 1)
    }

    private func tokenStatTile(label: String, count: Int, total: Int, color: Color) -> some View {
        let ratio = total > 0 ? Double(count) / Double(total) : 0
        return HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                HStack(spacing: 6) {
                    Text(TokenFormatter.formatCompactCount(count))
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(TokenFormatter.formatPercent(ratio))
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AuroraPalette.secondaryText(for: colorScheme))
                }
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AuroraPalette.trackFill(for: colorScheme).opacity(0.42))
        )
    }

    private func copySessionId(_ id: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id, forType: .string)
        #endif
        copiedSessionId = id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if copiedSessionId == id {
                copiedSessionId = nil
            }
        }
    }

    private func shortSessionId(_ id: String) -> String {
        id.count <= 12 ? id : "\(id.prefix(8))…"
    }

    private func sessionTimeRangeText(_ session: SessionTokenRecord) -> String {
        if Calendar.current.isDate(session.startedAt, inSameDayAs: session.endedAt) {
            return "\(Self.dateTimeFormatter.string(from: session.startedAt)) – \(Self.shortTimeFormatter.string(from: session.endedAt))"
        }
        return "\(Self.dateTimeFormatter.string(from: session.startedAt)) – \(Self.dateTimeFormatter.string(from: session.endedAt))"
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        let m = s / 60
        if m < 60 { return "\(m)m \(s % 60)s" }
        return "\(m / 60)h \(m % 60)m"
    }

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private static let callTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
