import Foundation

/// Computes bidirectional display ratios, pace marker positions, safe-zone checks, and bottleneck arcs.
public enum PaceCalculator {
    /// Converts stored `remainingRatio` into display ratio according to `QuotaDisplayMode`.
    public static func displayRatio(remainingRatio: Double, mode: QuotaDisplayMode) -> Double {
        let clamped = QuotaWindow.clamp(remainingRatio)
        switch mode {
        case .remaining:
            return clamped
        case .used:
            return QuotaWindow.clamp(1.0 - clamped)
        }
    }

    /// Computes normalized Pace Marker position `[0.0, 1.0]` along the bar axis.
    /// - Remaining mode: `1.0 - elapsedRatio(at:)` (remaining time fraction)
    /// - Used mode: `elapsedRatio(at:)` (elapsed time fraction)
    public static func paceMarkerRatio(
        for window: QuotaWindow,
        mode: QuotaDisplayMode,
        at date: Date = Date()
    ) -> Double {
        let elapsed = window.elapsedRatio(at: date)
        switch mode {
        case .remaining:
            return QuotaWindow.clamp(1.0 - elapsed)
        case .used:
            return elapsed
        }
    }

    /// Determines whether current consumption pace is within the safe zone.
    /// - Remaining mode: remaining bar extends to the right of pace marker (`displayRatio >= paceMarker`).
    /// - Used mode: used bar stays to the left of pace marker (`displayRatio <= paceMarker`).
    public static func isWithinSafeZone(
        for window: QuotaWindow,
        mode: QuotaDisplayMode,
        at date: Date = Date()
    ) -> Bool {
        let bar = displayRatio(remainingRatio: window.remainingRatio, mode: mode)
        let marker = paceMarkerRatio(for: window, mode: mode, at: date)
        switch mode {
        case .remaining:
            return bar + 1e-9 >= marker
        case .used:
            return bar <= marker + 1e-9
        }
    }

    /// Computes the selected pool/window ratio across provided valid snapshots for Menu Bar Spark Ring display.
    /// Excludes `.authRequired` and `.parseError` pools so degraded pools never emit misleading `0%`/`1%`.
    public static func sparkRingRatio(
        snapshots: [QuotaSnapshot],
        focus: MenuBarPoolFocus,
        mode: QuotaDisplayMode
    ) -> Double {
        sparkRingRatioIfAvailable(snapshots: snapshots, focus: focus, mode: mode) ?? 0.0
    }

    /// Computes the Menu Bar Spark Ring ratio when at least one valid snapshot (`.isHealthy || .stale`)
    /// exists for `focus`; returns `nil` when no valid snapshot is available.
    public static func sparkRingRatioIfAvailable(
        snapshots: [QuotaSnapshot],
        focus: MenuBarPoolFocus,
        mode: QuotaDisplayMode
    ) -> Double? {
        let validSnapshots = snapshots.filter { snapshot in
            snapshot.dataSource.isHealthy || snapshot.dataSource == .stale
        }
        let targetService: PoolKind
        let selectWindow: (QuotaSnapshot) -> QuotaWindow
        switch focus {
        case .geminiFiveHour:
            targetService = .gemini
            selectWindow = \.fiveHour
        case .geminiWeekly:
            targetService = .gemini
            selectWindow = \.weekly
        case .antigravityFiveHour:
            targetService = .antigravity
            selectWindow = \.fiveHour
        case .antigravityWeekly:
            targetService = .antigravity
            selectWindow = \.weekly
        }

        let filtered = validSnapshots.filter { $0.service == targetService }
        guard !filtered.isEmpty else { return nil }

        let ratios = filtered.map { displayRatio(remainingRatio: selectWindow($0).remainingRatio, mode: mode) }
        switch mode {
        case .remaining:
            return ratios.min()
        case .used:
            return ratios.max()
        }
    }

    /// Formats the Menu Bar Spark Ring integer percentage (e.g. `"78%"`) when enabled and valid;
    /// returns `nil` if `showMenuBarPercentage` is false or no valid snapshot exists for `menuBarFocus`.
    public static func menuBarPercentageText(bundle: QuotaSnapshotBundle) -> String? {
        guard bundle.preferences.syncCloudQuotas,
              bundle.preferences.showMenuBarPercentage,
              let ratio = sparkRingRatioIfAvailable(
                snapshots: bundle.allSnapshots,
                focus: bundle.preferences.menuBarFocus,
                mode: bundle.preferences.displayMode
              ) else {
            return nil
        }
        return TokenFormatter.formatPercent(ratio)
    }

    /// Chooses which window countdown to show beneath Style A dual rings.
    /// Defaults to 5H reset countdown unless 5H is unconsumed or already elapsed while weekly resets sooner/valid.
    public static func preferredCountdownWindow(
        fiveHour: QuotaWindow,
        weekly: QuotaWindow,
        at date: Date = Date()
    ) -> QuotaWindow {
        let fiveHourRemaining = fiveHour.remainingTime(at: date)
        let weeklyRemaining = weekly.remainingTime(at: date)
        if fiveHour.isUnconsumed && weeklyRemaining > 0 && weeklyRemaining < fiveHourRemaining {
            return weekly
        }
        return fiveHour
    }
}
