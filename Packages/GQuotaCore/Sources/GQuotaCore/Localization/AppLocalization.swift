import Foundation

/// Supported UI languages for GQuota (`en`, `zh-Hant`, `zh-Hans`).
/// Non-Chinese system languages always fall back to `.en`.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case en
    case zhHant = "zh-Hant"
    case zhHans = "zh-Hans"

    public var id: String { rawValue }

    public var lprojName: String { rawValue }

    public var locale: Locale {
        Locale(identifier: rawValue)
    }

    /// Resolves the active UI language from `Locale.preferredLanguages`.
    public static var current: AppLanguage {
        resolve(preferredLanguages: Locale.preferredLanguages)
    }

    /// Resolves `AppLanguage` from an ordered list of preferred BCP-47 language identifiers.
    /// - `zh-Hant`, `zh-TW`, `zh-HK`, `zh-MO` (and `yue-Hant` / `yue-HK`) -> `.zhHant`
    /// - `zh-Hans`, `zh-CN`, `zh-SG` -> `.zhHans`
    /// - `en` and all other languages (`ja`, `ko`, `fr`, ...) -> `.en`
    public static func resolve(preferredLanguages: [String]) -> AppLanguage {
        guard let primary = preferredLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              !primary.isEmpty else {
            return .en
        }
        return resolve(identifier: primary)
    }

    public static func resolve(locale: Locale) -> AppLanguage {
        resolve(identifier: locale.identifier)
    }

    public static func resolve(identifier: String) -> AppLanguage {
        let normalized = identifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        guard !normalized.isEmpty else { return .en }

        let parts = normalized.split(separator: "-").map(String.init)
        guard let languageCode = parts.first else { return .en }

        guard languageCode == "zh" || languageCode == "yue" else {
            return .en
        }

        if parts.contains("hant") {
            return .zhHant
        }
        if parts.contains("hans") {
            return .zhHans
        }

        if parts.contains(where: { $0 == "tw" || $0 == "hk" || $0 == "mo" }) {
            return .zhHant
        }
        if parts.contains(where: { $0 == "cn" || $0 == "sg" }) {
            return .zhHans
        }

        return languageCode == "yue" ? .zhHant : .zhHans
    }
}

/// Keys backed by `{en,zh-Hant,zh-Hans}.lproj/Localizable.strings` in `GQuotaCore`.
public enum GQuotaLocalizationKey: String, CaseIterable, Sendable {
    // Enums / DisplayMode
    case displayModeRemaining = "display_mode.remaining"
    case displayModeUsed = "display_mode.used"
    case styleBars = "style.bars"
    case styleRings = "style.rings"
    case themeSystem = "theme.system"
    case themeLight = "theme.light"
    case themeDark = "theme.dark"
    case focusGeminiFiveHour = "focus.gemini_five_hour"
    case focusGeminiWeekly = "focus.gemini_weekly"
    case focusAntigravityFiveHour = "focus.antigravity_five_hour"
    case focusAntigravityWeekly = "focus.antigravity_weekly"

    // SnapshotDataSource
    case sourceAccountSession = "source.account_session"
    case sourceLocalCache = "source.local_cache"
    case sourceAuthRequired = "source.auth_required"
    case sourceParseError = "source.parse_error"
    case sourceStale = "source.stale"

    // Time & Formatters
    case timeResetting = "time.resetting"
    case timeLessThanOneMinute = "time.less_than_one_minute"
    case timeDaysHoursFormat = "time.days_hours_format"
    case timeHoursMinutesFormat = "time.hours_minutes_format"
    case timeMinutesFormat = "time.minutes_format"
    case timeSecondsShortFormat = "time.seconds_short_format"

    // Shared / GQuotaUI
    case label5H = "ui.label.5h"
    case labelWeek = "ui.label.week"
    case labelResetPrefix = "ui.label.reset_prefix"
    case ringTooltipFormat = "ui.ring.tooltip_format"
    case uiSignInNeeded = "ui.sign_in_needed"
    case uiSignInWithGoogle = "ui.sign_in_with_google"
    case uiSignInGeminiRequired = "ui.sign_in_gemini_required"
    case uiSignInAntigravityRequired = "ui.sign_in_antigravity_required"
    case uiLocalTokensHeading = "ui.local_tokens_heading"
    case uiLocalTokensTodayWeekFormat = "ui.local_tokens.today_week_format"
    case uiLocalTokensCardLineFormat = "ui.local_tokens.card_line_format"
    case uiLocalTokensCompactAgyFormat = "ui.local_tokens.compact_agy_format"
    case uiQuotaSubtitle = "ui.quota_subtitle"
    case uiGoogleSignInRequiredForLiveQuota = "ui.google_sign_in_required_live"
    case uiQuotaUnavailableShort = "ui.quota_unavailable_short"
    case uiQuotaUnavailableDetail = "ui.quota_unavailable_detail"
    case uiUpdatingData = "ui.updating_data"
    case uiWidgetPlaceholderSubtitle = "ui.widget_placeholder_subtitle"

    // Menu Bar Popover
    case popoverManualRefreshHelp = "popover.manual_refresh_help"
    case popoverSignOut = "popover.sign_out"
    case popoverSignIn = "popover.sign_in"
    case popoverAuthorize = "popover.authorize"
    case popoverStyleLabel = "popover.style_label"
    case popoverThemeLabel = "popover.theme_label"
    case popoverModeLabel = "popover.mode_label"
    case popoverShowLocalTokens = "popover.show_local_tokens"
    case popoverSettings = "popover.settings"
    case popoverStatusSignInNeeded = "popover.status.sign_in_needed"
    case popoverStatusSessionExpired = "popover.status.session_expired"
    case popoverStatusUpdating = "popover.status.updating"
    case popoverStatusActive = "popover.status.active"
    case popoverUnauthTitle = "popover.unauth.title"
    case popoverUnauthBody = "popover.unauth.body"
    case accessibilityOn = "accessibility.on"
    case accessibilityOff = "accessibility.off"

    // Settings
    case settingsWindowTitle = "settings.window_title"
    case settingsTabGeneral = "settings.tab.general"
    case settingsTabAccount = "settings.tab.account"
    case settingsTabAdvanced = "settings.tab.advanced"
    case settingsSectionGoogleAccount = "settings.section.google_account"
    case settingsSignedInTitle = "settings.signed_in_title"
    case settingsNotSignedInTitle = "settings.not_signed_in_title"
    case settingsCookiesLocalOnly = "settings.cookies_local_only"
    case settingsSectionMenuBarDisplay = "settings.section.menu_bar_display"
    case settingsSparkRingSource = "settings.spark_ring_source"
    case settingsShowMenuBarPercentage = "settings.show_menu_bar_percentage"
    case settingsDisplayMode = "settings.display_mode"
    case settingsWidgetStyle = "settings.widget_style"
    case settingsTheme = "settings.theme"
    case settingsSectionAutoRefresh = "settings.section.auto_refresh"
    case settingsBackgroundIntervalFormat = "settings.background_interval_format"
    case settingsSectionSoftwareUpdate = "settings.section.software_update"
    case settingsCurrentVersion = "settings.current_version"
    case settingsAutoCheckUpdates = "settings.auto_check_updates"
    case settingsCheckForUpdates = "settings.check_for_updates"
    case settingsSectionLocalTokenStats = "settings.section.local_token_stats"
    case settingsLocalAgyDirectory = "settings.local_agy_directory"
    case settingsLocalAgyDirectorySubtitle = "settings.local_agy_directory_subtitle"
    case settingsAuthorizedStatus = "settings.authorized_status"
    case settingsAuthorizeFolder = "settings.authorize_folder"
    case settingsReauthorizeFolder = "settings.reauthorize_folder"
    case settingsSectionDiagnostics = "settings.section.diagnostics"
    case settingsDiagnosticsDescription = "settings.diagnostics_description"
    case settingsCopied = "settings.copied"
    case settingsCopyRedactedStructure = "settings.copy_redacted_structure"

    // Google Sign-In Window
    case signInWindowTitle = "signin.window_title"
    case signInHeaderTitle = "signin.header_title"
    case signInReload = "signin.reload"
    case signInCompleteTitle = "signin.complete_title"
    case signInCompleteSubtitle = "signin.complete_subtitle"

    // ViewModel & Adapters Status Messages
    case accountLocalSessionLabel = "status.account_local_session"
    case statusSignedOut = "status.signed_out"
    case statusCooldownWaitFormat = "status.cooldown_wait_format"
    case statusRateLimited = "status.rate_limited"
    case statusSessionExpired = "status.session_expired"
    case statusGeminiFormatChanged = "status.gemini_format_changed"
    case openPanelTitle = "open_panel.title"
    case openPanelMessage = "open_panel.message"
    case statusBookmarkSaveFailedFormat = "status.bookmark_save_failed_format"
    case statusAgySandboxNotGranted = "status.agy_sandbox_not_granted"
    case statusAgyUnavailable = "status.agy_unavailable"
    case statusAgyCreditsOnlyNote = "status.agy_credits_only_note"
    case statusAgyLaunchOrAuthorize = "status.agy_launch_or_authorize"

    // Widget
    case widgetDisplayName = "widget.display_name"
    case widgetDescription = "widget.description"
}

/// Thread-safe, bundle-backed localization resolver that works identically across `swift test` and `xcodebuild`.
public enum GQuotaL10n {
    private static let tables: [AppLanguage: [String: String]] = {
        var result: [AppLanguage: [String: String]] = [:]
        for language in AppLanguage.allCases {
            result[language] = loadStringsTable(for: language)
        }
        return result
    }()

    public static func hasLoadedStringsFile(for language: AppLanguage) -> Bool {
        !(tables[language]?.isEmpty ?? true)
    }

    public static func string(_ key: GQuotaLocalizationKey, language: AppLanguage = AppLanguage.current) -> String {
        if let value = tables[language]?[key.rawValue] {
            return value
        }
        if language != .en, let fallback = tables[.en]?[key.rawValue] {
            return fallback
        }
        return key.rawValue
    }

    public static func format(
        _ key: GQuotaLocalizationKey,
        language: AppLanguage = AppLanguage.current,
        _ arguments: CVarArg...
    ) -> String {
        let template = string(key, language: language)
        return String(format: template, locale: language.locale, arguments: arguments)
    }

    private static func loadStringsTable(for language: AppLanguage) -> [String: String] {
        let candidates: [Bundle] = [Bundle.module, Bundle.main]
        for bundle in candidates {
            if let url = bundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: "\(language.lprojName).lproj"),
               let dict = NSDictionary(contentsOf: url) as? [String: String] {
                return dict
            }
            if let lprojPath = bundle.path(forResource: language.lprojName, ofType: "lproj"),
               let lprojBundle = Bundle(path: lprojPath),
               let url = lprojBundle.url(forResource: "Localizable", withExtension: "strings"),
               let dict = NSDictionary(contentsOf: url) as? [String: String] {
                return dict
            }
        }
        return [:]
    }
}
