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

/// Shared UI preferences serialized alongside snapshots so WidgetKit mirrors user controls.
public struct WidgetPreferences: Codable, Equatable, Sendable {
    public var style: WidgetVisualStyle
    public var theme: ThemePreference
    public var displayMode: QuotaDisplayMode
    public var showLocalTokens: Bool
    public var menuBarFocus: MenuBarPoolFocus
    public var showMenuBarPercentage: Bool

    public init(
        style: WidgetVisualStyle = .bars,
        theme: ThemePreference = .system,
        displayMode: QuotaDisplayMode = .remaining,
        showLocalTokens: Bool = true,
        menuBarFocus: MenuBarPoolFocus = .geminiFiveHour,
        showMenuBarPercentage: Bool = false
    ) {
        self.style = style
        self.theme = theme
        self.displayMode = displayMode
        self.showLocalTokens = showLocalTokens
        self.menuBarFocus = menuBarFocus
        self.showMenuBarPercentage = showMenuBarPercentage
    }

    private enum CodingKeys: String, CodingKey {
        case style
        case theme
        case displayMode
        case showLocalTokens
        case menuBarFocus
        case showMenuBarPercentage
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.style = try container.decodeIfPresent(WidgetVisualStyle.self, forKey: .style) ?? .bars
        self.theme = try container.decodeIfPresent(ThemePreference.self, forKey: .theme) ?? .system
        self.displayMode = try container.decodeIfPresent(QuotaDisplayMode.self, forKey: .displayMode) ?? .remaining
        self.showLocalTokens = try container.decodeIfPresent(Bool.self, forKey: .showLocalTokens) ?? true
        if let rawFocus = try container.decodeIfPresent(String.self, forKey: .menuBarFocus) {
            self.menuBarFocus = MenuBarPoolFocus.fromLegacyOrCurrentRawValue(rawFocus)
        } else {
            self.menuBarFocus = .geminiFiveHour
        }
        self.showMenuBarPercentage = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarPercentage) ?? false
    }
}
