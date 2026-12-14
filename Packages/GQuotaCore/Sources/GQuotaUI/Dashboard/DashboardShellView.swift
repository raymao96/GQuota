import SwiftUI
import GQuotaCore

/// Native macOS `NavigationSplitView` Dashboard shell with frosted sidebar,
/// bottom connection status pill + settings gear, and unified native `.toolbar`.
public struct DashboardShellView<SettingsContent: View>: View {
    public let data: DashboardPresentationData
    @Binding public var selection: DashboardNavItem
    @Binding public var selectedRange: UsageDateRangeFilter
    @Binding public var selectedSource: UsageSourceFilter
    public let isLocalOnlyMode: Bool

    public var onRescan: () -> Void
    public var onExportJSON: () -> Void
    public var onExportCSV: () -> Void
    public var onExportScreenshot: () -> Void
    public var onOpenSettings: () -> Void
    public var onOpenSignIn: () -> Void
    public var onAuthorizeDirectory: () -> Void
    public var onOpenQuotasResets: (() -> Void)?
    public var onEnterLocalOnlyMode: (() -> Void)?
    public var settingsContent: () -> SettingsContent

    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    @State private var projectSessionFilter: String?
    @State private var showingConnectionPopover = false
    @State private var dismissedSignInGate = false
    @State private var dismissedSignInBanner = false

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    private var isUnauthenticated: Bool {
        !data.bundle.isSignedIn
            || (data.bundle.gemini.dataSource == .authRequired
                && data.bundle.antigravity.dataSource == .authRequired)
    }

    private var effectiveLocalOnlyMode: Bool {
        isLocalOnlyMode || dismissedSignInGate
    }

    private var shouldShowSignInGate: Bool {
        isUnauthenticated
            && selection != .settings
            && !effectiveLocalOnlyMode
    }

    public init(
        data: DashboardPresentationData,
        selection: Binding<DashboardNavItem>,
        selectedRange: Binding<UsageDateRangeFilter>,
        selectedSource: Binding<UsageSourceFilter> = .constant(.all),
        isLocalOnlyMode: Bool = false,
        onRescan: @escaping () -> Void = {},
        onExportJSON: @escaping () -> Void = {},
        onExportCSV: @escaping () -> Void = {},
        onExportScreenshot: @escaping () -> Void = {},
        onOpenSettings: @escaping () -> Void = {},
        onOpenSignIn: @escaping () -> Void = {},
        onAuthorizeDirectory: @escaping () -> Void = {},
        onOpenQuotasResets: (() -> Void)? = nil,
        onEnterLocalOnlyMode: (() -> Void)? = nil,
        @ViewBuilder settingsContent: @escaping () -> SettingsContent
    ) {
        self.data = data
        self._selection = selection
        self._selectedRange = selectedRange
        self._selectedSource = selectedSource
        self.isLocalOnlyMode = isLocalOnlyMode
        self.onRescan = onRescan
        self.onExportJSON = onExportJSON
        self.onExportCSV = onExportCSV
        self.onExportScreenshot = onExportScreenshot
        self.onOpenSettings = onOpenSettings
        self.onOpenSignIn = onOpenSignIn
        self.onAuthorizeDirectory = onAuthorizeDirectory
        self.onOpenQuotasResets = onOpenQuotasResets
        self.onEnterLocalOnlyMode = onEnterLocalOnlyMode
        self.settingsContent = settingsContent
    }

    public var body: some View {
        let resolvedScheme = AuroraPalette.resolvedScheme(preference: data.bundle.preferences.theme, system: systemScheme)

        NavigationSplitView {
            sidebarContent(scheme: resolvedScheme)
                .navigationSplitViewColumnWidth(min: 204, ideal: 218, max: 250)
        } detail: {
            ZStack {
                if shouldShowSignInGate {
                    signInWelcomeView(scheme: resolvedScheme)
                } else {
                    detailContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DashboardPalette.canvasBackground(for: resolvedScheme))
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Text(selection.title(for: lang))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: resolvedScheme))
                }

                if selection != .settings && !shouldShowSignInGate {
                    if selection != .quotasResets {
                        ToolbarItem(placement: .principal) {
                            HStack(spacing: 10) {
                                Picker("", selection: $selectedSource) {
                                    ForEach(UsageSourceFilter.allCases) { source in
                                        Text(source.label(for: lang)).tag(source)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .frame(width: 175)

                                if selection != .sessions && selection != .monthly {
                                    Picker("", selection: $selectedRange) {
                                        Text(GQuotaL10n.string(.dashboardRange7D, language: lang)).tag(UsageDateRangeFilter.sevenDays)
                                        Text(GQuotaL10n.string(.dashboardRange30D, language: lang)).tag(UsageDateRangeFilter.thirtyDays)
                                        Text(GQuotaL10n.string(.dashboardRange90D, language: lang)).tag(UsageDateRangeFilter.ninetyDays)
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.segmented)
                                    .frame(width: 195)
                                }
                            }
                        }
                    }

                    ToolbarItemGroup(placement: .primaryAction) {
                        syncCapsule(scheme: resolvedScheme)

                        Button(action: onRescan) {
                            if data.isRescanning {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .disabled(data.isRescanning)
                        .help(GQuotaL10n.string(.dashboardRescanHelp, language: lang))

                        Menu {
                            Button(GQuotaL10n.string(.dashboardExportJSON, language: lang), action: onExportJSON)
                            Button(GQuotaL10n.string(.dashboardExportCSV, language: lang), action: onExportCSV)
                            Divider()
                            Button(GQuotaL10n.string(.dashboardExportScreenshot, language: lang), action: onExportScreenshot)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .help(GQuotaL10n.string(.dashboardExportHelp, language: lang))
                    }
                }
            }
        }
        .navigationTitle("")
        .environment(\.colorScheme, resolvedScheme)
        .onAppear {
            if isUnauthenticated && selection == .quotasResets {
                selection = .overview
            }
        }
        .onChange(of: isUnauthenticated) { _, nowUnauthenticated in
            if nowUnauthenticated {
                dismissedSignInGate = false
                dismissedSignInBanner = false
                if selection != .settings {
                    selection = .overview
                }
            }
        }
    }

    private func signInWelcomeView(scheme: ColorScheme) -> some View {
        GeometryReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 22) {
                    Spacer(minLength: 20)

                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        DashboardPalette.geminiIndigo,
                                        DashboardPalette.antigravityTeal
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 64, height: 64)
                            .shadow(
                                color: DashboardPalette.geminiIndigo.opacity(scheme == .dark ? 0.35 : 0.25),
                                radius: 16,
                                x: 0,
                                y: 6
                            )

                        FourPointSparkleShape()
                            .fill(Color.white)
                            .frame(width: 30, height: 30)
                    }

                    VStack(spacing: 8) {
                        Text(GQuotaL10n.string(.dashboardSignInGateTitle, language: lang))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                            .multilineTextAlignment(.center)

                        Text(GQuotaL10n.string(.dashboardSignInGateSubtitle, language: lang))
                            .font(.system(size: 13.5))
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 620)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        welcomeFeaturePill(
                            icon: "gauge.with.dots.needle.33percent",
                            text: GQuotaL10n.string(.dashboardSignInGatePillQuota, language: lang),
                            scheme: scheme
                        )
                        welcomeFeaturePill(
                            icon: "chart.bar.xaxis",
                            text: GQuotaL10n.string(.dashboardSignInGatePillLocal, language: lang),
                            scheme: scheme
                        )
                        welcomeFeaturePill(
                            icon: "clock.arrow.circlepath",
                            text: GQuotaL10n.string(.dashboardSignInGatePillPrivacy, language: lang),
                            scheme: scheme
                        )
                    }

                    VStack(spacing: 10) {
                        Button(action: onOpenSignIn) {
                            Text(GQuotaL10n.string(.uiSignInWithGoogle, language: lang))
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: scheme))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            dismissedSignInGate = true
                            dismissedSignInBanner = false
                            onEnterLocalOnlyMode?()
                        } label: {
                            Text(GQuotaL10n.string(.dashboardSignInGateSkip, language: lang))
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.76))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AuroraPalette.cardFill(for: scheme).opacity(scheme == .dark ? 0.45 : 0.72))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            scheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.12),
                                            lineWidth: 1
                                        )
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(width: 260)
                    .padding(.top, 4)

                    Spacer(minLength: 28)
                }
                .padding(32)
                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
            .scrollIndicators(.never)
        }
    }

    private func welcomeFeaturePill(icon: String, text: String, scheme: ColorScheme) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
            Text(text)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(AuroraPalette.cardFill(for: scheme))
        )
        .overlay(
            Capsule()
                .strokeBorder(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
        )
    }

    private func sidebarContent(scheme: ColorScheme) -> some View {
        let overviewItems: [DashboardNavItem] = isUnauthenticated ? [.overview] : DashboardNavItem.overviewGroup
        return List(selection: $selection) {
            Section(GQuotaL10n.string(.dashboardGroupOverview, language: lang)) {
                ForEach(overviewItems) { item in
                    Label(item.title(for: lang), systemImage: item.symbolName)
                        .tag(item)
                }
            }

            Section(GQuotaL10n.string(.dashboardGroupAnalysis, language: lang)) {
                ForEach(DashboardNavItem.analysisGroup) { item in
                    Label(item.title(for: lang), systemImage: item.symbolName)
                        .tag(item)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(DashboardPalette.sidebarBackground(for: scheme))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                    .overlay(AuroraPalette.dividerColor(for: scheme))

                // Minimal bottom status bar (dot + status + Settings gear)
                HStack(spacing: 8) {
                    Button {
                        showingConnectionPopover.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(overallConnectionTint(scheme: scheme))
                                .frame(width: 7, height: 7)
                            Text(overallConnectionLabel)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showingConnectionPopover, arrowEdge: .top) {
                        connectionStatusPopover(scheme: scheme)
                    }

                    Spacer()

                    let isSettingsSelected = selection == .settings
                    Button {
                        if SettingsContent.self != EmptyView.self {
                            selection = .settings
                        } else {
                            onOpenSettings()
                        }
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: isSettingsSelected ? .semibold : .medium))
                            .foregroundStyle(isSettingsSelected ? Color.accentColor : AuroraPalette.secondaryText(for: scheme))
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isSettingsSelected ? Color.accentColor.opacity(scheme == .dark ? 0.22 : 0.14) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(GQuotaL10n.string(.popoverSettings, language: lang)) (⌘,)")
                    .accessibilityAddTraits(isSettingsSelected ? .isSelected : [])
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(DashboardPalette.sidebarBackground(for: scheme))
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selection {
        case .overview:
            DashboardOverviewView(
                data: data,
                showSignInBanner: false,
                onDismissSignInBanner: nil,
                onSignIn: onOpenSignIn,
                onAuthorizeDirectory: onAuthorizeDirectory,
                onOpenQuotasResets: {
                    if let onOpenQuotasResets {
                        onOpenQuotasResets()
                    } else {
                        selection = .quotasResets
                    }
                }
            )
        case .quotasResets:
            DashboardQuotasResetsView(
                data: data,
                onSignIn: onOpenSignIn
            )
        case .sessions:
            DashboardSessionsView(
                data: data,
                projectFilter: $projectSessionFilter,
                onAuthorizeDirectory: onAuthorizeDirectory
            )
        case .models:
            DashboardModelsView(
                data: data,
                onAuthorizeDirectory: onAuthorizeDirectory
            )
        case .projects:
            DashboardProjectsView(
                data: data,
                onSelectProject: { project in
                    projectSessionFilter = project
                    selection = .sessions
                },
                onAuthorizeDirectory: onAuthorizeDirectory
            )
        case .daily:
            DashboardDailyView(
                data: data,
                onAuthorizeDirectory: onAuthorizeDirectory
            )
        case .monthly:
            DashboardMonthlyView(
                data: data,
                onAuthorizeDirectory: onAuthorizeDirectory
            )
        case .settings:
            settingsContent()
        }
    }

    private func syncCapsule(scheme: ColorScheme) -> some View {
        let label: String = {
            if let last = data.syncStatus.lastUpdatedAt {
                return GQuotaL10n.format(.dashboardSyncDaysFormat, language: lang, data.syncStatus.syncedDaysCount, DashboardShellFormatters.timeFormatter.string(from: last))
            }
            return GQuotaL10n.string(.dashboardSyncNotScanned, language: lang)
        }()

        return Text(label)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(AuroraPalette.trackFill(for: scheme).opacity(0.65))
            )
    }

    private func connectionStatusPopover(scheme: ColorScheme) -> some View {
        Group {
            if isUnauthenticated {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(effectiveLocalOnlyMode ? DashboardPalette.antigravityTeal : AuroraPalette.secondaryText(for: scheme))
                            .frame(width: 7.5, height: 7.5)
                        Text(GQuotaL10n.string(
                            effectiveLocalOnlyMode ? .dashboardStatusLocalMode : .settingsNotSignedInTitle,
                            language: lang
                        ))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    }

                    Text(GQuotaL10n.string(
                        effectiveLocalOnlyMode ? .dashboardLocalStatusPopoverBody : .settingsLocalModeSignInPrompt,
                        language: lang
                    ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        showingConnectionPopover = false
                        onOpenSignIn()
                    } label: {
                        Text(GQuotaL10n.string(
                            effectiveLocalOnlyMode ? .popoverSignInForCloud : .uiSignInWithGoogle,
                            language: lang
                        ))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: scheme))
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .frame(width: 248)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    connectionRow(name: PoolKind.gemini.displayName, snapshot: data.bundle.gemini)
                    Divider()
                    connectionRow(name: PoolKind.antigravity.displayName, snapshot: data.bundle.antigravity)
                }
                .padding(12)
                .frame(width: 240)
            }
        }
    }

    private func connectionRow(name: String, snapshot: QuotaSnapshot) -> some View {
        HStack {
            PoolLogoBadge(pool: snapshot.service, size: 13)
            Text(name)
                .font(.system(size: 12.5, weight: .semibold))
            Spacer()
            StatusDotPill(source: snapshot.dataSource, compact: false)
        }
    }

    private func overallConnectionTint(scheme: ColorScheme) -> Color {
        if isUnauthenticated {
            return effectiveLocalOnlyMode
                ? DashboardPalette.antigravityTeal
                : AuroraPalette.secondaryText(for: scheme)
        }
        if data.bundle.gemini.dataSource.isHealthy || data.bundle.antigravity.dataSource.isHealthy {
            return AuroraPalette.statusTint(for: .accountSession)
        }
        if data.bundle.gemini.dataSource == .stale || data.bundle.antigravity.dataSource == .stale {
            return AuroraPalette.statusTint(for: .stale)
        }
        return AuroraPalette.statusTint(for: .authRequired)
    }

    private var overallConnectionLabel: String {
        if isUnauthenticated {
            return GQuotaL10n.string(
                effectiveLocalOnlyMode ? .dashboardStatusLocalMode : .settingsNotSignedInTitle,
                language: lang
            )
        }
        if data.bundle.gemini.dataSource.isHealthy || data.bundle.antigravity.dataSource.isHealthy {
            return GQuotaL10n.string(.dashboardStatusConnected, language: lang)
        }
        if data.bundle.isSignedIn {
            return GQuotaL10n.string(.dashboardStatusDisconnected, language: lang)
        }
        return GQuotaL10n.string(.uiSignInNeeded, language: lang)
    }

}

private enum DashboardShellFormatters {
    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

public extension DashboardShellView where SettingsContent == EmptyView {
    init(
        data: DashboardPresentationData,
        selection: Binding<DashboardNavItem>,
        selectedRange: Binding<UsageDateRangeFilter>,
        selectedSource: Binding<UsageSourceFilter> = .constant(.all),
        onRescan: @escaping () -> Void = {},
        onExportJSON: @escaping () -> Void = {},
        onExportCSV: @escaping () -> Void = {},
        onExportScreenshot: @escaping () -> Void = {},
        onOpenSettings: @escaping () -> Void = {},
        onOpenSignIn: @escaping () -> Void = {},
        onAuthorizeDirectory: @escaping () -> Void = {},
        onOpenQuotasResets: (() -> Void)? = nil
    ) {
        self.init(
            data: data,
            selection: selection,
            selectedRange: selectedRange,
            selectedSource: selectedSource,
            onRescan: onRescan,
            onExportJSON: onExportJSON,
            onExportCSV: onExportCSV,
            onExportScreenshot: onExportScreenshot,
            onOpenSettings: onOpenSettings,
            onOpenSignIn: onOpenSignIn,
            onAuthorizeDirectory: onAuthorizeDirectory,
            onOpenQuotasResets: onOpenQuotasResets,
            settingsContent: { EmptyView() }
        )
    }
}
