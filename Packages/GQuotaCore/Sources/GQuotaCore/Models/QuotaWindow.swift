import Foundation

/// Represents a single quota window (e.g. 5-hour rolling or 7-day weekly) normalized by remaining ratio.
public struct QuotaWindow: Codable, Equatable, Sendable {
    public static let fiveHourDuration: TimeInterval = 5 * 3600
    public static let weeklyDuration: TimeInterval = 7 * 24 * 3600

    /// Remaining quota ratio in `[0.0, 1.0]`.
    public let remainingRatio: Double
    /// Timestamp when this quota window resets.
    public let resetAt: Date
    /// Total duration of the quota window in seconds (e.g. 18000 or 604800).
    public let windowDuration: TimeInterval

    public init(remainingRatio: Double, resetAt: Date, windowDuration: TimeInterval) {
        self.remainingRatio = Self.clamp(remainingRatio)
        self.resetAt = resetAt
        self.windowDuration = max(1, windowDuration)
    }

    /// Consumed quota ratio (`1.0 - remainingRatio`) in `[0.0, 1.0]`.
    public var usedRatio: Double {
        Self.clamp(1.0 - remainingRatio)
    }

    /// Window start timestamp derived from `resetAt - windowDuration`.
    public var windowStart: Date {
        resetAt.addingTimeInterval(-windowDuration)
    }

    /// Elapsed fraction of the window at `date` in `[0.0, 1.0]`.
    public func elapsedRatio(at date: Date) -> Double {
        let elapsed = date.timeIntervalSince(windowStart)
        return Self.clamp(elapsed / windowDuration)
    }

    /// Remaining fraction of the window time at `date` in `[0.0, 1.0]`.
    public func remainingTimeRatio(at date: Date) -> Double {
        Self.clamp(1.0 - elapsedRatio(at: date))
    }

    /// Remaining seconds until `resetAt` at `date` (clamped at 0).
    public func remainingTime(at date: Date) -> TimeInterval {
        max(0, resetAt.timeIntervalSince(date))
    }

    /// Whether no meaningful quota has been consumed yet.
    public var isUnconsumed: Bool {
        remainingRatio >= 0.999
    }

    public static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1.0, max(0.0, value))
    }
}
