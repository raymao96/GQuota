import Foundation

/// Evaluates snapshot staleness and applies non-destructive `.stale` degradation.
public enum StaleEvaluator {
    public static let defaultStaleThreshold: TimeInterval = 45 * 60

    public static func isStale(
        _ snapshot: QuotaSnapshot,
        at now: Date = Date(),
        threshold: TimeInterval = defaultStaleThreshold
    ) -> Bool {
        guard snapshot.dataSource != .authRequired else { return false }
        return now.timeIntervalSince(snapshot.syncedAt) > threshold
    }

    public static func applyingStaleIfNeeded(
        _ snapshot: QuotaSnapshot,
        at now: Date = Date(),
        threshold: TimeInterval = defaultStaleThreshold
    ) -> QuotaSnapshot {
        if isStale(snapshot, at: now, threshold: threshold), snapshot.dataSource.isHealthy {
            return snapshot.withDataSource(.stale)
        }
        return snapshot
    }
}

/// Compact token and duration formatting matching the visual specification.
public enum TokenFormatter {
    /// Formats token counts as compact human-readable strings (`142K`, `1.8M`, `850`).
    public static func formatCompactCount(_ count: Int) -> String {
        let clamped = max(0, count)
        if clamped >= 1_000_000 {
            let millions = Double(clamped) / 1_000_000.0
            return String(format: "%.1fM", millions)
        } else if clamped >= 1_000 {
            let thousands = Int((Double(clamped) / 1_000.0).rounded())
            return "\(thousands)K"
        } else {
            return "\(clamped)"
        }
    }

    /// Formats remaining interval concisely (`2h 14m`, `4d 11h`, `< 1m`, `Resetting` or localized equivalents).
    public static func formatCountdown(
        remainingSeconds: TimeInterval,
        language: AppLanguage = AppLanguage.current
    ) -> String {
        if remainingSeconds <= 0 {
            return GQuotaL10n.string(.timeResetting, language: language)
        }
        let totalMinutes = Int(remainingSeconds / 60)
        if totalMinutes < 1 {
            return GQuotaL10n.string(.timeLessThanOneMinute, language: language)
        }
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return GQuotaL10n.format(.timeDaysHoursFormat, language: language, days, hours)
        } else if hours > 0 {
            return GQuotaL10n.format(.timeHoursMinutesFormat, language: language, hours, minutes)
        } else {
            return GQuotaL10n.format(.timeMinutesFormat, language: language, minutes)
        }
    }

    /// Formats percentage cleanly (`82%`).
    public static func formatPercent(_ ratio: Double) -> String {
        let clamped = QuotaWindow.clamp(ratio)
        let percent = Int((clamped * 100).rounded())
        return "\(percent)%"
    }
}
