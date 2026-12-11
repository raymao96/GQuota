import Foundation

/// Maintains up to 20 rolling 5-hour quota samples (`remainingRatio`) for Sparkline rendering.
public struct RollingTrendSampler: Sendable {
    public static let maxSampleCount = 20
    public static let defaultWindowDuration: TimeInterval = QuotaWindow.fiveHourDuration

    public struct Sample: Codable, Equatable, Sendable {
        public let timestamp: Date
        public let remainingRatio: Double

        public init(timestamp: Date, remainingRatio: Double) {
            self.timestamp = timestamp
            self.remainingRatio = QuotaWindow.clamp(remainingRatio)
        }
    }

    public private(set) var samples: [Sample]
    public let windowDuration: TimeInterval
    public let maxCount: Int

    public init(
        samples: [Sample] = [],
        windowDuration: TimeInterval = RollingTrendSampler.defaultWindowDuration,
        maxCount: Int = RollingTrendSampler.maxSampleCount
    ) {
        self.windowDuration = max(60, windowDuration)
        self.maxCount = max(1, maxCount)
        self.samples = samples
    }

    /// Appends a new sample, drops entries older than `windowDuration`, and caps total points to `maxCount`.
    public mutating func record(remainingRatio: Double, at timestamp: Date = Date()) {
        let cutoff = timestamp.addingTimeInterval(-windowDuration)
        samples = samples
            .filter { $0.timestamp >= cutoff && $0.timestamp <= timestamp }
            .sorted { $0.timestamp < $1.timestamp }

        samples.append(Sample(timestamp: timestamp, remainingRatio: remainingRatio))

        if samples.count > maxCount {
            samples = Array(samples.suffix(maxCount))
        }
    }

    /// Normalized `remainingRatio` array suitable for `QuotaSnapshot.trendPoints`.
    public var remainingTrendPoints: [Double] {
        samples.map(\.remainingRatio)
    }

    /// Converts stored `remainingRatio` trend points according to `QuotaDisplayMode`.
    public static func displayPoints(from remainingPoints: [Double], mode: QuotaDisplayMode) -> [Double] {
        remainingPoints.map { PaceCalculator.displayRatio(remainingRatio: $0, mode: mode) }
    }
}
