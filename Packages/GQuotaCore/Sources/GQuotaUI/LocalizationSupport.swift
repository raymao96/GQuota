import SwiftUI
import GQuotaCore

private struct GQuotaLanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppLanguage? = nil
}

public extension EnvironmentValues {
    var gquotaLanguage: AppLanguage? {
        get { self[GQuotaLanguageEnvironmentKey.self] }
        set { self[GQuotaLanguageEnvironmentKey.self] = newValue }
    }
}

public extension GQuotaL10n {
    /// Resolves active `AppLanguage` inside SwiftUI views, honoring explicit environment overrides first.
    static func resolveViewLanguage(
        explicitLanguage: AppLanguage?,
        environmentLocale: Locale
    ) -> AppLanguage {
        if let explicitLanguage {
            return explicitLanguage
        }
        if environmentLocale != .autoupdatingCurrent && environmentLocale != .current {
            return AppLanguage.resolve(locale: environmentLocale)
        }
        return AppLanguage.current
    }
}
