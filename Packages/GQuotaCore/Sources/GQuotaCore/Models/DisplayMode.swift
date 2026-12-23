import Foundation

/// Bidirectional presentation mode keeping underlying `remainingRatio` immutable.
public enum QuotaDisplayMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case remaining
    case used

    public var id: String { rawValue }

    public var label: String {
        label(for: .current)
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .remaining:
            return GQuotaL10n.string(.displayModeRemaining, language: language)
        case .used:
            return GQuotaL10n.string(.displayModeUsed, language: language)
        }
    }
}

/// Desktop Widget & Menu Bar Popover visual style.
public enum WidgetVisualStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case bars
    case rings

    public var id: String { rawValue }

    public var label: String {
        label(for: .current)
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .bars:
            return GQuotaL10n.string(.styleBars, language: language)
        case .rings:
            return GQuotaL10n.string(.styleRings, language: language)
        }
    }
}

/// Three-way appearance preference synced across Popover and Widgets.
public enum ThemePreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var label: String {
        label(for: .current)
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .system:
            return GQuotaL10n.string(.themeSystem, language: language)
        case .light:
            return GQuotaL10n.string(.themeLight, language: language)
        case .dark:
            return GQuotaL10n.string(.themeDark, language: language)
        }
    }
}

/// Controls which pool & window drives the 18x18 pt Menu Bar Spark Ring arc.
public enum MenuBarPoolFocus: String, Codable, CaseIterable, Sendable, Identifiable {
    case geminiFiveHour
    case geminiWeekly
    case antigravityFiveHour
    case antigravityWeekly

    public var id: String { rawValue }

    public var label: String {
        label(for: .current)
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .geminiFiveHour:
            return GQuotaL10n.string(.focusGeminiFiveHour, language: language)
        case .geminiWeekly:
            return GQuotaL10n.string(.focusGeminiWeekly, language: language)
        case .antigravityFiveHour:
            return GQuotaL10n.string(.focusAntigravityFiveHour, language: language)
        case .antigravityWeekly:
            return GQuotaL10n.string(.focusAntigravityWeekly, language: language)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = Self.fromLegacyOrCurrentRawValue(raw)
    }

    static func fromLegacyOrCurrentRawValue(_ raw: String) -> MenuBarPoolFocus {
        switch raw {
        case Self.geminiFiveHour.rawValue, "bottleneck", "gemini":
            return .geminiFiveHour
        case Self.geminiWeekly.rawValue:
            return .geminiWeekly
        case Self.antigravityFiveHour.rawValue, "antigravity":
            return .antigravityFiveHour
        case Self.antigravityWeekly.rawValue:
            return .antigravityWeekly
        default:
            return .geminiFiveHour
        }
    }
}

/// Source of the active subscription plan preset used for monthly break-even calculation.
public enum SubscriptionPlanSource: String, Codable, CaseIterable, Sendable {
    case automatic
    case manual
}

/// Subscription plan presets for monthly ROI break-even comparison.
public enum SubscriptionPlanPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case googleAIPro = "google_ai_pro"
    case googleAIUltra = "google_ai_ultra"
    case freeOrPromo = "free_or_promo"
    case custom = "custom"

    public var id: String { rawValue }

    public var defaultMonthlyFeeUSD: Double {
        switch self {
        case .googleAIPro: return 19.99
        case .googleAIUltra: return 249.99
        case .freeOrPromo: return 0.0
        case .custom: return 19.99
        }
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .googleAIPro:
            return GQuotaL10n.string(.settingsPlanGoogleAIPro, language: language)
        case .googleAIUltra:
            return GQuotaL10n.string(.settingsPlanGoogleAIUltra, language: language)
        case .freeOrPromo:
            return GQuotaL10n.string(.settingsPlanFreeOrPromo, language: language)
        case .custom:
            return GQuotaL10n.string(.settingsPlanCustom, language: language)
        }
    }
}

/// Selectable macOS Dock icon styles in fixed display order.
public enum DockIconStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case classic = "classic"
    case sunsetFlat = "sunset_flat"
    case sapphireGlass = "sapphire_glass"
    case sunsetGlass = "sunset_glass"
    case ceramicMono = "ceramic_mono"
    case auroraRing = "aurora_ring"
    case retroTerminal = "retro_terminal"

    public var id: String { rawValue }

    public var assetName: String {
        switch self {
        case .classic: return "DockIcon-Classic"
        case .sunsetFlat: return "DockIcon-SunsetFlat"
        case .sapphireGlass: return "DockIcon-SapphireGlass"
        case .sunsetGlass: return "DockIcon-SunsetGlass"
        case .ceramicMono: return "DockIcon-CeramicMono"
        case .auroraRing: return "DockIcon-AuroraRing"
        case .retroTerminal: return "DockIcon-RetroTerminal"
        }
    }

    public var label: String {
        label(for: .current)
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .classic:
            return GQuotaL10n.string(.dockIconClassic, language: language)
        case .sunsetFlat:
            return GQuotaL10n.string(.dockIconSunsetFlat, language: language)
        case .sapphireGlass:
            return GQuotaL10n.string(.dockIconSapphireGlass, language: language)
        case .sunsetGlass:
            return GQuotaL10n.string(.dockIconSunsetGlass, language: language)
        case .ceramicMono:
            return GQuotaL10n.string(.dockIconCeramicMono, language: language)
        case .auroraRing:
            return GQuotaL10n.string(.dockIconAuroraRing, language: language)
        case .retroTerminal:
            return GQuotaL10n.string(.dockIconRetroTerminal, language: language)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = DockIconStyle(rawValue: raw) ?? .classic
    }
}

/// Shared UI preferences serialized alongside snapshots so WidgetKit mirrors user controls.
public struct WidgetPreferences: Codable, Equatable, Sendable {
    public var style: WidgetVisualStyle
    public var theme: ThemePreference
    public var displayMode: QuotaDisplayMode
    public var showLocalTokens: Bool
    public var syncCloudQuotas: Bool
    public var menuBarFocus: MenuBarPoolFocus
    public var showMenuBarPercentage: Bool
    public var notifyOnUnexpectedReset: Bool
    public var showInDock: Bool
    public var dockIconStyle: DockIconStyle
    public var subscriptionPlan: SubscriptionPlanPreset
    public var subscriptionMonthlyFeeUSD: Double
    public var subscriptionPlanSource: SubscriptionPlanSource
    public var detectedSubscriptionPlan: SubscriptionPlanPreset?

    public init(
        style: WidgetVisualStyle = .bars,
        theme: ThemePreference = .system,
        displayMode: QuotaDisplayMode = .remaining,
        showLocalTokens: Bool = true,
        syncCloudQuotas: Bool = true,
        menuBarFocus: MenuBarPoolFocus = .geminiFiveHour,
        showMenuBarPercentage: Bool = false,
        notifyOnUnexpectedReset: Bool = true,
        showInDock: Bool = true,
        dockIconStyle: DockIconStyle = .classic,
        subscriptionPlan: SubscriptionPlanPreset = .googleAIPro,
        subscriptionMonthlyFeeUSD: Double = 19.99,
        subscriptionPlanSource: SubscriptionPlanSource = .automatic,
        detectedSubscriptionPlan: SubscriptionPlanPreset? = nil
    ) {
        self.style = style
        self.theme = theme
        self.displayMode = displayMode
        self.showLocalTokens = showLocalTokens
        self.syncCloudQuotas = syncCloudQuotas
        self.menuBarFocus = menuBarFocus
        self.showMenuBarPercentage = showMenuBarPercentage
        self.notifyOnUnexpectedReset = notifyOnUnexpectedReset
        self.showInDock = showInDock
        self.dockIconStyle = dockIconStyle
        self.subscriptionPlan = subscriptionPlan
        self.subscriptionMonthlyFeeUSD = subscriptionMonthlyFeeUSD.isFinite ? max(0, subscriptionMonthlyFeeUSD) : 19.99
        self.subscriptionPlanSource = subscriptionPlanSource
        self.detectedSubscriptionPlan = (detectedSubscriptionPlan == .custom) ? nil : detectedSubscriptionPlan
    }

    private enum CodingKeys: String, CodingKey {
        case style
        case theme
        case displayMode
        case showLocalTokens
        case syncCloudQuotas
        case menuBarFocus
        case showMenuBarPercentage
        case notifyOnUnexpectedReset
        case showInDock
        case dockIconStyle
        case subscriptionPlan
        case subscriptionMonthlyFeeUSD
        case subscriptionPlanSource
        case detectedSubscriptionPlan
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.style = try container.decodeIfPresent(WidgetVisualStyle.self, forKey: .style) ?? .bars
        self.theme = try container.decodeIfPresent(ThemePreference.self, forKey: .theme) ?? .system
        self.displayMode = try container.decodeIfPresent(QuotaDisplayMode.self, forKey: .displayMode) ?? .remaining
        self.showLocalTokens = try container.decodeIfPresent(Bool.self, forKey: .showLocalTokens) ?? true
        self.syncCloudQuotas = try container.decodeIfPresent(Bool.self, forKey: .syncCloudQuotas) ?? true
        if let rawFocus = try container.decodeIfPresent(String.self, forKey: .menuBarFocus) {
            self.menuBarFocus = MenuBarPoolFocus.fromLegacyOrCurrentRawValue(rawFocus)
        } else {
            self.menuBarFocus = .geminiFiveHour
        }
        self.showMenuBarPercentage = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarPercentage) ?? false
        self.notifyOnUnexpectedReset = try container.decodeIfPresent(Bool.self, forKey: .notifyOnUnexpectedReset) ?? true
        self.showInDock = try container.decodeIfPresent(Bool.self, forKey: .showInDock) ?? true
        self.dockIconStyle = try container.decodeIfPresent(DockIconStyle.self, forKey: .dockIconStyle) ?? .classic
        let decodedPlan = try container.decodeIfPresent(SubscriptionPlanPreset.self, forKey: .subscriptionPlan) ?? .googleAIPro
        self.subscriptionPlan = decodedPlan
        let decodedFee = try container.decodeIfPresent(Double.self, forKey: .subscriptionMonthlyFeeUSD) ?? decodedPlan.defaultMonthlyFeeUSD
        self.subscriptionMonthlyFeeUSD = decodedFee.isFinite ? max(0, decodedFee) : decodedPlan.defaultMonthlyFeeUSD
        self.subscriptionPlanSource = try container.decodeIfPresent(SubscriptionPlanSource.self, forKey: .subscriptionPlanSource)
            ?? (decodedPlan == .custom ? .manual : .automatic)
        let decodedDetected = try container.decodeIfPresent(SubscriptionPlanPreset.self, forKey: .detectedSubscriptionPlan)
        self.detectedSubscriptionPlan = (decodedDetected == .custom) ? nil : decodedDetected
    }

    public mutating func applyDetectedSubscriptionPlan(_ detected: SubscriptionPlanPreset) {
        guard detected != .custom else { return }
        detectedSubscriptionPlan = detected
        if subscriptionPlanSource == .automatic {
            subscriptionPlan = detected
            subscriptionMonthlyFeeUSD = detected.defaultMonthlyFeeUSD
        }
    }

    public mutating func selectManualSubscriptionPlan(_ plan: SubscriptionPlanPreset, customFeeUSD: Double? = nil) {
        subscriptionPlanSource = .manual
        subscriptionPlan = plan
        if plan == .custom {
            if let customFeeUSD, customFeeUSD.isFinite {
                subscriptionMonthlyFeeUSD = max(0, customFeeUSD)
            }
        } else {
            subscriptionMonthlyFeeUSD = plan.defaultMonthlyFeeUSD
        }
    }

    public mutating func setManualCustomMonthlyFeeUSD(_ feeUSD: Double) {
        subscriptionPlanSource = .manual
        subscriptionPlan = .custom
        subscriptionMonthlyFeeUSD = feeUSD.isFinite ? max(0, feeUSD) : 0
    }

    public mutating func enableAutomaticSubscriptionPlanDetection() {
        subscriptionPlanSource = .automatic
        if let detected = detectedSubscriptionPlan, detected != .custom {
            subscriptionPlan = detected
            subscriptionMonthlyFeeUSD = detected.defaultMonthlyFeeUSD
        }
    }
}
