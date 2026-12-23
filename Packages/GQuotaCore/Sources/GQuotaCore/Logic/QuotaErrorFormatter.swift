import Foundation

/// Normalizes raw WebKit / NSURLError network failure details into user-readable localized copy
/// and formats cached sync timestamps consistently across Dashboard and Menu Bar Popover views.
public enum QuotaErrorFormatter {
    private enum NormalizedNetworkKind {
        case connectionLost
        case timedOut
        case unreachable
    }

    /// Returns `true` when the raw detail represents a transport/network error or an already-localized network message.
    public static func isNetworkError(_ rawDetail: String?) -> Bool {
        guard let trimmed = trimmedNonEmpty(rawDetail) else { return false }
        return classifyNetworkError(trimmed) != nil
    }

    /// Converts raw `WebKit NSURLErrorDomain (-1005)` / `CFNetwork` strings into readable localized messages.
    /// Non-network details (e.g. `"HTTP 429"`, `"No Antigravity quota response intercepted"`) are returned unchanged.
    public static func friendlyMessage(
        from rawDetail: String?,
        language: AppLanguage = .current
    ) -> String? {
        guard let trimmed = trimmedNonEmpty(rawDetail) else { return nil }
        if let kind = classifyNetworkError(trimmed) {
            switch kind {
            case .connectionLost:
                return GQuotaL10n.string(.errorNetworkConnectionLost, language: language)
            case .timedOut:
                return GQuotaL10n.string(.errorNetworkTimedOut, language: language)
            case .unreachable:
                return GQuotaL10n.string(.errorNetworkUnreachable, language: language)
            }
        }
        return trimmed
    }

    /// Sanitizes an error detail string before persisting or exposing it on `QuotaSnapshotBundle` / `statusMessage`.
    public static func sanitizeForStorage(_ rawDetail: String?) -> String? {
        friendlyMessage(from: rawDetail, language: .current)
    }

    /// Combines Gemini and Antigravity error details into a single deduplicated, user-readable message.
    public static func combinedFriendlyError(
        geminiDetail: String?,
        antigravityDetail: String?,
        language: AppLanguage = .current
    ) -> String? {
        let g = friendlyMessage(from: geminiDetail, language: language)
        let a = friendlyMessage(from: antigravityDetail, language: language)
        switch (g, a) {
        case let (.some(lhs), .some(rhs)):
            return lhs == rhs ? lhs : "Gemini: \(lhs) · Antigravity: \(rhs)"
        case let (.some(lhs), .none):
            return lhs
        case let (.none, .some(rhs)):
            return rhs
        case (.none, .none):
            return nil
        }
    }

    /// Formats a snapshot's `syncedAt` timestamp concisely (`HH:mm` for same day, `MM/dd HH:mm` otherwise).
    public static func formatSyncTimestamp(
        _ syncedAt: Date,
        relativeTo referenceDate: Date,
        calendar: Calendar = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = calendar.isDate(syncedAt, inSameDayAs: referenceDate) ? "HH:mm" : "MM/dd HH:mm"
        return formatter.string(from: syncedAt)
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func classifyNetworkError(_ text: String) -> NormalizedNetworkKind? {
        for language in AppLanguage.allCases {
            if text == GQuotaL10n.string(.errorNetworkConnectionLost, language: language) {
                return .connectionLost
            }
            if text == GQuotaL10n.string(.errorNetworkTimedOut, language: language) {
                return .timedOut
            }
            if text == GQuotaL10n.string(.errorNetworkUnreachable, language: language) {
                return .unreachable
            }
        }

        let isRawTransportError = text.contains("NSURLErrorDomain")
            || text.contains("kCFErrorDomainCFNetwork")
            || text.contains("NSPOSIXErrorDomain")
            || text.contains("GQuota.GeminiAdapter")
            || text.contains("GQuota.AntigravityAdapter")
            || (text.hasPrefix("WebKit ") && text.contains("(") && text.contains(")"))

        guard isRawTransportError else {
            return nil
        }

        if text.contains("(-1001)") || text.contains("-1001") {
            return .timedOut
        }
        if text.contains("(-1005)") || text.contains("(-1009)") || text.contains("(-1020)")
            || text.contains("(50)") || text.contains("(51)") || text.contains("(54)") {
            return .connectionLost
        }
        return .unreachable
    }
}
