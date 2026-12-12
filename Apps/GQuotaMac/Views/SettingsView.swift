import SwiftUI
import AppKit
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

struct SettingsView: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    @ObservedObject var updater: AppUpdaterController
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @State private var selectedTab: SettingsTab
    @State private var copiedDiagnostics = false

    init(
        viewModel: QuotaAppViewModel,
        updater: AppUpdaterController,
        initialTab: SettingsTab = .general,
        onOpenSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.updater = updater
        self.onOpenSignIn = onOpenSignIn
        self.onSignOut = onSignOut
        self._selectedTab = State(initialValue: initialTab)
    }

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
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
        .background(PopoverDockedWindowPositioner())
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
            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionMenuBarDisplay, language: lang)) {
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

                SettingsRow(showDivider: false) {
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
            }

            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionAutoRefresh, language: lang)) {
                SettingsRow(showDivider: false) {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.format(.settingsBackgroundIntervalFormat, language: lang, Int(viewModel.backgroundIntervalMinutes)))
                            .font(.system(size: 13))
                            .monospacedDigit()
                        Spacer(minLength: 12)
                        Slider(value: $viewModel.backgroundIntervalMinutes, in: 5...60, step: 5)
                            .frame(width: 180)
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
            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionGoogleAccount, language: lang)) {
                SettingsRow {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(viewModel.bundle.isSignedIn
                                ? GQuotaL10n.string(.settingsSignedInTitle, language: lang)
                                : GQuotaL10n.string(.settingsNotSignedInTitle, language: lang))
                                .font(.headline)
                            Text(GQuotaL10n.string(.settingsCookiesLocalOnly, language: lang))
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

                SettingsRow {
                    poolStatusRow(
                        title: PoolKind.gemini.displayName,
                        endpointHint: "gemini.google.com/usage",
                        snapshot: viewModel.bundle.gemini,
                        errorDetail: viewModel.bundle.geminiErrorDetail
                    )
                }

                SettingsRow(showDivider: false) {
                    poolStatusRow(
                        title: PoolKind.antigravity.displayName,
                        endpointHint: "antigravity.google.com",
                        snapshot: viewModel.bundle.antigravity,
                        errorDetail: viewModel.bundle.antigravityErrorDetail
                    )
                }
            }
        }
    }

    private var advancedTabContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionLocalTokenStats, language: lang)) {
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

                SettingsRow(showDivider: false) {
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
            }

            SettingsSectionCard(title: GQuotaL10n.string(.settingsSectionDiagnostics, language: lang)) {
                SettingsRow(showDivider: false) {
                    HStack(spacing: 12) {
                        Text(GQuotaL10n.string(.settingsDiagnosticsDescription, language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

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

    @ViewBuilder
    private func poolStatusRow(
        title: String,
        endpointHint: String,
        snapshot: QuotaSnapshot,
        errorDetail: String?
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(errorDetail?.isEmpty == false ? errorDetail! : endpointHint)
                    .font(.caption)
                    .foregroundStyle(errorDetail?.isEmpty == false ? .red : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusDotPill(source: snapshot.dataSource, compact: false)
        }
    }
}

private struct SettingsSectionCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.88))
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

private struct SettingsRow<Content: View>: View {
    let showDivider: Bool
    @ViewBuilder let content: () -> Content

    init(showDivider: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.showDivider = showDivider
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            if showDivider {
                Divider()
                    .padding(.horizontal, 14)
            }
        }
    }
}
