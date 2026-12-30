import XCTest
@testable import GQuotaCore

final class LocalizationTests: XCTestCase {
    func testLanguageResolutionAndFallbackRules() {
        // Traditional Chinese variants -> zh-Hant
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hant"]), .zhHant)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hant-TW"]), .zhHant)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-TW", "en-US"]), .zhHant)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-HK"]), .zhHant)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-MO"]), .zhHant)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh_TW"]), .zhHant)

        // Simplified Chinese variants -> zh-Hans
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hans"]), .zhHans)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-CN", "en-US"]), .zhHans)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-SG"]), .zhHans)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh_CN"]), .zhHans)

        // English and all non-Chinese languages -> English fallback
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["en"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["en-US"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["en-TW"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["ja"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["ja-JP", "zh-Hant-TW"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["ko-KR"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["fr-FR"]), .en)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: []), .en)
    }

    func testAllThreeLocalizationBundlesHaveCompleteKeys() {
        for language in AppLanguage.allCases {
            XCTAssertTrue(
                GQuotaL10n.hasLoadedStringsFile(for: language),
                "Expected Localizable.strings to load for \(language.rawValue)"
            )
            for key in GQuotaLocalizationKey.allCases {
                let localized = GQuotaL10n.string(key, language: language)
                XCTAssertFalse(
                    localized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Missing/empty value for key \(key.rawValue) in \(language.rawValue)"
                )
                XCTAssertNotEqual(
                    localized,
                    key.rawValue,
                    "Key \(key.rawValue) fell back to raw key in \(language.rawValue)"
                )
            }
        }
    }

    func testLocalizedModelLabelsAndCountdownFormats() {
        XCTAssertEqual(QuotaDisplayMode.remaining.label(for: .en), "Remaining")
        XCTAssertEqual(QuotaDisplayMode.remaining.label(for: .zhHant), "剩餘")
        XCTAssertEqual(QuotaDisplayMode.remaining.label(for: .zhHans), "剩余")

        XCTAssertEqual(WidgetVisualStyle.bars.label(for: .zhHant), "長條")
        XCTAssertEqual(WidgetVisualStyle.bars.label(for: .zhHans), "条形")
        XCTAssertEqual(ThemePreference.system.label(for: .zhHant), "跟隨系統")
        XCTAssertEqual(ThemePreference.system.label(for: .zhHans), "跟随系统")
        XCTAssertEqual(ThemePreference.system.label(for: .en), "System")
        XCTAssertEqual(ThemePreference.dark.label(for: .zhHans), "深色")
        XCTAssertEqual(MenuBarPoolFocus.geminiFiveHour.label(for: .zhHant), "Gemini 5 小時")
        XCTAssertEqual(MenuBarPoolFocus.geminiFiveHour.label(for: .zhHans), "Gemini 5 小时")
        XCTAssertEqual(MenuBarPoolFocus.geminiWeekly.label(for: .zhHant), "Gemini 本週")
        XCTAssertEqual(MenuBarPoolFocus.geminiWeekly.label(for: .zhHans), "Gemini 本周")
        XCTAssertEqual(MenuBarPoolFocus.geminiWeekly.label(for: .en), "Gemini Weekly")
        XCTAssertEqual(MenuBarPoolFocus.antigravityFiveHour.label(for: .zhHant), "Antigravity 5 小時")
        XCTAssertEqual(MenuBarPoolFocus.antigravityFiveHour.label(for: .zhHans), "Antigravity 5 小时")
        XCTAssertEqual(GQuotaL10n.string(.label5H, language: .zhHant), "5 小時")
        XCTAssertEqual(GQuotaL10n.string(.label5H, language: .zhHans), "5 小时")
        XCTAssertEqual(GQuotaL10n.string(.label5H, language: .en), "5H")
        XCTAssertEqual(MenuBarPoolFocus.antigravityWeekly.label(for: .zhHant), "Antigravity 本週")
        XCTAssertEqual(MenuBarPoolFocus.antigravityWeekly.label(for: .zhHans), "Antigravity 本周")
        XCTAssertEqual(MenuBarPoolFocus.antigravityWeekly.label(for: .en), "Antigravity Weekly")
        XCTAssertEqual(GQuotaL10n.string(.settingsSparkRingSource, language: .zhHant), "選單列指標來源")
        XCTAssertEqual(GQuotaL10n.string(.settingsSparkRingSource, language: .zhHans), "菜单栏指标来源")
        XCTAssertEqual(GQuotaL10n.string(.settingsSparkRingSource, language: .en), "Menu Bar Indicator")
        XCTAssertEqual(GQuotaL10n.string(.popoverShowLocalTokens, language: .zhHant), "顯示 Antigravity 本機用量")
        XCTAssertEqual(GQuotaL10n.string(.popoverShowLocalTokens, language: .zhHans), "显示 Antigravity 本地用量")
        XCTAssertEqual(GQuotaL10n.string(.popoverShowLocalTokens, language: .en), "Show Antigravity Local Usage")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionLocalTokenStats, language: .zhHant), "Token 統計")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionLocalTokenStats, language: .zhHans), "Token 统计")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionLocalTokenStats, language: .en), "Token Stats")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionDiagnostics, language: .zhHant), "診斷資訊")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionDiagnostics, language: .zhHans), "诊断信息")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionDiagnostics, language: .en), "Diagnostics")

        // Brand names remain English across locales
        XCTAssertEqual(PoolKind.gemini.displayName, "Gemini")
        XCTAssertEqual(PoolKind.antigravity.displayName, "Antigravity")

        XCTAssertEqual(SnapshotDataSource.localCache.badgeText(for: .zhHant), "本機唯讀")
        XCTAssertEqual(SnapshotDataSource.localCache.badgeText(for: .zhHans), "本地只读")

        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 2 * 3600 + 14 * 60, language: .en), "2h 14m")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 2 * 3600 + 14 * 60, language: .zhHant), "2時 14分")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 2 * 3600 + 14 * 60, language: .zhHans), "2时 14分")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 0, language: .zhHant), "重置中")

        XCTAssertEqual(GQuotaL10n.string(.uiQuotaUnavailableShort, language: .en), "5H/Week unavailable")
        XCTAssertEqual(GQuotaL10n.string(.uiQuotaUnavailableShort, language: .zhHant), "尚未取得 5 小時／每週額度")
        XCTAssertEqual(GQuotaL10n.string(.uiQuotaUnavailableShort, language: .zhHans), "暂未获取 5 小时／每周配额")
        XCTAssertEqual(GQuotaL10n.string(.uiSignInGeminiRequired, language: .zhHant), "請先登入 Gemini")
        XCTAssertEqual(GQuotaL10n.string(.uiSignInAntigravityRequired, language: .zhHant), "請先登入 Antigravity")

        XCTAssertEqual(GQuotaL10n.string(.settingsTabGeneral, language: .zhHant), "一般")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabGeneral, language: .zhHans), "通用")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabGeneral, language: .en), "General")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabAccount, language: .zhHant), "帳號")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabAccount, language: .zhHans), "账号")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabAccount, language: .en), "Account")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabAdvanced, language: .zhHant), "進階")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabAdvanced, language: .zhHans), "高级")
        XCTAssertEqual(GQuotaL10n.string(.settingsTabAdvanced, language: .en), "Advanced")

        XCTAssertEqual(GQuotaL10n.string(.settingsSectionGoogleAccount, language: .zhHant), "Google 帳號")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionGoogleAccount, language: .zhHans), "Google 账号")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionGoogleAccount, language: .en), "Google Account")
        XCTAssertEqual(GQuotaL10n.string(.settingsSignedInTitle, language: .zhHant), "已登入")
        XCTAssertEqual(GQuotaL10n.string(.settingsSignedInTitle, language: .zhHans), "已登录")
        XCTAssertEqual(GQuotaL10n.string(.settingsSignedInTitle, language: .en), "Signed In")
        XCTAssertEqual(GQuotaL10n.string(.settingsNotSignedInTitle, language: .zhHant), "尚未登入")
        XCTAssertEqual(GQuotaL10n.string(.settingsNotSignedInTitle, language: .zhHans), "未登录")
        XCTAssertEqual(GQuotaL10n.string(.settingsNotSignedInTitle, language: .en), "Not Signed In")
        XCTAssertEqual(
            GQuotaL10n.string(.settingsCookiesLocalOnly, language: .zhHant),
            "一次登入即可同步 Gemini 與 Antigravity 用量，登入狀態僅保留於本機。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.settingsCookiesLocalOnly, language: .zhHans),
            "一次登录即可同步 Gemini 与 Antigravity 用量，登录状态仅保留于本地。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.settingsCookiesLocalOnly, language: .en),
            "Sign in once to sync both Gemini and Antigravity. Session stays on this Mac."
        )
        XCTAssertEqual(
            GQuotaL10n.string(.popoverUnauthBody, language: .zhHant),
            "登入即可同步 Gemini 與 Antigravity 額度。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.popoverUnauthBody, language: .zhHans),
            "登录即可同步 Gemini 与 Antigravity 配额。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.popoverUnauthBody, language: .en),
            "Sign in to sync Gemini & Antigravity quotas."
        )
        XCTAssertEqual(GQuotaL10n.string(.uiUpdatingData, language: .zhHant), "正在更新資料...")
        XCTAssertEqual(GQuotaL10n.string(.uiUpdatingData, language: .zhHans), "正在更新数据...")
        XCTAssertEqual(GQuotaL10n.string(.uiUpdatingData, language: .en), "Updating data...")
        XCTAssertEqual(GQuotaL10n.string(.popoverStatusUpdating, language: .zhHant), "更新中...")
        XCTAssertEqual(GQuotaL10n.string(.popoverStatusUpdating, language: .zhHans), "更新中...")
        XCTAssertEqual(GQuotaL10n.string(.popoverStatusUpdating, language: .en), "Updating...")

        XCTAssertEqual(GQuotaL10n.string(.settingsSectionSoftwareUpdate, language: .en), "Software Update")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionSoftwareUpdate, language: .zhHant), "軟體更新")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionSoftwareUpdate, language: .zhHans), "软件更新")
        XCTAssertEqual(GQuotaL10n.string(.settingsCurrentVersion, language: .en), "Current Version")
        XCTAssertEqual(GQuotaL10n.string(.settingsCurrentVersion, language: .zhHant), "目前版本")
        XCTAssertEqual(GQuotaL10n.string(.settingsCurrentVersion, language: .zhHans), "当前版本")
        XCTAssertEqual(GQuotaL10n.string(.settingsAutoCheckUpdates, language: .en), "Automatically Check for Updates")
        XCTAssertEqual(GQuotaL10n.string(.settingsAutoCheckUpdates, language: .zhHant), "自動檢查更新")
        XCTAssertEqual(GQuotaL10n.string(.settingsAutoCheckUpdates, language: .zhHans), "自动检查更新")
        XCTAssertEqual(GQuotaL10n.string(.settingsCheckForUpdates, language: .en), "Check for Updates")
        XCTAssertEqual(GQuotaL10n.string(.settingsCheckForUpdates, language: .zhHant), "立即檢查更新")
        XCTAssertEqual(GQuotaL10n.string(.settingsCheckForUpdates, language: .zhHans), "立即检查更新")
        XCTAssertEqual(GQuotaL10n.string(.settingsKeepInDock, language: .en), "Keep in Dock")
        XCTAssertEqual(GQuotaL10n.string(.settingsKeepInDock, language: .zhHant), "保留在 Dock 上")
        XCTAssertEqual(GQuotaL10n.string(.settingsKeepInDock, language: .zhHans), "保留在程序坞中")
        XCTAssertEqual(GQuotaL10n.string(.dashboardResetInferred, language: .en), "Inferred")
        XCTAssertEqual(GQuotaL10n.string(.dashboardResetInferred, language: .zhHant), "週期推算")
        XCTAssertEqual(GQuotaL10n.string(.dashboardResetInferred, language: .zhHans), "周期推算")
        XCTAssertEqual(GQuotaL10n.string(.dashboardResetEstimatedCycleStart, language: .en), "Estimated cycle start")
        XCTAssertEqual(GQuotaL10n.string(.dashboardResetEstimatedCycleStart, language: .zhHant), "推算週期起點")
        XCTAssertEqual(GQuotaL10n.string(.dashboardResetEstimatedCycleStart, language: .zhHans), "推算周期起点")
        XCTAssertEqual(
            GQuotaL10n.format(.dashboardResetObservedRemainingFormat, language: .en, "97%"),
            "Some quota was already used when detected; observed remaining: 97%"
        )
        XCTAssertEqual(
            GQuotaL10n.format(.dashboardResetObservedRemainingFormat, language: .zhHant, "97%"),
            "偵測時已消耗部分額度，實際觀測剩餘 97%"
        )
        XCTAssertEqual(
            GQuotaL10n.format(.dashboardResetObservedRemainingFormat, language: .zhHans, "97%"),
            "检测时已消耗部分额度，实际观测剩余 97%"
        )

        XCTAssertEqual(GQuotaL10n.string(.dashboardNavOverview, language: .zhHant), "即時概況")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavOverview, language: .zhHans), "实时概况")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavOverview, language: .en), "Live Overview")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavSessions, language: .zhHant), "依工作階段")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavSessions, language: .zhHans), "按会话")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavSessions, language: .en), "By Session")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavModels, language: .zhHant), "依模型")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavModels, language: .zhHans), "按模型")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavModels, language: .en), "By Model")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavProjects, language: .zhHant), "依專案")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavProjects, language: .zhHans), "按项目")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavProjects, language: .en), "By Project")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavDaily, language: .zhHant), "依日期")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavDaily, language: .zhHans), "按日期")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavDaily, language: .en), "By Day")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavMonthly, language: .zhHant), "依月份")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavMonthly, language: .zhHans), "按月份")
        XCTAssertEqual(GQuotaL10n.string(.dashboardNavMonthly, language: .en), "By Month")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionCallTimelineTitle, language: .zhHant), "呼叫明細")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionCallTimelineTitle, language: .zhHans), "调用明细")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionCallTimelineTitle, language: .en), "Call Timeline")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionSummaryTitle, language: .zhHant), "工作內容摘要")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionSummaryTitle, language: .zhHans), "工作内容摘要")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionSummaryTitle, language: .en), "Work Summary")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionHighlightsTitle, language: .zhHant), "任務重點")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionHighlightsTitle, language: .zhHans), "任务重点")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionHighlightsTitle, language: .en), "Key Highlights")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionNoSummary, language: .zhHant), "此工作階段在本機尚無可讀取的標題與摘要。")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionNoSummary, language: .zhHans), "此会话在本地暂无可读的标题与摘要。")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSessionNoSummary, language: .en), "No local title or work summary is available for this session.")

        // R12 Overview API Equivalent & Launch at Login localization
        XCTAssertEqual(GQuotaL10n.format(.dashboardEstCostTitleFormat, language: .zhHant, "30 天"), "30 天 API 換算金額")
        XCTAssertEqual(GQuotaL10n.format(.dashboardEstCostTitleFormat, language: .zhHans, "30 天"), "30 天 API 折算金额")
        XCTAssertEqual(GQuotaL10n.format(.dashboardEstCostTitleFormat, language: .en, "30D"), "30D API Equivalent")
        XCTAssertEqual(GQuotaL10n.string(.dashboardOverviewTokensCacheTitle, language: .zhHant), "Token 與快取效率")
        XCTAssertEqual(GQuotaL10n.string(.dashboardOverviewQuotaGlanceTitle, language: .zhHant), "額度狀態")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendTitle, language: .zhHant), "每日用量統計")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSeriesCost, language: .zhHant), "API 金額")
        XCTAssertEqual(GQuotaL10n.string(.dashboardRankingTitle, language: .zhHant), "API 用量金額排名")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenRoiFormat, language: .zhHant, "5.4"), "已回本 5.4 倍")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenProgressFormat, language: .zhHant, 42), "回本進度 42%")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenRoiFormat, language: .en, "5.4"), "5.4x Covered")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenProgressFormat, language: .en, 42), "42% to Break-Even")
        XCTAssertEqual(GQuotaL10n.string(.settingsLaunchAtLogin, language: .zhHant), "登入時啟動")
        XCTAssertEqual(GQuotaL10n.string(.settingsLaunchAtLogin, language: .zhHans), "开机启动")
        XCTAssertEqual(GQuotaL10n.string(.settingsLaunchAtLogin, language: .en), "Launch at Login")

        // R13 Popover Style, Subscription Plan & Cost, Break-Even Capsule, Auto-Detect
        XCTAssertEqual(GQuotaL10n.string(.settingsWidgetStyle, language: .zhHant), "彈窗樣式")
        XCTAssertEqual(GQuotaL10n.string(.settingsWidgetStyle, language: .zhHans), "弹窗样式")
        XCTAssertEqual(GQuotaL10n.string(.settingsWidgetStyle, language: .en), "Popover Style")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionSubscription, language: .zhHant), "訂閱方案與成本")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionSubscription, language: .zhHans), "订阅套餐与费用")
        XCTAssertEqual(GQuotaL10n.string(.settingsSectionSubscription, language: .en), "Subscription Plan & Cost")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanCustom, language: .zhHant), "自訂每月成本")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanCustom, language: .zhHans), "自定义每月费用")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanCustom, language: .en), "Custom Monthly Cost")
        XCTAssertEqual(GQuotaL10n.string(.settingsCustomMonthlyFee, language: .zhHant), "自訂每月成本")
        XCTAssertEqual(GQuotaL10n.string(.settingsCustomMonthlyFee, language: .zhHans), "自定义每月费用")
        XCTAssertEqual(GQuotaL10n.string(.settingsCustomMonthlyFee, language: .en), "Custom Monthly Cost")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenReachedFormat, language: .zhHant, 5), "第 5 天回本")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenReachedFormat, language: .zhHans, 5), "第 5 天回本")
        XCTAssertEqual(GQuotaL10n.format(.dashboardBreakEvenReachedFormat, language: .en, 5), "Break-even Day 5")
        XCTAssertEqual(GQuotaL10n.format(.dashboardOverviewPlanCostFormat, language: .zhHant, "$19.99"), "訂閱成本 $19.99/月")
        XCTAssertEqual(GQuotaL10n.format(.dashboardOverviewSavedFormat, language: .zhHant, "$147.81"), "已省下 $147.81")
        XCTAssertEqual(GQuotaL10n.format(.dashboardOverviewRemainingFormat, language: .zhHant, "$5.00"), "距回本差 $5.00")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanAutoDetectedBadge, language: .zhHant), "自動偵測")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanAutoDetectedBadge, language: .zhHans), "自动识别")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanAutoDetectedBadge, language: .en), "Auto-Detected")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanUseAutoDetect, language: .zhHant), "使用自動偵測")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanUseAutoDetect, language: .zhHans), "使用自动识别")
        XCTAssertEqual(GQuotaL10n.string(.settingsPlanUseAutoDetect, language: .en), "Use Auto-Detect")

        // R14+ Unified Rolling-Window Chart Terminology & USD Disclosure
        XCTAssertEqual(GQuotaL10n.string(.dashboardKpiMonthCumulative, language: .zhHant), "區間訂閱成本")
        XCTAssertEqual(GQuotaL10n.string(.dashboardKpiMonthCumulative, language: .zhHans), "周期订阅成本")
        XCTAssertEqual(GQuotaL10n.string(.dashboardKpiMonthCumulative, language: .en), "Period Plan Cost")
        XCTAssertEqual(GQuotaL10n.string(.dashboardOverviewQuotaGlanceTitle, language: .zhHans), "实时配额")
        XCTAssertEqual(GQuotaL10n.format(.dashboardOverviewSavedFormat, language: .zhHans, "$147.81"), "已节约 $147.81")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenTitle, language: .zhHant), "訂閱成本效益")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenTitle, language: .zhHans), "订阅回本分析")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenTitle, language: .en), "Subscription Efficiency")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenCumulativeLabel, language: .zhHant), "API 換算金額")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenCumulativeLabel, language: .zhHans), "API 折算金额")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenCumulativeLabel, language: .en), "API Equivalent")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenLineLabel, language: .zhHant), "訂閱成本線")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenLineLabel, language: .zhHans), "订阅成本线")
        XCTAssertEqual(GQuotaL10n.string(.dashboardBreakEvenLineLabel, language: .en), "Subscription Cost")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendModeBreakEven, language: .zhHant), "成本效益")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendModeBreakEven, language: .zhHans), "回本分析")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendModeBreakEven, language: .en), "Cost ROI")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendModeCost, language: .zhHant), "每日用量")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendModeCost, language: .zhHans), "每日用量")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendModeCost, language: .en), "Daily Usage")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendTitle, language: .zhHans), "每日用量趋势")
        XCTAssertEqual(GQuotaL10n.string(.dashboardSeriesCost, language: .zhHans), "API 折算金额")
        XCTAssertEqual(GQuotaL10n.string(.dashboardRankingTitle, language: .zhHans), "API 折算金额排行")
        XCTAssertEqual(GQuotaL10n.string(.dashboardTrendTitle, language: .en), "Daily Usage Summary")
        XCTAssertTrue(GQuotaL10n.string(.dashboardCostDisclaimer, language: .zhHant).contains("USD"))
        XCTAssertTrue(GQuotaL10n.string(.dashboardCostDisclaimer, language: .zhHans).contains("USD"))
        XCTAssertTrue(GQuotaL10n.string(.dashboardCostDisclaimer, language: .en).contains("USD"))
        XCTAssertTrue(GQuotaL10n.format(.settingsPricingVersionFormat, language: .zhHant, "2026-12-13").contains("USD"))
        XCTAssertTrue(GQuotaL10n.format(.settingsPricingVersionFormat, language: .zhHans, "2026-12-13").contains("USD"))
        XCTAssertTrue(GQuotaL10n.format(.settingsPricingVersionFormat, language: .en, "2026-12-13").contains("USD"))
    }

    func testChineseUICopyComplianceRules() {
        let navKeys: [GQuotaLocalizationKey] = [
            .dashboardNavOverview, .dashboardNavQuotasResets,
            .dashboardNavSessions, .dashboardNavModels, .dashboardNavProjects,
            .dashboardNavDaily, .dashboardNavMonthly
        ]
        for lang in [AppLanguage.zhHant, AppLanguage.zhHans] {
            for key in GQuotaLocalizationKey.allCases {
                let text = GQuotaL10n.string(key, language: lang)
                XCTAssertFalse(text.contains("池"), "Forbidden term '池' in \(key.rawValue) (\(lang.rawValue)): \(text)")
                XCTAssertFalse(text.contains("雙池"), "Forbidden term '雙池' in \(key.rawValue) (\(lang.rawValue)): \(text)")
                XCTAssertFalse(text.contains("歷史"), "Forbidden term '歷史' in \(key.rawValue) (\(lang.rawValue)): \(text)")
                XCTAssertFalse(text.contains("历史"), "Forbidden term '历史' in \(key.rawValue) (\(lang.rawValue)): \(text)")
            }
            for navKey in navKeys {
                let title = GQuotaL10n.string(navKey, language: lang)
                XCTAssertFalse(title.contains(" / "), "Sidebar nav item must not contain ' / ': \(title)")
                XCTAssertFalse(title.contains("—"), "Title must not contain '—': \(title)")
            }
        }
        // zh-Hant must use 儲存 instead of 保存
        for key in GQuotaLocalizationKey.allCases {
            let text = GQuotaL10n.string(key, language: .zhHant)
            XCTAssertFalse(text.contains("保存"), "zh-Hant must use '儲存' instead of '保存' in \(key.rawValue): \(text)")
        }
    }

    func testCloudBackupSyncApprovedCopy() {
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupTitle, language: .zhHant), "雲端備份與同步")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupTitle, language: .zhHans), "云端备份与同步")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupTitle, language: .en), "Cloud Backup & Sync")

        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupChooseFolder, language: .zhHant), "選擇資料夾…")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupChooseFolder, language: .zhHans), "选择文件夹…")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupChooseFolder, language: .en), "Choose Folder…")

        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupTurnOff, language: .zhHant), "停用")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupTurnOff, language: .zhHans), "关闭")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupTurnOff, language: .en), "Turn Off")

        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupDisableConfirmTitle, language: .zhHant), "停用雲端同步？")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupDisableConfirmTitle, language: .zhHans), "关闭云端同步？")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupDisableConfirmTitle, language: .en), "Turn Off Cloud Sync?")

        XCTAssertEqual(
            GQuotaL10n.string(.settingsCloudBackupDescription, language: .zhHant),
            "自動同步重置與用量紀錄，跨裝置合併並防止紀錄遺失。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.settingsCloudBackupDescription, language: .zhHans),
            "自动同步重置与用量记录，跨设备合并并防止记录丢失。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.settingsCloudBackupDescription, language: .en),
            "Automatically sync and merge reset & usage history across your Macs."
        )
        XCTAssertFalse(
            GQuotaL10n.string(.settingsCloudBackupDescription, language: .zhHant).contains("保存")
        )

        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupProviderOther, language: .zhHant), "其他…")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupProviderOther, language: .zhHans), "其他…")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupProviderOther, language: .en), "Other…")

        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupProviderOtherFolder, language: .zhHant), "其他資料夾…")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupProviderOtherFolder, language: .zhHans), "其他文件夹…")
        XCTAssertEqual(GQuotaL10n.string(.settingsCloudBackupProviderOtherFolder, language: .en), "Other Folder…")
        XCTAssertFalse(
            GQuotaL10n.string(.settingsCloudBackupPanelMessageGoogleDriveMissing, language: .zhHant).contains("保存")
        )
        XCTAssertFalse(
            GQuotaL10n.string(.settingsCloudBackupPanelMessageICloudMissing, language: .zhHant).contains("保存")
        )
    }
}
