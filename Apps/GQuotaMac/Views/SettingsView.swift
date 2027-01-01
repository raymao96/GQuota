import SwiftUI
import AppKit
import UniformTypeIdentifiers
import GQuotaCore
import GQuotaUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case account
    case advanced

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .general:
            return "gearshape"
        case .account:
            return "person.crop.circle"
        case .advanced:
            return "wrench.and.screwdriver"
        }
    }

    func title(for language: AppLanguage) -> String {
        switch self {
        case .general:
            return GQuotaL10n.string(.settingsTabGeneral, language: language)
        case .account:
            return GQuotaL10n.string(.settingsTabAccount, language: language)
        case .advanced:
            return GQuotaL10n.string(.settingsTabAdvanced, language: language)
        }
    }
}

/// Embedded two-column Bento Settings view rendered inside the Dashboard right-hand detail pane.
struct DashboardSettingsView: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    @ObservedObject var updater: AppUpdaterController
    @ObservedObject var launchAtLogin: LaunchAtLoginController
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @State private var copiedDiagnostics = false
    @State private var showingClearHistoryConfirmation = false
    @State private var showingDisableCloudSyncConfirmation = false
    @State private var viewportHeight: CGFloat = 738

    init(
        viewModel: QuotaAppViewModel,
        updater: AppUpdaterController,
        launchAtLogin: LaunchAtLoginController? = nil,
        initialViewportHeight: CGFloat = 738,
        onOpenSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.updater = updater
        self._launchAtLogin = ObservedObject(wrappedValue: launchAtLogin ?? .shared)
        self._viewportHeight = State(initialValue: initialViewportHeight)
        self.onOpenSignIn = onOpenSignIn
        self.onSignOut = onSignOut
    }

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    private var isLocalMode: Bool {
        !viewModel.bundle.isSignedIn || !viewModel.bundle.preferences.syncCloudQuotas
    }

    var body: some View {
        let metrics = SettingsLayoutMetrics.forViewportHeight(viewportHeight, isLocalMode: isLocalMode)
        DashboardScrollContainer {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: metrics.cardSpacing) {
                    menuBarDisplayCard
                    if isLocalMode {
                        localTokenStatsCard(metrics: metrics)
                        cloudFolderSyncCard
                    } else {
                        autoRefreshCard
                    }
                    diagnosticsCard(metrics: metrics)
                }
                .frame(maxWidth: .infinity, alignment: .top)

                VStack(alignment: .leading, spacing: metrics.rightColumnCardSpacing) {
                    googleAccountCard
                    if !isLocalMode {
                        subscriptionCard
                        localTokenStatsCard(metrics: metrics)
                    }
                    if updater.isSupported {
                        softwareUpdateCard
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .padding(.horizontal, DashboardLayout.pagePadding)
            .padding(.vertical, metrics.outerVerticalPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .environment(\.settingsLayoutMetrics, metrics)
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        if proxy.size.height > 100 {
                            viewportHeight = proxy.size.height
                        }
                    }
                    .onChange(of: proxy.size.height) { _, newHeight in
                        if newHeight > 100 {
                            viewportHeight = newHeight
                        }
                    }
            }
        )
        .alert(
            GQuotaL10n.string(.settingsClearLocalHistoryConfirmTitle, language: lang),
            isPresented: $showingClearHistoryConfirmation
        ) {
            Button(GQuotaL10n.string(.settingsClearLocalHistoryConfirmButton, language: lang), role: .destructive) {
                viewModel.clearLocalUsageHistory()
            }
            Button(GQuotaL10n.string(.settingsCancel, language: lang), role: .cancel) {}
        } message: {
            Text(GQuotaL10n.string(.settingsClearLocalHistoryConfirmBody, language: lang))
        }
        .alert(
            GQuotaL10n.string(.settingsCloudBackupDisableConfirmTitle, language: lang),
            isPresented: $showingDisableCloudSyncConfirmation
        ) {
            Button(GQuotaL10n.string(.settingsCloudBackupTurnOff, language: lang), role: .destructive) {
                viewModel.disableCloudFolderSync()
            }
            Button(GQuotaL10n.string(.settingsCancel, language: lang), role: .cancel) {}
        } message: {
            Text(GQuotaL10n.string(.settingsCloudBackupDisableConfirmBody, language: lang))
        }
    }

    private var menuBarDisplayCard: some View {
        let metrics = SettingsLayoutMetrics.forViewportHeight(viewportHeight, isLocalMode: isLocalMode)
        return SettingsBentoCard(title: GQuotaL10n.string(isLocalMode ? .settingsSectionGeneralAppearance : .settingsSectionMenuBarDisplay, language: lang)) {
            if !isLocalMode {
                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsSparkRingSource, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize))
                        Spacer(minLength: 12)
                        Picker("", selection: Binding(
                            get: { viewModel.bundle.preferences.menuBarFocus },
                            set: { viewModel.setMenuBarFocus($0) }
                        )) {
                            ForEach(MenuBarPoolFocus.allCases) { focus in
                                Text(focus.label(for: lang)).tag(focus)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                }

                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsShowMenuBarPercentage, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize))
                        Spacer(minLength: 12)
                        Toggle("", isOn: Binding(
                            get: { viewModel.bundle.preferences.showMenuBarPercentage },
                            set: { viewModel.setShowMenuBarPercentage($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }

            SettingsRow {
                HStack(spacing: 12) {
                    Text(GQuotaL10n.string(.settingsKeepInDock, language: lang))
                        .font(.system(size: metrics.rowLabelFontSize))
                    Spacer(minLength: 12)
                    Toggle("", isOn: Binding(
                        get: { viewModel.bundle.preferences.showInDock },
                        set: { viewModel.setShowInDock($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }

            SettingsRow {
                LaunchAtLoginSettingsRow(launchAtLogin: launchAtLogin, language: lang)
            }

            if !isLocalMode {
                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsDisplayMode, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize))
                        Spacer(minLength: 12)
                        Picker("", selection: Binding(
                            get: { viewModel.bundle.preferences.displayMode },
                            set: { viewModel.setDisplayMode($0) }
                        )) {
                            ForEach(QuotaDisplayMode.allCases) { mode in
                                Text(mode.label(for: lang)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }
                }

                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsWidgetStyle, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize))
                        Spacer(minLength: 12)
                        Picker("", selection: Binding(
                            get: { viewModel.bundle.preferences.style },
                            set: { viewModel.setStyle($0) }
                        )) {
                            ForEach(WidgetVisualStyle.allCases) { style in
                                Text(style.label(for: lang)).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }
                }
            }

            SettingsRow {
                HStack(spacing: 12) {
                    Text(GQuotaL10n.string(.settingsTheme, language: lang))
                        .font(.system(size: metrics.rowLabelFontSize))
                    Spacer(minLength: 12)
                    Picker("", selection: Binding(
                        get: { viewModel.bundle.preferences.theme },
                        set: { viewModel.setTheme($0) }
                    )) {
                        ForEach(ThemePreference.allCases) { theme in
                            Text(theme.label(for: lang)).tag(theme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }
            }

            SettingsRow(showDivider: false) {
                DockIconPickerRow(viewModel: viewModel, language: lang)
            }
        }
    }

    private var autoRefreshCard: some View {
        let metrics = SettingsLayoutMetrics.forViewportHeight(viewportHeight, isLocalMode: isLocalMode)
        return SettingsBentoCard(title: GQuotaL10n.string(.settingsSectionAutoRefresh, language: lang)) {
            SettingsRow {
                HStack(spacing: 12) {
                    Text(GQuotaL10n.format(.settingsBackgroundIntervalFormat, language: lang, Int(viewModel.backgroundIntervalMinutes)))
                        .font(.system(size: metrics.rowLabelFontSize))
                        .monospacedDigit()
                    Spacer(minLength: 12)
                    Slider(value: $viewModel.backgroundIntervalMinutes, in: 5...60, step: 5)
                        .frame(width: 165)
                }
            }

            SettingsRow {
                HStack(spacing: 12) {
                    Text(GQuotaL10n.string(.settingsNotifyUnexpectedReset, language: lang))
                        .font(.system(size: metrics.rowLabelFontSize))
                    Spacer(minLength: 12)
                    Toggle("", isOn: Binding(
                        get: { viewModel.bundle.preferences.notifyOnUnexpectedReset },
                        set: { viewModel.setNotifyOnUnexpectedReset($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }

            SettingsRow(showDivider: false) {
                CloudFolderSyncSettingsRow(
                    viewModel: viewModel,
                    language: lang,
                    onRequestDisable: { showingDisableCloudSyncConfirmation = true }
                )
            }
        }
    }

    private var cloudFolderSyncCard: some View {
        SettingsBentoCard(title: GQuotaL10n.string(.settingsCloudBackupTitle, language: lang)) {
            SettingsRow(showDivider: false) {
                CloudFolderSyncSettingsRow(
                    viewModel: viewModel,
                    language: lang,
                    showTitle: false,
                    onRequestDisable: { showingDisableCloudSyncConfirmation = true }
                )
            }
        }
    }

    private func diagnosticsCard(metrics: SettingsLayoutMetrics) -> some View {
        SettingsBentoCard(title: GQuotaL10n.string(.settingsSectionDiagnostics, language: lang)) {
            SettingsRow(showDivider: false) {
                if isLocalMode {
                    VStack(alignment: .leading, spacing: metrics.sectionItemSpacing) {
                        Text(GQuotaL10n.string(.settingsLocalDiagnosticsDescription, language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 10) {
                            Spacer()
                            Button(GQuotaL10n.string(.settingsExportDiagnosticsBundle, language: lang)) {
                                exportDiagnosticsBundle()
                            }
                            .fixedSize()

                            Button(copiedDiagnostics
                                ? GQuotaL10n.string(.settingsCopied, language: lang)
                                : GQuotaL10n.string(.settingsCopyRedactedStructure, language: lang)) {
                                let report = viewModel.buildRedactedDiagnosticReport()
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(report, forType: .string)
                                copiedDiagnostics = true
                            }
                            .fixedSize()
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        Text(GQuotaL10n.string(.settingsDiagnosticsDescription, language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 8) {
                            Button(GQuotaL10n.string(.settingsExportDiagnosticsBundle, language: lang)) {
                                exportDiagnosticsBundle()
                            }
                            .fixedSize()

                            Button(copiedDiagnostics
                                ? GQuotaL10n.string(.settingsCopied, language: lang)
                                : GQuotaL10n.string(.settingsCopyRedactedStructure, language: lang)) {
                                let report = viewModel.buildRedactedDiagnosticReport()
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(report, forType: .string)
                                copiedDiagnostics = true
                            }
                            .fixedSize()
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }

    private var googleAccountCard: some View {
        let metrics = SettingsLayoutMetrics.forViewportHeight(viewportHeight, isLocalMode: isLocalMode)
        return SettingsBentoCard(
            title: GQuotaL10n.string(.settingsSectionGoogleAccount, language: lang)
        ) {
            SettingsRow(showDivider: viewModel.bundle.isSignedIn) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.bundle.isSignedIn
                            ? GQuotaL10n.string(.settingsSignedInTitle, language: lang)
                            : GQuotaL10n.string(.settingsLocalModeStatusTitle, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize, weight: .semibold))
                        Text(GQuotaL10n.string(
                            viewModel.bundle.isSignedIn ? .settingsCookiesLocalOnly : .settingsLocalModeSignInPrompt,
                            language: lang
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if viewModel.bundle.isSignedIn {
                        Button(GQuotaL10n.string(.popoverSignOut, language: lang), role: .destructive) {
                            onSignOut()
                        }
                        .fixedSize()
                    } else {
                        Button(GQuotaL10n.string(.uiSignInWithGoogle, language: lang)) {
                            onOpenSignIn()
                        }
                        .buttonStyle(.borderedProminent)
                        .fixedSize()
                    }
                }
            }

            if viewModel.bundle.isSignedIn {
                SettingsRow(showDivider: !isLocalMode) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsSyncCloudQuotas, language: lang))
                                .font(.system(size: metrics.rowLabelFontSize))
                            Spacer(minLength: 12)
                            Toggle("", isOn: Binding(
                                get: { viewModel.bundle.preferences.syncCloudQuotas },
                                set: { viewModel.setSyncCloudQuotas($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                        if !viewModel.bundle.preferences.syncCloudQuotas {
                            Text(GQuotaL10n.string(.settingsCloudSyncPausedNote, language: lang))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if !isLocalMode {
                SettingsRow {
                    SettingsPoolStatusRow(
                        title: PoolKind.gemini.displayName,
                        endpointHint: "gemini.google.com/usage",
                        snapshot: viewModel.bundle.gemini,
                        errorDetail: viewModel.bundle.geminiErrorDetail,
                        isRefreshing: viewModel.isRefreshingGemini
                    )
                }

                SettingsRow(showDivider: false) {
                    SettingsPoolStatusRow(
                        title: PoolKind.antigravity.displayName,
                        endpointHint: "antigravity.google.com",
                        snapshot: viewModel.bundle.antigravity,
                        errorDetail: viewModel.bundle.antigravityErrorDetail,
                        isRefreshing: viewModel.isRefreshingAntigravity
                    )
                }
            }
        }
    }

    private var subscriptionCard: some View {
        SettingsBentoCard(title: GQuotaL10n.string(.settingsSectionSubscription, language: lang)) {
            SubscriptionPlanSettingsRows(viewModel: viewModel, language: lang)
        }
    }

    private func localTokenStatsCard(metrics: SettingsLayoutMetrics) -> some View {
        SettingsBentoCard(title: GQuotaL10n.string(.settingsSectionLocalTokenStats, language: lang)) {
            if !isLocalMode {
                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.popoverShowLocalTokens, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize))
                        Spacer(minLength: 12)
                        Toggle("", isOn: Binding(
                            get: { viewModel.bundle.preferences.showLocalTokens },
                            set: { viewModel.setShowLocalTokens($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }

            SettingsRow {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GQuotaL10n.string(.settingsLocalAgyDirectory, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize, weight: .medium))
                        Text(GQuotaL10n.string(.settingsLocalAgyDirectorySubtitle, language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if viewModel.hasAuthorizedLocalDirectory {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(AuroraPalette.statusTint(for: .accountSession))
                                .frame(width: 6, height: 6)
                            Text(GQuotaL10n.string(.settingsAuthorizedStatus, language: lang))
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(AuroraPalette.statusTint(for: .accountSession))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(AuroraPalette.statusTint(for: .accountSession).opacity(0.14))
                        )
                    }
                    Button(GQuotaL10n.string(
                        viewModel.hasAuthorizedLocalDirectory ? .settingsReauthorizeFolder : .settingsAuthorizeFolder,
                        language: lang
                    )) {
                        viewModel.authorizeLocalGeminiDirectory()
                    }
                    .fixedSize()
                }
            }

            SettingsRow(showDivider: false) {
                VStack(alignment: .leading, spacing: metrics.sectionItemSpacing) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GQuotaL10n.format(.settingsPricingVersionFormat, language: lang, viewModel.pricingCatalogStatus.version))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        let sourceLabel = GQuotaL10n.string(
                            viewModel.pricingCatalogStatus.source == .remoteCached
                                ? .settingsPricingSourceRemote
                                : .settingsPricingSourceBuiltIn,
                            language: lang
                        )
                        let updatedLabel = viewModel.pricingCatalogStatus.lastUpdatedAt.map {
                            Self.pricingTimestampFormatter.string(from: $0)
                        } ?? GQuotaL10n.string(.settingsPricingNeverUpdated, language: lang)
                        Text(GQuotaL10n.format(.settingsPricingMetaFormat, language: lang, sourceLabel, updatedLabel))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button(GQuotaL10n.string(.settingsPricingCheckUpdate, language: lang)) {
                            Task { await viewModel.refreshPricingCatalog() }
                        }
                        .fixedSize()
                        Button(GQuotaL10n.string(.settingsClearLocalHistory, language: lang), role: .destructive) {
                            showingClearHistoryConfirmation = true
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }

    private var softwareUpdateCard: some View {
        let metrics = SettingsLayoutMetrics.forViewportHeight(viewportHeight, isLocalMode: isLocalMode)
        return SettingsBentoCard(title: GQuotaL10n.string(.settingsSectionSoftwareUpdate, language: lang)) {
            SettingsRow {
                HStack(spacing: 12) {
                    Text(GQuotaL10n.string(.settingsAutoCheckUpdates, language: lang))
                        .font(.system(size: metrics.rowLabelFontSize))
                    Spacer(minLength: 12)
                    Toggle("", isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.automaticallyChecksForUpdates = $0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }

            SettingsRow(showDivider: false) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GQuotaL10n.string(.settingsCurrentVersion, language: lang))
                            .font(.system(size: metrics.rowLabelFontSize))
                        Text(updater.currentVersionDisplay)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 12)
                    Button(GQuotaL10n.string(.settingsCheckForUpdates, language: lang)) {
                        updater.checkForUpdates()
                    }
                    .disabled(!updater.canCheckForUpdates)
                    .fixedSize()
                }
            }
        }
    }

    private func exportDiagnosticsBundle() {
        guard let data = viewModel.buildRedactedDiagnosticsJSONData() else { return }
        presentDiagnosticsSavePanel(data: data)
    }

    private static let pricingTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()
}

struct SettingsView: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    @ObservedObject var updater: AppUpdaterController
    @ObservedObject var launchAtLogin: LaunchAtLoginController
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @State private var selectedTab: SettingsTab
    @State private var copiedDiagnostics = false
    @State private var showingClearHistoryConfirmation = false
    @State private var showingDisableCloudSyncConfirmation = false

    init(
        viewModel: QuotaAppViewModel,
        updater: AppUpdaterController,
        launchAtLogin: LaunchAtLoginController? = nil,
        initialTab: SettingsTab = .general,
        onOpenSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.updater = updater
        self._launchAtLogin = ObservedObject(wrappedValue: launchAtLogin ?? .shared)
        self.onOpenSignIn = onOpenSignIn
        self.onSignOut = onSignOut
        self._selectedTab = State(initialValue: initialTab)
    }

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    private var isLocalMode: Bool {
        !viewModel.bundle.isSignedIn || !viewModel.bundle.preferences.syncCloudQuotas
    }

    var body: some View {
        VStack(spacing: 0) {
            settingsTabBar
            Divider()

            Group {
                switch selectedTab {
                case .general:
                    generalTabContent
                case .account:
                    accountTabContent
                case .advanced:
                    advancedTabContent
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(
            GQuotaL10n.string(.settingsCloudBackupDisableConfirmTitle, language: lang),
            isPresented: $showingDisableCloudSyncConfirmation
        ) {
            Button(GQuotaL10n.string(.settingsCloudBackupTurnOff, language: lang), role: .destructive) {
                viewModel.disableCloudFolderSync()
            }
            Button(GQuotaL10n.string(.settingsCancel, language: lang), role: .cancel) {}
        } message: {
            Text(GQuotaL10n.string(.settingsCloudBackupDisableConfirmBody, language: lang))
        }
    }

    private var settingsTabBar: some View {
        HStack(spacing: 8) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    selectedTab = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 17, weight: .regular))
                            .symbolRenderingMode(.monochrome)
                        Text(tab.title(for: lang))
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(minWidth: 76)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                isSelected
                                    ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.075)
                                    : Color.clear
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(
            colorScheme == .dark
                ? Color.white.opacity(0.025)
                : Color.black.opacity(0.02)
        )
    }

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSectionCard(title: GQuotaL10n.string(isLocalMode ? .settingsSectionGeneralAppearance : .settingsSectionMenuBarDisplay, language: lang)) {
                if !isLocalMode {
                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsSparkRingSource, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Picker("", selection: Binding(
                                get: { viewModel.bundle.preferences.menuBarFocus },
                                set: { viewModel.setMenuBarFocus($0) }
                            )) {
                                ForEach(MenuBarPoolFocus.allCases) { focus in
                                    Text(focus.label(for: lang)).tag(focus)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .fixedSize()
                        }
                    }

                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsShowMenuBarPercentage, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Toggle("", isOn: Binding(
                                get: { viewModel.bundle.preferences.showMenuBarPercentage },
                                set: { viewModel.setShowMenuBarPercentage($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                    }
                }

                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsKeepInDock, language: lang))
                            .font(.system(size: 13))
                        Spacer(minLength: 12)
                        Toggle("", isOn: Binding(
                            get: { viewModel.bundle.preferences.showInDock },
                            set: { viewModel.setShowInDock($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }

                SettingsRow {
                    LaunchAtLoginSettingsRow(launchAtLogin: launchAtLogin, language: lang)
                }

                if !isLocalMode {
                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsDisplayMode, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Picker("", selection: Binding(
                                get: { viewModel.bundle.preferences.displayMode },
                                set: { viewModel.setDisplayMode($0) }
                            )) {
                                ForEach(QuotaDisplayMode.allCases) { mode in
                                    Text(mode.label(for: lang)).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 210)
                        }
                    }

                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsWidgetStyle, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Picker("", selection: Binding(
                                get: { viewModel.bundle.preferences.style },
                                set: { viewModel.setStyle($0) }
                            )) {
                                ForEach(WidgetVisualStyle.allCases) { style in
                                    Text(style.label(for: lang)).tag(style)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 210)
                        }
                    }
                }

                SettingsRow {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsTheme, language: lang))
                            .font(.system(size: 13))
                        Spacer(minLength: 12)
                        Picker("", selection: Binding(
                            get: { viewModel.bundle.preferences.theme },
                            set: { viewModel.setTheme($0) }
                        )) {
                            ForEach(ThemePreference.allCases) { theme in
                                Text(theme.label(for: lang)).tag(theme)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                    }
                }

                SettingsRow(showDivider: false) {
                    DockIconPickerRow(viewModel: viewModel, language: lang)
                }
            }

            if !isLocalMode {
                SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionAutoRefresh, language: lang)) {
                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.format(.settingsBackgroundIntervalFormat, language: lang, Int(viewModel.backgroundIntervalMinutes)))
                                .font(.system(size: 13))
                                .monospacedDigit()
                            Spacer(minLength: 12)
                            Slider(value: $viewModel.backgroundIntervalMinutes, in: 5...60, step: 5)
                                .frame(width: 180)
                        }
                    }

                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsNotifyUnexpectedReset, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Toggle("", isOn: Binding(
                                get: { viewModel.bundle.preferences.notifyOnUnexpectedReset },
                                set: { viewModel.setNotifyOnUnexpectedReset($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                    }

                    SettingsRow(showDivider: false) {
                        CloudFolderSyncSettingsRow(
                            viewModel: viewModel,
                            language: lang,
                            onRequestDisable: { showingDisableCloudSyncConfirmation = true }
                        )
                    }
                }
            }

            if updater.isSupported {
                SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionSoftwareUpdate, language: lang)) {
                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.settingsAutoCheckUpdates, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Toggle("", isOn: Binding(
                                get: { updater.automaticallyChecksForUpdates },
                                set: { updater.automaticallyChecksForUpdates = $0 }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                    }

                    SettingsRow(showDivider: false) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(GQuotaL10n.string(.settingsCurrentVersion, language: lang))
                                    .font(.system(size: 13))
                                Text(updater.currentVersionDisplay)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Spacer(minLength: 12)
                            Button(GQuotaL10n.string(.settingsCheckForUpdates, language: lang)) {
                                updater.checkForUpdates()
                            }
                            .disabled(!updater.canCheckForUpdates)
                            .fixedSize()
                        }
                    }
                }
            }
        }
    }

    private var accountTabContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSectionCard(
                title: GQuotaL10n.string(.settingsSectionGoogleAccount, language: lang)
            ) {
                SettingsRow(showDivider: viewModel.bundle.isSignedIn) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(viewModel.bundle.isSignedIn
                                ? GQuotaL10n.string(.settingsSignedInTitle, language: lang)
                                : GQuotaL10n.string(.settingsLocalModeStatusTitle, language: lang))
                                .font(.headline)
                            Text(GQuotaL10n.string(
                                viewModel.bundle.isSignedIn ? .settingsCookiesLocalOnly : .settingsLocalModeSignInPrompt,
                                language: lang
                            ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if viewModel.bundle.isSignedIn {
                            Button(GQuotaL10n.string(.popoverSignOut, language: lang), role: .destructive) {
                                onSignOut()
                            }
                            .fixedSize()
                        } else {
                            Button(GQuotaL10n.string(.uiSignInWithGoogle, language: lang)) {
                                onOpenSignIn()
                            }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()
                        }
                    }
                }

                if viewModel.bundle.isSignedIn {
                    SettingsRow(showDivider: !isLocalMode) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 12) {
                                Text(GQuotaL10n.string(.settingsSyncCloudQuotas, language: lang))
                                    .font(.system(size: 13))
                                Spacer(minLength: 12)
                                Toggle("", isOn: Binding(
                                    get: { viewModel.bundle.preferences.syncCloudQuotas },
                                    set: { viewModel.setSyncCloudQuotas($0) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                            }
                            if !viewModel.bundle.preferences.syncCloudQuotas {
                                Text(GQuotaL10n.string(.settingsCloudSyncPausedNote, language: lang))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                if !isLocalMode {
                    SettingsRow {
                        SettingsPoolStatusRow(
                            title: PoolKind.gemini.displayName,
                            endpointHint: "gemini.google.com/usage",
                            snapshot: viewModel.bundle.gemini,
                            errorDetail: viewModel.bundle.geminiErrorDetail,
                            isRefreshing: viewModel.isRefreshingGemini
                        )
                    }

                    SettingsRow(showDivider: false) {
                        SettingsPoolStatusRow(
                            title: PoolKind.antigravity.displayName,
                            endpointHint: "antigravity.google.com",
                            snapshot: viewModel.bundle.antigravity,
                            errorDetail: viewModel.bundle.antigravityErrorDetail,
                            isRefreshing: viewModel.isRefreshingAntigravity
                        )
                    }
                }
            }

            if !isLocalMode {
                SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionSubscription, language: lang)) {
                    SubscriptionPlanSettingsRows(viewModel: viewModel, language: lang)
                }
            }
        }
    }

    private var advancedTabContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionLocalTokenStats, language: lang)) {
                if !isLocalMode {
                    SettingsRow {
                        HStack(spacing: 12) {
                            Text(GQuotaL10n.string(.popoverShowLocalTokens, language: lang))
                                .font(.system(size: 13))
                            Spacer(minLength: 12)
                            Toggle("", isOn: Binding(
                                get: { viewModel.bundle.preferences.showLocalTokens },
                                set: { viewModel.setShowLocalTokens($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                    }
                }

                SettingsRow {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GQuotaL10n.string(.settingsLocalAgyDirectory, language: lang))
                                .font(.subheadline.weight(.medium))
                            Text(GQuotaL10n.string(.settingsLocalAgyDirectorySubtitle, language: lang))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if viewModel.hasAuthorizedLocalDirectory {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(AuroraPalette.statusTint(for: .accountSession))
                                    .frame(width: 6, height: 6)
                                Text(GQuotaL10n.string(.settingsAuthorizedStatus, language: lang))
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(AuroraPalette.statusTint(for: .accountSession))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(AuroraPalette.statusTint(for: .accountSession).opacity(0.14))
                            )
                        }
                        Button(GQuotaL10n.string(
                            viewModel.hasAuthorizedLocalDirectory ? .settingsReauthorizeFolder : .settingsAuthorizeFolder,
                            language: lang
                        )) {
                            viewModel.authorizeLocalGeminiDirectory()
                        }
                        .fixedSize()
                    }
                }

                SettingsRow(showDivider: false) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GQuotaL10n.format(.settingsPricingVersionFormat, language: lang, viewModel.pricingCatalogStatus.version))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            let sourceLabel = GQuotaL10n.string(
                                viewModel.pricingCatalogStatus.source == .remoteCached
                                    ? .settingsPricingSourceRemote
                                    : .settingsPricingSourceBuiltIn,
                                language: lang
                            )
                            let updatedLabel = viewModel.pricingCatalogStatus.lastUpdatedAt.map {
                                Self.pricingTimestampFormatter.string(from: $0)
                            } ?? GQuotaL10n.string(.settingsPricingNeverUpdated, language: lang)
                            Text(GQuotaL10n.format(.settingsPricingMetaFormat, language: lang, sourceLabel, updatedLabel))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Button(GQuotaL10n.string(.settingsPricingCheckUpdate, language: lang)) {
                            Task { await viewModel.refreshPricingCatalog() }
                        }
                        .fixedSize()
                        Button(GQuotaL10n.string(.settingsClearLocalHistory, language: lang), role: .destructive) {
                            showingClearHistoryConfirmation = true
                        }
                        .fixedSize()
                    }
                }
            }

            if isLocalMode {
                SettingsSectionCard(title: GQuotaL10n.string(.settingsCloudBackupTitle, language: lang)) {
                    SettingsRow(showDivider: false) {
                        CloudFolderSyncSettingsRow(
                            viewModel: viewModel,
                            language: lang,
                            showTitle: false,
                            onRequestDisable: { showingDisableCloudSyncConfirmation = true }
                        )
                    }
                }
            }

            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionDiagnostics, language: lang)) {
                SettingsRow(showDivider: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(GQuotaL10n.string(
                            isLocalMode ? .settingsLocalDiagnosticsDescription : .settingsDiagnosticsDescription,
                            language: lang
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 10) {
                            Spacer()
                            Button(GQuotaL10n.string(.settingsExportDiagnosticsBundle, language: lang)) {
                                exportDiagnosticsBundle()
                            }
                            .fixedSize()

                            Button(copiedDiagnostics
                                ? GQuotaL10n.string(.settingsCopied, language: lang)
                                : GQuotaL10n.string(.settingsCopyRedactedStructure, language: lang)) {
                                let report = viewModel.buildRedactedDiagnosticReport()
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(report, forType: .string)
                                copiedDiagnostics = true
                            }
                            .fixedSize()
                        }
                    }
                }
            }
        }
        .alert(GQuotaL10n.string(.settingsClearLocalHistoryConfirmTitle, language: lang), isPresented: $showingClearHistoryConfirmation) {
            Button(GQuotaL10n.string(.settingsClearLocalHistoryConfirmButton, language: lang), role: .destructive) {
                viewModel.clearLocalUsageHistory()
            }
            Button(GQuotaL10n.string(.settingsCancel, language: lang), role: .cancel) {}
        } message: {
            Text(GQuotaL10n.string(.settingsClearLocalHistoryConfirmBody, language: lang))
        }
    }

    private func exportDiagnosticsBundle() {
        guard let data = viewModel.buildRedactedDiagnosticsJSONData() else { return }
        presentDiagnosticsSavePanel(data: data)
    }

    private static let pricingTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()
}

@MainActor
private func presentDiagnosticsSavePanel(data: Data) {
    NSApp.activate(ignoringOtherApps: true)
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "gquota-redacted-diagnostics.json"
    panel.canCreateDirectories = true

    let writeData: (URL) -> Void = { url in
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    if let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }) {
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            writeData(url)
        }
    } else if panel.runModal() == .OK, let url = panel.url {
        writeData(url)
    }
}

private struct DockIconPickerRow: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    let language: AppLanguage
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.settingsLayoutMetrics) private var metrics
    @State private var hoveredStyle: DockIconStyle?

    private var selectedStyle: DockIconStyle {
        viewModel.bundle.preferences.dockIconStyle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.sectionItemSpacing) {
            HStack(spacing: 12) {
                Text(GQuotaL10n.string(.settingsDockIcon, language: language))
                    .font(.system(size: metrics.rowLabelFontSize))
                Spacer(minLength: 12)
                Text(selectedStyle.label(for: language))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ForEach(DockIconStyle.allCases) { style in
                    let isSelected = style == selectedStyle
                    let isHovered = hoveredStyle == style
                    Button {
                        viewModel.setDockIconStyle(style)
                    } label: {
                        VStack(spacing: 3) {
                            Image(style.assetName)
                                .resizable()
                                .interpolation(.high)
                                .antialiased(true)
                                .aspectRatio(1, contentMode: .fit)
                                .frame(width: metrics.dockIconSize, height: metrics.dockIconSize)
                                .padding(3)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(
                                            isSelected
                                                ? Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.14)
                                                : (isHovered
                                                    ? Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                                    : Color.clear)
                                        )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? Color.accentColor : Color.clear,
                                            lineWidth: 2
                                        )
                                )

                            Text(style.label(for: language))
                                .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(style.label(for: language))
                    .accessibilityLabel(style.label(for: language))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .onHover { hovering in
                        hoveredStyle = hovering ? style : (hoveredStyle == style ? nil : hoveredStyle)
                    }
                }
            }
        }
    }
}

private struct LaunchAtLoginSettingsRow: View {
    @ObservedObject var launchAtLogin: LaunchAtLoginController
    let language: AppLanguage
    @Environment(\.settingsLayoutMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(GQuotaL10n.string(.settingsLaunchAtLogin, language: language))
                    .font(.system(size: metrics.rowLabelFontSize))
                Spacer(minLength: 12)
                Toggle("", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            if launchAtLogin.status == .requiresApproval {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DashboardPalette.costAmber)
                    Text(GQuotaL10n.string(.settingsLaunchAtLoginRequiresApproval, language: language))
                        .font(.caption)
                        .foregroundStyle(DashboardPalette.costAmber)
                    Spacer(minLength: 8)
                    Button(GQuotaL10n.string(.settingsLaunchAtLoginOpenSettings, language: language)) {
                        launchAtLogin.openSystemSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if let error = launchAtLogin.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            launchAtLogin.refreshStatus()
        }
    }
}

private struct SettingsPoolStatusRow: View {
    let title: String
    let endpointHint: String
    let snapshot: QuotaSnapshot
    let errorDetail: String?
    var isRefreshing: Bool = false

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @Environment(\.settingsLayoutMetrics) private var metrics

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    private var isInitialSyncing: Bool {
        isRefreshing && snapshot.dataSource == .authRequired
    }

    var body: some View {
        let friendlyError = QuotaErrorFormatter.friendlyMessage(from: errorDetail, language: lang)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: metrics.rowLabelFontSize, weight: .medium))
                Text(friendlyError ?? endpointHint)
                    .font(.caption)
                    .foregroundStyle(friendlyError != nil ? (snapshot.dataSource == .stale ? .orange : .red) : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isInitialSyncing {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(GQuotaL10n.string(.popoverStatusUpdating, language: lang))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.accentColor(for: .gemini))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(AuroraPalette.accentColor(for: .gemini).opacity(0.14))
                )
            } else {
                StatusDotPill(source: snapshot.dataSource, compact: false)
            }
        }
    }
}

private struct SettingsLayoutMetrics: Sendable {
    let cardSpacing: CGFloat
    let rightColumnCardSpacing: CGFloat
    let outerVerticalPadding: CGFloat
    let cardTitleTop: CGFloat
    let cardTitleBottom: CGFloat
    let rowVerticalPadding: CGFloat
    let dockIconSize: CGFloat
    let sectionItemSpacing: CGFloat
    let cardTitleFontSize: CGFloat
    let rowLabelFontSize: CGFloat

    static let standard = SettingsLayoutMetrics(
        cardSpacing: 16,
        rightColumnCardSpacing: 16,
        outerVerticalPadding: 18,
        cardTitleTop: 13,
        cardTitleBottom: 7.5,
        rowVerticalPadding: 9.5,
        dockIconSize: 44,
        sectionItemSpacing: 10,
        cardTitleFontSize: 14,
        rowLabelFontSize: 13
    )

    private static func lerp(_ start: CGFloat, _ end: CGFloat, t: CGFloat) -> CGFloat {
        start + (end - start) * t
    }

    private static func clampedProgress(for value: CGFloat, from minValue: CGFloat, to maxValue: CGFloat) -> CGFloat {
        guard maxValue > minValue else { return 0 }
        return min(max((value - minValue) / (maxValue - minValue), 0), 1)
    }

    static func forViewportHeight(_ height: CGFloat, isLocalMode: Bool = true) -> SettingsLayoutMetrics {
        if !isLocalMode {
            if height <= 738 {
                let t = clampedProgress(for: height, from: 630, to: 738)
                return SettingsLayoutMetrics(
                    cardSpacing: lerp(9.0, 11.5, t: t),
                    rightColumnCardSpacing: lerp(10.0, 15.5, t: t),
                    outerVerticalPadding: lerp(9.0, 11.5, t: t),
                    cardTitleTop: lerp(8.5, 10.8, t: t),
                    cardTitleBottom: lerp(4.2, 5.4, t: t),
                    rowVerticalPadding: lerp(5.0, 6.7, t: t),
                    dockIconSize: lerp(34, 38, t: t),
                    sectionItemSpacing: lerp(5.8, 7.0, t: t),
                    cardTitleFontSize: lerp(13.5, 14.0, t: t),
                    rowLabelFontSize: lerp(13.0, 13.5, t: t)
                )
            } else {
                let t = clampedProgress(for: height, from: 738, to: 860)
                return SettingsLayoutMetrics(
                    cardSpacing: lerp(11.5, 15.5, t: t),
                    rightColumnCardSpacing: lerp(15.5, 19.5, t: t),
                    outerVerticalPadding: lerp(11.5, 17.5, t: t),
                    cardTitleTop: lerp(10.8, 13.2, t: t),
                    cardTitleBottom: lerp(5.4, 7.2, t: t),
                    rowVerticalPadding: lerp(6.7, 9.2, t: t),
                    dockIconSize: lerp(38, 44, t: t),
                    sectionItemSpacing: lerp(7.0, 9.8, t: t),
                    cardTitleFontSize: 14.0,
                    rowLabelFontSize: 13.5
                )
            }
        }
        let t = clampedProgress(for: height, from: 640, to: 780)
        return SettingsLayoutMetrics(
            cardSpacing: lerp(11, 16, t: t),
            rightColumnCardSpacing: lerp(11, 16, t: t),
            outerVerticalPadding: lerp(10, 18, t: t),
            cardTitleTop: lerp(10, 13, t: t),
            cardTitleBottom: lerp(5, 7.5, t: t),
            rowVerticalPadding: lerp(6.5, 9.5, t: t),
            dockIconSize: lerp(36, 44, t: t),
            sectionItemSpacing: lerp(6, 10, t: t),
            cardTitleFontSize: 14.0,
            rowLabelFontSize: lerp(13.0, 13.5, t: t)
        )
    }
}

private struct SettingsLayoutMetricsKey: EnvironmentKey {
    static let defaultValue: SettingsLayoutMetrics = .standard
}

private extension EnvironmentValues {
    var settingsLayoutMetrics: SettingsLayoutMetrics {
        get { self[SettingsLayoutMetricsKey.self] }
        set { self[SettingsLayoutMetricsKey.self] = newValue }
    }
}

private struct SettingsBentoCard<Content: View>: View {
    let title: String
    let badge: String?
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.settingsLayoutMetrics) private var metrics

    init(title: String, badge: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.badge = badge
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: metrics.cardTitleFontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: colorScheme))
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(DashboardPalette.geminiIndigo.opacity(colorScheme == .dark ? 0.22 : 0.12))
                        )
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, metrics.cardTitleTop)
            .padding(.bottom, metrics.cardTitleBottom)

            Divider()
                .overlay(AuroraPalette.dividerColor(for: colorScheme))
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                content()
            }
            .padding(.vertical, 3)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AuroraPalette.cardFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AuroraPalette.cardBorder(for: colorScheme), lineWidth: 1)
        )
    }
}

private struct SettingsSectionCard<Content: View>: View {
    let title: String
    let badge: String?
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    init(title: String, badge: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.badge = badge
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.88))
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(DashboardPalette.geminiIndigo)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(DashboardPalette.geminiIndigo.opacity(colorScheme == .dark ? 0.22 : 0.12))
                        )
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color.white.opacity(0.055)
                            : Color.white.opacity(0.78)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08),
                        lineWidth: 0.75
                    )
            )
        }
    }
}

private struct SubscriptionPlanSettingsRows: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    let language: AppLanguage
    @Environment(\.settingsLayoutMetrics) private var metrics

    var body: some View {
        let prefs = viewModel.bundle.preferences
        let isCustom = prefs.subscriptionPlan == .custom

        SettingsRow(showDivider: isCustom) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text(GQuotaL10n.string(.settingsCurrentPlan, language: language))
                        .font(.system(size: metrics.rowLabelFontSize))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if prefs.subscriptionPlanSource == .automatic {
                        if prefs.detectedSubscriptionPlan != nil {
                            Text(GQuotaL10n.string(.settingsPlanAutoDetectedBadge, language: language))
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.statusTint(for: .accountSession))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(AuroraPalette.statusTint(for: .accountSession).opacity(0.14))
                                )
                        }
                    } else {
                        Button(GQuotaL10n.string(.settingsPlanUseAutoDetect, language: language)) {
                            viewModel.enableAutomaticSubscriptionPlanDetection()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(AuroraPalette.accentColor(for: .gemini))
                    }
                }
                Spacer(minLength: 8)
                Picker("", selection: Binding(
                    get: { viewModel.bundle.preferences.subscriptionPlan },
                    set: { viewModel.setSubscriptionPlan($0) }
                )) {
                    ForEach(SubscriptionPlanPreset.allCases) { preset in
                        Text(preset.label(for: language)).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }

        if isCustom {
            SettingsRow(showDivider: false) {
                HStack(spacing: 12) {
                    Text(GQuotaL10n.string(.settingsCustomMonthlyFee, language: language))
                        .font(.system(size: metrics.rowLabelFontSize))
                    Spacer(minLength: 12)
                    Text("US$")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    TextField(
                        "19.99",
                        value: Binding(
                            get: { viewModel.bundle.preferences.subscriptionMonthlyFeeUSD },
                            set: { viewModel.setSubscriptionMonthlyFeeUSD($0) }
                        ),
                        format: .number.precision(.fractionLength(0...2))
                    )
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 84)
                }
            }
        }
    }
}

private struct CloudFolderSyncSettingsRow: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    let language: AppLanguage
    var showTitle: Bool = true
    var onRequestDisable: () -> Void
    @Environment(\.settingsLayoutMetrics) private var metrics

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.sectionItemSpacing) {
            if viewModel.isCloudFolderSyncEnabled {
                let statusTint = viewModel.cloudSyncErrorMessage == nil
                    ? AuroraPalette.statusTint(for: .accountSession)
                    : DashboardPalette.costAmber

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        if showTitle {
                            Text(GQuotaL10n.string(.settingsCloudBackupTitle, language: language))
                                .font(.system(size: metrics.rowLabelFontSize, weight: .medium))
                        }

                        Group {
                            if let error = viewModel.cloudSyncErrorMessage, !error.isEmpty {
                                Text(GQuotaL10n.format(.settingsCloudBackupFailedFormat, language: language, error))
                                    .foregroundStyle(DashboardPalette.costAmber)
                            } else if let syncedAt = viewModel.cloudSyncLastSyncedAt {
                                Text(GQuotaL10n.format(
                                    .settingsCloudBackupSyncedFormat,
                                    language: language,
                                    Self.timestampFormatter.string(from: syncedAt)
                                ))
                                .foregroundStyle(.secondary)
                            } else {
                                Text(GQuotaL10n.string(.settingsCloudBackupNotSynced, language: language))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusTint)
                            .frame(width: 6, height: 6)
                        Text(viewModel.cloudSyncFolderDisplayPath ?? "—")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(statusTint)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(statusTint.opacity(0.14))
                    )
                }

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(GQuotaL10n.string(.settingsCloudBackupSyncNow, language: language)) {
                        viewModel.syncCloudFolderNow()
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isSyncingCloudFolder)
                    .fixedSize()

                    Button(GQuotaL10n.string(.settingsCloudBackupTurnOff, language: language), role: .destructive) {
                        onRequestDisable()
                    }
                    .buttonStyle(.bordered)
                    .fixedSize()
                }
            } else {
                if showTitle {
                    Text(GQuotaL10n.string(.settingsCloudBackupTitle, language: language))
                        .font(.system(size: metrics.rowLabelFontSize, weight: .medium))
                }

                Text(GQuotaL10n.string(.settingsCloudBackupDescription, language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(GQuotaL10n.string(.settingsCloudBackupProviderICloud, language: language)) {
                        viewModel.chooseCloudSyncFolder(provider: .iCloudDrive)
                    }
                    .fixedSize()

                    Button(GQuotaL10n.string(.settingsCloudBackupProviderGoogleDrive, language: language)) {
                        viewModel.chooseCloudSyncFolder(provider: .googleDrive)
                    }
                    .fixedSize()

                    Button(GQuotaL10n.string(.settingsCloudBackupProviderOther, language: language)) {
                        viewModel.chooseCloudSyncFolder(provider: .custom)
                    }
                    .fixedSize()
                }
            }
        }
    }
}

private struct SettingsRow<Content: View>: View {
    let showDivider: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.settingsLayoutMetrics) private var metrics

    init(showDivider: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.showDivider = showDivider
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            content()
                .padding(.horizontal, 16)
                .padding(.vertical, metrics.rowVerticalPadding)
            if showDivider {
                Divider()
                    .padding(.horizontal, 16)
            }
        }
    }
}
