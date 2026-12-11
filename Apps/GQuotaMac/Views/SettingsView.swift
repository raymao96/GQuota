import SwiftUI
import AppKit
import GQuotaCore
import GQuotaUI

struct SettingsView: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale
    @State private var copiedDiagnostics = false

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    var body: some View {
        Form {
            Section(GQuotaL10n.string(.settingsSectionGoogleAccount, language: lang)) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.bundle.isSignedIn
                            ? GQuotaL10n.string(.settingsSignedInTitle, language: lang)
                            : GQuotaL10n.string(.settingsNotSignedInTitle, language: lang))
                            .font(.headline)
                        Text(GQuotaL10n.string(.settingsCookiesLocalOnly, language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if viewModel.bundle.isSignedIn {
                        Button(GQuotaL10n.string(.popoverSignOut, language: lang), role: .destructive) {
                            onSignOut()
                        }
                    } else {
                        Button(GQuotaL10n.string(.uiSignInWithGoogle, language: lang)) {
                            onOpenSignIn()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                poolStatusRow(
                    title: PoolKind.gemini.displayName,
                    endpointHint: "gemini.google.com/usage",
                    snapshot: viewModel.bundle.gemini,
                    errorDetail: viewModel.bundle.geminiErrorDetail
                )

                poolStatusRow(
                    title: PoolKind.antigravity.displayName,
                    endpointHint: "antigravity.google.com",
                    snapshot: viewModel.bundle.antigravity,
                    errorDetail: viewModel.bundle.antigravityErrorDetail
                )
            }

            Section(GQuotaL10n.string(.settingsSectionMenuBarDisplay, language: lang)) {
                Picker(GQuotaL10n.string(.settingsSparkRingSource, language: lang), selection: Binding(
                    get: { viewModel.bundle.preferences.menuBarFocus },
                    set: { viewModel.setMenuBarFocus($0) }
                )) {
                    ForEach(MenuBarPoolFocus.allCases) { focus in
                        Text(focus.label(for: lang)).tag(focus)
                    }
                }

                Toggle(GQuotaL10n.string(.settingsShowMenuBarPercentage, language: lang), isOn: Binding(
                    get: { viewModel.bundle.preferences.showMenuBarPercentage },
                    set: { viewModel.setShowMenuBarPercentage($0) }
                ))

                Picker(GQuotaL10n.string(.settingsDisplayMode, language: lang), selection: Binding(
                    get: { viewModel.bundle.preferences.displayMode },
                    set: { viewModel.setDisplayMode($0) }
                )) {
                    ForEach(QuotaDisplayMode.allCases) { mode in
                        Text(mode.label(for: lang)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker(GQuotaL10n.string(.settingsWidgetStyle, language: lang), selection: Binding(
                    get: { viewModel.bundle.preferences.style },
                    set: { viewModel.setStyle($0) }
                )) {
                    ForEach(WidgetVisualStyle.allCases) { style in
                        Text(style.label(for: lang)).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker(GQuotaL10n.string(.settingsTheme, language: lang), selection: Binding(
                    get: { viewModel.bundle.preferences.theme },
                    set: { viewModel.setTheme($0) }
                )) {
                    ForEach(ThemePreference.allCases) { theme in
                        Text(theme.label(for: lang)).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(GQuotaL10n.string(.settingsSectionAutoRefresh, language: lang)) {
                HStack {
                    Text(GQuotaL10n.format(.settingsBackgroundIntervalFormat, language: lang, Int(viewModel.backgroundIntervalMinutes)))
                    Spacer()
                    Slider(value: $viewModel.backgroundIntervalMinutes, in: 5...60, step: 5)
                        .frame(width: 180)
                }
            }

            Section(GQuotaL10n.string(.settingsSectionLocalTokenStats, language: lang)) {
                Toggle(GQuotaL10n.string(.popoverShowLocalTokens, language: lang), isOn: Binding(
                    get: { viewModel.bundle.preferences.showLocalTokens },
                    set: { viewModel.setShowLocalTokens($0) }
                ))

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GQuotaL10n.string(.settingsLocalAgyDirectory, language: lang))
                            .font(.subheadline.weight(.medium))
                        Text(GQuotaL10n.string(.settingsLocalAgyDirectorySubtitle, language: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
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
                }
            }

            Section(GQuotaL10n.string(.settingsSectionDiagnostics, language: lang)) {
                HStack {
                    Text(GQuotaL10n.string(.settingsDiagnosticsDescription, language: lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(copiedDiagnostics
                        ? GQuotaL10n.string(.settingsCopied, language: lang)
                        : GQuotaL10n.string(.settingsCopyRedactedStructure, language: lang)) {
                        let report = viewModel.buildRedactedDiagnosticReport()
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report, forType: .string)
                        copiedDiagnostics = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 600)
        .background(PopoverDockedWindowPositioner())
    }

    @ViewBuilder
    private func poolStatusRow(
        title: String,
        endpointHint: String,
        snapshot: QuotaSnapshot,
        errorDetail: String?
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(errorDetail?.isEmpty == false ? errorDetail! : endpointHint)
                    .font(.caption)
                    .foregroundStyle(errorDetail?.isEmpty == false ? .red : .secondary)
                    .lineLimit(2)
            }
            Spacer()
            StatusDotPill(source: snapshot.dataSource, compact: false)
        }
    }
}
