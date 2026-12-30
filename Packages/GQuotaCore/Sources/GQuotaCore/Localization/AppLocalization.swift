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
    case uiOfflineLastSyncedFormat = "ui.offline_last_synced_format"
    case uiLastSyncedFormat = "ui.last_synced_format"
    case uiRetry = "ui.retry"
    case uiOfflineBannerTitle = "ui.offline_banner_title"
    case uiOfflineBannerDefaultBody = "ui.offline_banner_default_body"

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
    case popoverStatusLocalOnly = "popover.status.local_only"
    case popoverStatusOffline = "popover.status.offline"
    case popoverUnauthTitle = "popover.unauth.title"
    case popoverUnauthBody = "popover.unauth.body"
    case popoverLocalSummaryTitle = "popover.local_summary.title"
    case popoverLocalToday = "popover.local_summary.today"
    case popoverLocalWeek = "popover.local_summary.week"
    case popoverLocal30DCost = "popover.local_summary.cost_30d"
    case popoverLocalCacheHit = "popover.local_summary.cache_hit"
    case popoverOpenFullDashboard = "popover.local_summary.open_dashboard"
    case popoverSignInForCloud = "popover.local_summary.sign_in_cloud"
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
    case settingsKeepInDock = "settings.keep_in_dock"
    case settingsDockIcon = "settings.dock_icon"
    case dockIconClassic = "dock_icon.classic"
    case dockIconSunsetFlat = "dock_icon.sunset_flat"
    case dockIconSapphireGlass = "dock_icon.sapphire_glass"
    case dockIconSunsetGlass = "dock_icon.sunset_glass"
    case dockIconCeramicMono = "dock_icon.ceramic_mono"
    case dockIconAuroraRing = "dock_icon.aurora_ring"
    case dockIconRetroTerminal = "dock_icon.retro_terminal"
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

    // Dashboard Navigation & Toolbar
    case popoverOpenDashboard = "popover.open_dashboard"
    case menuAboutGQuota = "menu.about_gquota"
    case dashboardWindowTitle = "dashboard.window_title"
    case dashboardGroupOverview = "dashboard.group.overview"
    case dashboardGroupAnalysis = "dashboard.group.analysis"
    case dashboardNavOverview = "dashboard.nav.overview"
    case dashboardNavQuotasResets = "dashboard.nav.quotas_resets"
    case dashboardNavSessions = "dashboard.nav.sessions"
    case dashboardNavModels = "dashboard.nav.models"
    case dashboardNavProjects = "dashboard.nav.projects"
    case dashboardNavDaily = "dashboard.nav.daily"
    case dashboardNavMonthly = "dashboard.nav.monthly"
    case dashboardNavSettings = "dashboard.nav.settings"
    case dashboardStatusConnected = "dashboard.status.connected"
    case dashboardStatusDisconnected = "dashboard.status.disconnected"
    case dashboardStatusSignedInOffline = "dashboard.status.signed_in_offline"
    case dashboardRange7D = "dashboard.range.7d"
    case dashboardRange30D = "dashboard.range.30d"
    case dashboardRange90D = "dashboard.range.90d"
    case dashboardSyncDaysFormat = "dashboard.sync.days_format"
    case dashboardSyncNotScanned = "dashboard.sync.not_scanned"
    case dashboardRescanHelp = "dashboard.toolbar.rescan_help"
    case dashboardExportHelp = "dashboard.toolbar.export_help"
    case dashboardExportJSON = "dashboard.export.json"
    case dashboardExportCSV = "dashboard.export.csv"
    case dashboardExportScreenshot = "dashboard.export.screenshot"

    // Dashboard Overview Bento
    case dashboardGeminiQuotaTitle = "dashboard.overview.gemini_quota"
    case dashboardAgyQuotaTitle = "dashboard.overview.agy_quota"
    case dashboardEstCostTitleFormat = "dashboard.overview.est_cost_title_format"
    case dashboardCostDisclaimer = "dashboard.overview.cost_disclaimer"
    case dashboardTotalTokensFormat = "dashboard.overview.total_tokens_format"
    case dashboardOverviewFreePlanBadge = "dashboard.overview.free_plan_badge"
    case dashboardOverviewPlanCostFormat = "dashboard.overview.plan_cost_format"
    case dashboardOverviewSavedFormat = "dashboard.overview.saved_format"
    case dashboardOverviewRemainingFormat = "dashboard.overview.remaining_format"
    case dashboardOverviewTokensCacheTitle = "dashboard.overview.tokens_cache_title"
    case dashboardOverviewQuotaGlanceTitle = "dashboard.overview.quota_glance_title"
    case dashboardOverviewQuotaDetailsLink = "dashboard.overview.quota_details_link"
    case dashboardKpiDailyAvg = "dashboard.kpi.daily_avg"
    case dashboardKpiMonthCumulative = "dashboard.kpi.month_cumulative"
    case dashboardKpiCache = "dashboard.kpi.cache"
    case dashboardKpiAvgPerMillion = "dashboard.kpi.avg_per_million"
    case dashboardTrendTitle = "dashboard.trend.title"
    case dashboardTrendModeCost = "dashboard.trend.mode_cost"
    case dashboardTrendModeQuota = "dashboard.trend.mode_quota"
    case dashboardTrendModeBreakEven = "dashboard.trend.mode_break_even"
    case dashboardBreakEvenTitle = "dashboard.break_even.title"
    case dashboardBreakEvenCumulativeLabel = "dashboard.break_even.cumulative_label"
    case dashboardBreakEvenLineLabel = "dashboard.break_even.line_label"
    case dashboardBreakEvenRoiFormat = "dashboard.break_even.roi_format"
    case dashboardBreakEvenProgressFormat = "dashboard.break_even.progress_format"
    case dashboardBreakEvenReachedFormat = "dashboard.break_even.reached_format"
    case dashboardBreakEvenRemainingFormat = "dashboard.break_even.remaining_format"
    case dashboardBreakEvenFreePlan = "dashboard.break_even.free_plan"
    case dashboardBreakEvenDailyDeltaFormat = "dashboard.break_even.daily_delta_format"
    case dashboardSourceAll = "dashboard.source.all"
    case dashboardSourceDesktop = "dashboard.source.desktop"
    case dashboardSourceCLI = "dashboard.source.cli"
    case dashboardSeriesInput = "dashboard.series.input"
    case dashboardSeriesCached = "dashboard.series.cached"
    case dashboardSeriesOutput = "dashboard.series.output"
    case dashboardSeriesCost = "dashboard.series.cost"
    case dashboardRankingTitle = "dashboard.ranking.title"
    case dashboardRankingProjects = "dashboard.ranking.projects"
    case dashboardRankingModels = "dashboard.ranking.models"
    case dashboardRankingDates = "dashboard.ranking.dates"
    case dashboardActivityTitle = "dashboard.activity.title"
    case dashboardActivitySubtitleFormat = "dashboard.activity.subtitle_format"
    case dashboardActivityPeakDayFormat = "dashboard.activity.peak_day_format"
    case dashboardActivityScaleLow = "dashboard.activity.scale_low"
    case dashboardActivityScaleHigh = "dashboard.activity.scale_high"
    case dashboardActivityResetLegendGemini = "dashboard.activity.reset_legend_gemini"
    case dashboardActivityResetLegendAgy = "dashboard.activity.reset_legend_agy"
    case dashboardActivityResetHint = "dashboard.activity.reset_hint"
    case dashboardActivityDaysAgoFormat = "dashboard.activity.days_ago_format"
    case dashboardActivityToday = "dashboard.activity.today"
    case dashboardActivityResetTooltipFormat = "dashboard.activity.reset_tooltip_format"
    case dashboardLatestResetLabel = "dashboard.activity.latest_reset"
    case dashboardLatestWeeklyResetLabel = "dashboard.activity.latest_weekly_reset"
    case dashboardLatestUnexpectedResetLabel = "dashboard.activity.latest_unexpected_reset"
    case dashboardNoResetDetected = "dashboard.activity.no_reset"
    case dashboardNoWeeklyResetRecord = "dashboard.activity.no_weekly_reset"

    // Dashboard Quotas & Resets
    case dashboardQuotaDetailsTitle = "dashboard.quotas.details_title"
    case dashboardPaceSafe = "dashboard.quotas.pace_safe"
    case dashboardPaceFast = "dashboard.quotas.pace_fast"
    case dashboardQuotasBurndownTitle = "dashboard.quotas.burndown_title"
    case dashboardQuotasBurndownHeadroomFormat = "dashboard.quotas.burndown_headroom_format"
    case dashboardQuotasBurndownFastFormat = "dashboard.quotas.burndown_fast_format"
    case dashboardQuotasBurndownActual = "dashboard.quotas.burndown_actual"
    case dashboardQuotasBurndownIdeal = "dashboard.quotas.burndown_ideal"
    case dashboardQuotasBurndownNow = "dashboard.quotas.burndown_now"
    case dashboardQuotasBurndownUnavailable = "dashboard.quotas.burndown_unavailable"
    case dashboardResetTimelineTitle = "dashboard.resets.timeline_title"
    case dashboardResetScheduled = "dashboard.resets.scheduled"
    case dashboardResetUnexpected = "dashboard.resets.unexpected"
    case dashboardResetInferred = "dashboard.resets.inferred"
    case dashboardResetEstimatedCycleStart = "dashboard.resets.estimated_cycle_start"
    case dashboardResetWindow5H = "dashboard.resets.window_5h"
    case dashboardResetWindowWeek = "dashboard.resets.window_week"
    case dashboardResetObservedRemainingFormat = "dashboard.resets.observed_remaining_format"

    // Dashboard Sessions, Models, Projects, Daily, Monthly
    case dashboardSearchSessions = "dashboard.sessions.search_placeholder"
    case dashboardSortRecent = "dashboard.sessions.sort_recent"
    case dashboardSortCost = "dashboard.sessions.sort_cost"
    case dashboardSortTokens = "dashboard.sessions.sort_tokens"
    case dashboardSessionDuration = "dashboard.sessions.duration"
    case dashboardSessionCalls = "dashboard.sessions.calls"
    case dashboardSessionInput = "dashboard.sessions.input"
    case dashboardSessionOutput = "dashboard.sessions.output"
    case dashboardSessionCacheRead = "dashboard.sessions.cache_read"
    case dashboardSessionCacheWrite = "dashboard.sessions.cache_write"
    case dashboardSessionThinking = "dashboard.sessions.thinking"
    case dashboardSessionAvgCallCost = "dashboard.sessions.avg_call_cost"
    case dashboardSessionSummaryTitle = "dashboard.sessions.summary_title"
    case dashboardSessionHighlightsTitle = "dashboard.sessions.highlights_title"
    case dashboardSessionNoSummary = "dashboard.sessions.no_summary"
    case dashboardSessionCallTimelineTitle = "dashboard.sessions.call_timeline_title"
    case dashboardSessionShowAllCalls = "dashboard.sessions.show_all_calls"
    case dashboardSessionCollapseCalls = "dashboard.sessions.collapse_calls"
    case dashboardSessionNoCallDetails = "dashboard.sessions.no_call_details"
    case dashboardSessionCopyIDHelp = "dashboard.sessions.copy_id_help"
    case dashboardSessionIDCopied = "dashboard.sessions.id_copied"
    case dashboardSessionEmpty = "dashboard.sessions.empty"
    case dashboardAuthGuideTitle = "dashboard.auth_guide.title"
    case dashboardAuthGuideBody = "dashboard.auth_guide.body"
    case dashboardAuthGuideCTA = "dashboard.auth_guide.cta"
    case dashboardUnpricedLabel = "dashboard.models.unpriced_label"
    case dashboardUnpricedNoteFormat = "dashboard.models.unpriced_note_format"
    case dashboardModelCallsFormat = "dashboard.models.calls_format"
    case dashboardProjectSessionsFormat = "dashboard.projects.sessions_format"
    case dashboardProjectViewSessions = "dashboard.projects.view_sessions"
    case dashboardDailyHeatmapTitle = "dashboard.daily.heatmap_title"
    case dashboardDailyTableTitle = "dashboard.daily.table_title"
    case dashboardDailySelectedDayFormat = "dashboard.daily.selected_day_format"
    case dashboardMonthlyTrendTitle = "dashboard.monthly.trend_title"
    case dashboardMonthlyTableTitle = "dashboard.monthly.table_title"
    case dashboardMonthlyActiveDays = "dashboard.monthly.active_days"
    case dashboardMonthlyTopModel = "dashboard.monthly.top_model"
    case dashboardColDate = "dashboard.col.date"
    case dashboardColMonth = "dashboard.col.month"
    case dashboardColSessions = "dashboard.col.sessions"
    case dashboardColTokens = "dashboard.col.tokens"
    case dashboardColCost = "dashboard.col.cost"
    case dashboardNoData = "dashboard.no_data"

    // Settings Additions & Notifications
    case settingsNotifyUnexpectedReset = "settings.notify_unexpected_reset"
    case settingsClearLocalHistory = "settings.clear_local_history"
    case settingsClearLocalHistoryConfirmTitle = "settings.clear_local_history_confirm_title"
    case settingsClearLocalHistoryConfirmBody = "settings.clear_local_history_confirm_body"
    case settingsClearLocalHistoryConfirmButton = "settings.clear_local_history_confirm_button"
    case settingsCancel = "settings.cancel"
    case settingsExportDiagnosticsBundle = "settings.export_diagnostics_bundle"
    case settingsPricingVersionFormat = "settings.pricing_version_format"
    case settingsPricingSourceBuiltIn = "settings.pricing_source_built_in"
    case settingsPricingSourceRemote = "settings.pricing_source_remote"
    case settingsPricingMetaFormat = "settings.pricing_meta_format"
    case settingsPricingNeverUpdated = "settings.pricing_never_updated"
    case settingsPricingCheckUpdate = "settings.pricing_check_update"
    case settingsSectionSubscription = "settings.section.subscription"
    case settingsSubscriptionPlan = "settings.subscription_plan"
    case settingsCurrentPlan = "settings.current_plan"
    case settingsLaunchAtLogin = "settings.launch_at_login"
    case settingsLaunchAtLoginRequiresApproval = "settings.launch_at_login_requires_approval"
    case settingsLaunchAtLoginOpenSettings = "settings.launch_at_login_open_settings"
    case settingsPlanGoogleAIPro = "settings.plan.google_ai_pro"
    case settingsPlanGoogleAIUltra = "settings.plan.google_ai_ultra"
    case settingsPlanFreeOrPromo = "settings.plan.free_or_promo"
    case settingsPlanCustom = "settings.plan.custom"
    case settingsPlanAutoDetectedBadge = "settings.plan.auto_detected_badge"
    case settingsPlanUseAutoDetect = "settings.plan.use_auto_detect"
    case settingsCustomMonthlyFee = "settings.custom_monthly_fee"
    case notificationUnexpectedResetTitleFormat = "notification.unexpected_reset_title_format"
    case notificationUnexpectedResetBodyFormat = "notification.unexpected_reset_body_format"

    // Dashboard Signed-Out Gate & Hero Banner
    case dashboardSignInGateTitle = "dashboard.signin_gate.title"
    case dashboardSignInGateSubtitle = "dashboard.signin_gate.subtitle"
    case dashboardSignInGateSkip = "dashboard.signin_gate.skip"
    case dashboardSignInGatePillQuota = "dashboard.signin_gate.pill_quota"
    case dashboardSignInGatePillLocal = "dashboard.signin_gate.pill_local"
    case dashboardSignInGatePillPrivacy = "dashboard.signin_gate.pill_privacy"
    case dashboardSignInBannerTitle = "dashboard.signin_banner.title"
    case dashboardSignInBannerSubtitle = "dashboard.signin_banner.subtitle"

    // Local Mode Separation
    case dashboardStatusLocalMode = "dashboard.status.local_mode"
    case dashboardLocalStatusPopoverBody = "dashboard.status.local_popover_body"
    case dashboardLocalWorkloadTitle = "dashboard.overview.local_workload_title"
    case dashboardLocalWorkloadSessionsUnit = "dashboard.overview.local_workload_sessions_unit"
    case dashboardLocalWorkloadSourceSplitFormat = "dashboard.overview.local_workload_source_split_format"
    case dashboardLocalWorkloadTotalCalls = "dashboard.overview.local_workload_total_calls"
    case dashboardLocalWorkloadAvgPerSession = "dashboard.overview.local_workload_avg_per_session"
    case dashboardActivityStreakLabel = "dashboard.activity.streak_label"
    case dashboardActivityTotalActiveLabel = "dashboard.activity.total_active_label"
    case dashboardActivityDailyAvgTokensLabel = "dashboard.activity.daily_avg_tokens_label"
    case dashboardActivityDaysCountFormat = "dashboard.activity.days_count_format"
    case settingsSectionGeneralAppearance = "settings.section.general_appearance"
    case settingsCloudSyncBadge = "settings.cloud_sync_badge"
    case settingsLocalModeStatusTitle = "settings.local_mode_status_title"
    case settingsLocalModeSignInPrompt = "settings.local_mode_sign_in_prompt"
    case settingsLocalDiagnosticsDescription = "settings.local_diagnostics_description"
    case popoverLocalRescanHelp = "popover.local_rescan_help"

    // Network & Offline Error Messages
    case errorNetworkConnectionLost = "error.network_connection_lost"
    case errorNetworkTimedOut = "error.network_timed_out"
    case errorNetworkUnreachable = "error.network_unreachable"

    // Cloud Quota Sync Toggle & Popover Cache Subtitle
    case popoverSubtitleUsingCachedData = "popover.subtitle.using_cached_data"
    case popoverResumeCloudInSettings = "popover.local_summary.resume_cloud_settings"
    case settingsSyncCloudQuotas = "settings.sync_cloud_quotas"
    case settingsCloudSyncPausedNote = "settings.cloud_sync_paused_note"

    // Cloud Folder Backup & Sync
    case settingsCloudBackupTitle = "settings.cloud_backup.title"
    case settingsCloudBackupDescription = "settings.cloud_backup.description"
    case settingsCloudBackupChooseFolder = "settings.cloud_backup.choose_folder"
    case settingsCloudBackupProviderICloud = "settings.cloud_backup.provider_icloud"
    case settingsCloudBackupProviderGoogleDrive = "settings.cloud_backup.provider_google_drive"
    case settingsCloudBackupProviderOther = "settings.cloud_backup.provider_other"
    case settingsCloudBackupProviderOtherFolder = "settings.cloud_backup.provider_other_folder"
    case settingsCloudBackupPanelTitle = "settings.cloud_backup.panel_title"
    case settingsCloudBackupPanelTitleICloud = "settings.cloud_backup.panel_title_icloud"
    case settingsCloudBackupPanelTitleGoogleDrive = "settings.cloud_backup.panel_title_google_drive"
    case settingsCloudBackupPanelMessage = "settings.cloud_backup.panel_message"
    case settingsCloudBackupPanelMessageICloudMissing = "settings.cloud_backup.panel_message_icloud_missing"
    case settingsCloudBackupPanelMessageGoogleDriveMissing = "settings.cloud_backup.panel_message_google_drive_missing"
    case settingsCloudBackupSyncedFormat = "settings.cloud_backup.synced_format"
    case settingsCloudBackupNotSynced = "settings.cloud_backup.not_synced"
    case settingsCloudBackupFailedFormat = "settings.cloud_backup.failed_format"
    case settingsCloudBackupSyncNow = "settings.cloud_backup.sync_now"
    case settingsCloudBackupTurnOff = "settings.cloud_backup.turn_off"
    case settingsCloudBackupDisableConfirmTitle = "settings.cloud_backup.disable_confirm_title"
    case settingsCloudBackupDisableConfirmBody = "settings.cloud_backup.disable_confirm_body"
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
