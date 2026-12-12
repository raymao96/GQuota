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
        XCTAssertEqual(GQuotaL10n.string(.uiQuotaUnavailableShort, language: .zhHant), "尚未取得 5 小時／每週配額")
        XCTAssertEqual(GQuotaL10n.string(.uiQuotaUnavailableShort, language: .zhHans), "尚未获取 5 小时／每周配额")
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
        XCTAssertEqual(GQuotaL10n.string(.settingsNotSignedInTitle, language: .zhHans), "尚未登录")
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
            "登入一次 Google 帳號，即可同時查看 Gemini 與 Antigravity 配額。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.popoverUnauthBody, language: .zhHans),
            "登录一次 Google 账号，即可同时查看 Gemini 与 Antigravity 配额。"
        )
        XCTAssertEqual(
            GQuotaL10n.string(.popoverUnauthBody, language: .en),
            "Sign in once with Google to view both Gemini and Antigravity quota."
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
    }
}
