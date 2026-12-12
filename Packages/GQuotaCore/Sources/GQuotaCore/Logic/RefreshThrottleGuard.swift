import Foundation

/// Enforces strict low-frequency background intervals, 60s manual cooldown, and immediate halt on 429 / auth failures.
public struct RefreshThrottleGuard: Sendable {
    public static let defaultBackgroundInterval: TimeInterval = 5 * 60
    public static let minBackgroundInterval: TimeInterval = 5 * 60
    public static let maxBackgroundInterval: TimeInterval = 60 * 60
    public static let manualCooldownDuration: TimeInterval = 60

    public enum BlockReason: Error, Equatable, Sendable {
        case manualCooldown(remainingSeconds: TimeInterval)
        case backgroundIntervalNotElapsed(remainingSeconds: TimeInterval)
        case rateLimitedHalted
        case authRequiredHalted
    }

    public private(set) var backgroundInterval: TimeInterval
    public private(set) var lastManualRefreshAt: Date?
    public private(set) var lastBackgroundRefreshAt: Date?
    public private(set) var autoRefreshHaltedReason: BlockReason?

    public init(backgroundInterval: TimeInterval = RefreshThrottleGuard.defaultBackgroundInterval) {
        self.backgroundInterval = Self.clampBackgroundInterval(backgroundInterval)
    }

    public mutating func updateBackgroundInterval(_ interval: TimeInterval) {
        self.backgroundInterval = Self.clampBackgroundInterval(interval)
    }

    public static func clampBackgroundInterval(_ interval: TimeInterval) -> TimeInterval {
        min(maxBackgroundInterval, max(minBackgroundInterval, interval))
    }

    /// Checks whether a manual refresh may proceed at `now`.
    public func canPerformManualRefresh(at now: Date = Date()) -> Result<Void, BlockReason> {
        if let lastManualRefreshAt {
            let elapsed = now.timeIntervalSince(lastManualRefreshAt)
            if elapsed < Self.manualCooldownDuration {
                return .failure(.manualCooldown(remainingSeconds: ceil(Self.manualCooldownDuration - elapsed)))
            }
        }
        return .success(())
    }

    /// Checks whether an automatic background refresh may proceed at `now`.
    public func canPerformBackgroundRefresh(at now: Date = Date()) -> Result<Void, BlockReason> {
        if let halted = autoRefreshHaltedReason {
            return .failure(halted)
        }
        if let lastBackgroundRefreshAt {
            let elapsed = now.timeIntervalSince(lastBackgroundRefreshAt)
            if elapsed < backgroundInterval {
                return .failure(.backgroundIntervalNotElapsed(remainingSeconds: ceil(backgroundInterval - elapsed)))
            }
        }
        return .success(())
    }

    /// Remaining manual cooldown seconds at `now` (0 if ready).
    public func manualCooldownRemaining(at now: Date = Date()) -> TimeInterval {
        switch canPerformManualRefresh(at: now) {
        case .success:
            return 0
        case .failure(.manualCooldown(let remaining)):
            return remaining
        case .failure:
            return 0
        }
    }

    public mutating func recordManualRefreshStarted(at now: Date = Date()) {
        lastManualRefreshAt = now
        lastBackgroundRefreshAt = now
    }

    public mutating func recordBackgroundRefreshStarted(at now: Date = Date()) {
        lastBackgroundRefreshAt = now
    }

    /// Immediately stops automatic background retries upon HTTP 429.
    public mutating func recordRateLimited() {
        autoRefreshHaltedReason = .rateLimitedHalted
    }

    /// Immediately stops automatic background retries upon expired session / re-auth demand.
    public mutating func recordAuthRequired() {
        autoRefreshHaltedReason = .authRequiredHalted
    }

    /// Clears halt flags after explicit re-authentication or successful recovery.
    public mutating func clearHalt() {
        autoRefreshHaltedReason = nil
    }
}
