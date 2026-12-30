import Foundation

/// Daily cumulative API value point for the Monthly Break-Even ROI chart.
public struct MonthlyBreakEvenPoint: Equatable, Sendable, Identifiable {
    public var id: String { dateKey }
    public let dateKey: String
    public let dayNumber: Int
    public let dailyCostUSD: Double
    public let cumulativeCostUSD: Double

    public init(
        dateKey: String,
        dayNumber: Int,
        dailyCostUSD: Double,
        cumulativeCostUSD: Double
    ) {
        self.dateKey = dateKey
        self.dayNumber = dayNumber
        self.dailyCostUSD = max(0, dailyCostUSD)
        self.cumulativeCostUSD = max(0, cumulativeCostUSD)
    }
}

/// Summary metrics comparing cumulative API value against the subscription fee for the active window.
public struct MonthlyBreakEvenSummary: Equatable, Sendable {
    public let points: [MonthlyBreakEvenPoint]
    public let currentCumulativeUSD: Double
    public let monthlyFeeUSD: Double
    public let roiMultiple: Double?
    public let breakEvenDateKey: String?
    public let breakEvenDayNumber: Int?
    public let periodDays: Int
    public let remainingToBreakEvenUSD: Double

    public init(
        points: [MonthlyBreakEvenPoint],
        currentCumulativeUSD: Double,
        monthlyFeeUSD: Double,
        roiMultiple: Double?,
        breakEvenDateKey: String?,
        breakEvenDayNumber: Int? = nil,
        periodDays: Int = 30,
        remainingToBreakEvenUSD: Double
    ) {
        self.points = points
        self.currentCumulativeUSD = max(0, currentCumulativeUSD)
        self.monthlyFeeUSD = max(0, monthlyFeeUSD)
        self.roiMultiple = roiMultiple
        self.breakEvenDateKey = breakEvenDateKey
        self.breakEvenDayNumber = breakEvenDayNumber
        self.periodDays = max(1, periodDays)
        self.remainingToBreakEvenUSD = max(0, remainingToBreakEvenUSD)
    }
}

public enum MonthlyBreakEvenCalculator {
    /// Builds day-by-day cumulative estimated API value from day 1 through `referenceDate`'s day of month.
    public static func buildSummary(
        dailyBuckets: [DailyUsageBucket],
        monthlyFeeUSD: Double,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> MonthlyBreakEvenSummary {
        let safeFee = monthlyFeeUSD.isFinite ? max(0, monthlyFeeUSD) : 0
        let year = calendar.component(.year, from: referenceDate)
        let month = calendar.component(.month, from: referenceDate)
        let currentDay = max(1, calendar.component(.day, from: referenceDate))

        let monthPrefix = String(format: "%04d-%02d-", year, month)
        var costByDateKey: [String: Double] = [:]
        for bucket in dailyBuckets where bucket.dateKey.hasPrefix(monthPrefix) {
            costByDateKey[bucket.dateKey, default: 0] += max(0, bucket.estimatedCostUSD)
        }

        var points: [MonthlyBreakEvenPoint] = []
        points.reserveCapacity(currentDay)
        var cumulative = 0.0
        var breakEvenDateKey: String?
        var breakEvenDayNumber: Int?

        for day in 1...currentDay {
            let key = String(format: "%04d-%02d-%02d", year, month, day)
            let dailyCost = costByDateKey[key] ?? 0
            cumulative += dailyCost
            if safeFee > 0, breakEvenDateKey == nil, cumulative >= safeFee {
                breakEvenDateKey = key
                breakEvenDayNumber = day
            }
            points.append(MonthlyBreakEvenPoint(
                dateKey: key,
                dayNumber: day,
                dailyCostUSD: dailyCost,
                cumulativeCostUSD: cumulative
            ))
        }

        let roi: Double? = safeFee > 0 ? (cumulative / safeFee) : nil
        let remaining = safeFee > 0 ? max(0, safeFee - cumulative) : 0
        return MonthlyBreakEvenSummary(
            points: points,
            currentCumulativeUSD: cumulative,
            monthlyFeeUSD: safeFee,
            roiMultiple: roi,
            breakEvenDateKey: breakEvenDateKey,
            breakEvenDayNumber: breakEvenDayNumber,
            periodDays: currentDay,
            remainingToBreakEvenUSD: remaining
        )
    }

    /// Builds day-by-day cumulative estimated API value across the selected rolling window (`7D / 30D / 90D`),
    /// scaling the monthly subscription fee pro-rata (`monthlyFeeUSD * days / 30`).
    public static func buildRollingSummary(
        dailyBuckets: [DailyUsageBucket],
        monthlyFeeUSD: Double,
        range: UsageDateRangeFilter,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> MonthlyBreakEvenSummary {
        let safeMonthlyFee = monthlyFeeUSD.isFinite ? max(0, monthlyFeeUSD) : 0
        let days = max(1, range.dayCount ?? 90)
        let periodFee = safeMonthlyFee * (Double(days) / 30.0)

        let dayFmt = DateFormatter()
        dayFmt.calendar = calendar
        dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.timeZone = calendar.timeZone
        dayFmt.dateFormat = "yyyy-MM-dd"

        var costByDateKey: [String: Double] = [:]
        for bucket in dailyBuckets {
            costByDateKey[bucket.dateKey, default: 0] += max(0, bucket.estimatedCostUSD)
        }

        let startOfToday = calendar.startOfDay(for: referenceDate)
        let startDate = calendar.date(byAdding: .day, value: -(days - 1), to: startOfToday) ?? startOfToday

        var points: [MonthlyBreakEvenPoint] = []
        points.reserveCapacity(days)
        var cumulative = 0.0
        var breakEvenDateKey: String?
        var breakEvenDayNumber: Int?

        for offset in 0..<days {
            let date = calendar.date(byAdding: .day, value: offset, to: startDate) ?? startDate
            let key = dayFmt.string(from: date)
            let dayNum = offset + 1
            let dailyCost = costByDateKey[key] ?? 0
            cumulative += dailyCost
            if periodFee > 0, breakEvenDateKey == nil, cumulative >= periodFee {
                breakEvenDateKey = key
                breakEvenDayNumber = dayNum
            }
            points.append(MonthlyBreakEvenPoint(
                dateKey: key,
                dayNumber: dayNum,
                dailyCostUSD: dailyCost,
                cumulativeCostUSD: cumulative
            ))
        }

        let roi: Double? = periodFee > 0 ? (cumulative / periodFee) : nil
        let remaining = periodFee > 0 ? max(0, periodFee - cumulative) : 0
        return MonthlyBreakEvenSummary(
            points: points,
            currentCumulativeUSD: cumulative,
            monthlyFeeUSD: periodFee,
            roiMultiple: roi,
            breakEvenDateKey: breakEvenDateKey,
            breakEvenDayNumber: breakEvenDayNumber,
            periodDays: days,
            remainingToBreakEvenUSD: remaining
        )
    }
}

/// Single point along the current 7-day weekly quota burndown curve.
public struct WeeklyBurndownPoint: Equatable, Sendable, Identifiable {
    public var id: TimeInterval { timestamp.timeIntervalSince1970 }
    public let timestamp: Date
    public let remainingRatio: Double

    public var remainingPercent: Double {
        remainingRatio * 100.0
    }

    public init(timestamp: Date, remainingRatio: Double) {
        self.timestamp = timestamp
        self.remainingRatio = QuotaWindow.clamp(remainingRatio)
    }
}

/// Continuous current-cycle 7-day weekly quota burndown series with uniform-pace baseline metrics.
public struct WeeklyBurndownSeries: Equatable, Sendable {
    public let service: PoolKind
    public let cycleStart: Date
    public let cycleEnd: Date
    public let effectiveStart: Date
    public let referenceDate: Date
    public let points: [WeeklyBurndownPoint]
    public let currentRemainingRatio: Double
    public let idealRemainingRatio: Double
    public let unexpectedRefillEvents: [QuotaResetEvent]

    public init(
        service: PoolKind,
        cycleStart: Date,
        cycleEnd: Date,
        effectiveStart: Date,
        referenceDate: Date,
        points: [WeeklyBurndownPoint],
        currentRemainingRatio: Double,
        idealRemainingRatio: Double,
        unexpectedRefillEvents: [QuotaResetEvent] = []
    ) {
        self.service = service
        self.cycleStart = cycleStart
        self.cycleEnd = cycleEnd
        self.effectiveStart = effectiveStart
        self.referenceDate = referenceDate
        self.points = points
        self.currentRemainingRatio = currentRemainingRatio
        self.idealRemainingRatio = idealRemainingRatio
        self.unexpectedRefillEvents = unexpectedRefillEvents
    }

    public var currentRemainingPercent: Double {
        currentRemainingRatio * 100.0
    }

    public var idealRemainingPercent: Double {
        idealRemainingRatio * 100.0
    }

    /// Percentage-point delta between actual remaining quota and ideal uniform pace (`actual - ideal`).
    /// Positive means headroom; negative means burning faster than uniform pace.
    public var paceDeltaPercent: Double {
        currentRemainingPercent - idealRemainingPercent
    }

    public func idealRemainingRatio(at date: Date) -> Double {
        WeeklyQuotaBurndownCalculator.idealRemainingRatio(
            at: date,
            cycleStart: cycleStart,
            cycleEnd: cycleEnd
        )
    }

    public func idealRemainingPercent(at date: Date) -> Double {
        idealRemainingRatio(at: date) * 100.0
    }
}

/// Builds a continuous single-cycle 7-day weekly quota burndown curve anchored to `100%` at `effectiveStart`
/// and to the live snapshot's weekly remaining ratio at `referenceDate`.
public enum WeeklyQuotaBurndownCalculator {
    /// Linear uniform-pace remaining ratio descending from `1.0` at `cycleStart` to `0.0` at `cycleEnd`.
    public static func idealRemainingRatio(
        at date: Date,
        cycleStart: Date,
        cycleEnd: Date
    ) -> Double {
        let totalDuration = cycleEnd.timeIntervalSince(cycleStart)
        guard totalDuration > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(cycleStart)
        return QuotaWindow.clamp(1.0 - (elapsed / totalDuration))
    }

    /// Resolves the active 7-day weekly cycle `(cycleStart, cycleEnd)` for `service`.
    /// An unexpected mid-cycle refill (e.g. a global bonus refill to 100%) never restarts the user's
    /// personal 7-day cycle; if the live snapshot temporarily reports a pushed-out `resetAt` (such as
    /// `now + 7d` while unconsumed at 100%), this anchors the cycle to the user's own scheduled
    /// weekly reset (or pre-refill `expectedResetAt` / sample anchor) instead.
    public static func resolveCycleBounds(
        for service: PoolKind,
        currentSnapshot: QuotaSnapshot,
        quotaSamples: [QuotaHistorySample],
        resetEvents: [QuotaResetEvent],
        referenceDate: Date = Date()
    ) -> (cycleStart: Date, cycleEnd: Date)? {
        guard currentSnapshot.dataSource.isHealthy || currentSnapshot.dataSource == .stale else {
            return nil
        }
        let snapshotCycleEnd = currentSnapshot.weekly.resetAt
        guard snapshotCycleEnd > referenceDate else {
            return nil
        }

        let tolerance = QuotaResetDetector.anchorUnchangedTolerance
        let grace = QuotaResetDetector.weeklyCycleStartDetectionGrace

        // 1. Prefer the user's own latest confirmed `.scheduled` `.weekly` reset for this service
        //    when its 7-day cycle still covers `referenceDate`.
        if let latestScheduled = resetEvents
            .filter({
                $0.service == service
                    && $0.window == .weekly
                    && $0.kind == .scheduled
                    && $0.detectedAt <= referenceDate
            })
            .max(by: { lhs, rhs in
                if lhs.detectedAt != rhs.detectedAt {
                    return lhs.detectedAt < rhs.detectedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }) {
            let detectedCycleEnd = latestScheduled.detectedAt.addingTimeInterval(QuotaWindow.weeklyDuration)
            if detectedCycleEnd > referenceDate {
                // If the live snapshot's `resetAt` has NOT been pushed past `detectedCycleEnd + tolerance`,
                // trust the live snapshot directly and never fall through to Step 2 or let a coarse/drifted
                // `expectedResetAt` pull the cycle backward (e.g. from 12/27–01/03 to 12/26–01/02).
                if snapshotCycleEnd <= detectedCycleEnd.addingTimeInterval(tolerance) {
                    return (
                        cycleStart: snapshotCycleEnd.addingTimeInterval(-QuotaWindow.weeklyDuration),
                        cycleEnd: snapshotCycleEnd
                    )
                }

                let scheduledStart: Date = {
                    if let expected = latestScheduled.expectedResetAt,
                       latestScheduled.detectedAt >= expected.addingTimeInterval(-QuotaResetDetector.defaultExpectedTolerance),
                       latestScheduled.detectedAt <= expected.addingTimeInterval(grace) {
                        return expected
                    }
                    return latestScheduled.detectedAt
                }()
                let scheduledEnd = scheduledStart.addingTimeInterval(QuotaWindow.weeklyDuration)

                // If an unexpected refill in this cycle captured the exact pre-refill `expectedResetAt`
                // consistent with this cycle, prefer that exact server timestamp.
                if let refinedEnd = resetEvents
                    .filter({
                        $0.service == service
                            && $0.window == .weekly
                            && $0.kind == .unexpected
                            && $0.detectedAt > scheduledStart
                            && $0.detectedAt <= referenceDate
                    })
                    .sorted(by: { $0.detectedAt > $1.detectedAt })
                    .compactMap(\.expectedResetAt)
                    .first(where: {
                        $0 > referenceDate
                            && $0 >= scheduledEnd.addingTimeInterval(-grace)
                            && $0 <= detectedCycleEnd.addingTimeInterval(tolerance)
                    }) {
                    return (
                        cycleStart: refinedEnd.addingTimeInterval(-QuotaWindow.weeklyDuration),
                        cycleEnd: refinedEnd
                    )
                }
                return (cycleStart: scheduledStart, cycleEnd: scheduledEnd)
            }
        }

        // 2. Fallback when no prior `.scheduled` weekly reset was recorded yet (e.g. fresh install mid-cycle),
        //    but a recent `.unexpected` weekly refill pushed `snapshotCycleEnd` past the pre-refill anchor.
        if let latestUnexpected = resetEvents
            .filter({
                $0.service == service
                    && $0.window == .weekly
                    && $0.kind == .unexpected
                    && $0.detectedAt <= referenceDate
                    && referenceDate.timeIntervalSince($0.detectedAt) < QuotaWindow.weeklyDuration
            })
            .max(by: { lhs, rhs in
                if lhs.detectedAt != rhs.detectedAt {
                    return lhs.detectedAt < rhs.detectedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }) {
            if let expectedEnd = latestUnexpected.expectedResetAt,
               expectedEnd > referenceDate,
               snapshotCycleEnd > expectedEnd.addingTimeInterval(tolerance) {
                return (
                    cycleStart: expectedEnd.addingTimeInterval(-QuotaWindow.weeklyDuration),
                    cycleEnd: expectedEnd
                )
            }

            if let preRefillResetAt = quotaSamples
                .filter({
                    $0.timestamp < latestUnexpected.detectedAt
                        && referenceDate.timeIntervalSince($0.timestamp) < QuotaWindow.weeklyDuration
                })
                .sorted(by: { $0.timestamp > $1.timestamp })
                .compactMap({ $0.resetAt(for: service, window: .weekly) })
                .first(where: {
                    $0 > referenceDate
                        && snapshotCycleEnd > $0.addingTimeInterval(tolerance)
                }) {
                return (
                    cycleStart: preRefillResetAt.addingTimeInterval(-QuotaWindow.weeklyDuration),
                    cycleEnd: preRefillResetAt
                )
            }
        }

        // 3. Normal case: trust the live snapshot's `weekly.resetAt`.
        return (
            cycleStart: snapshotCycleEnd.addingTimeInterval(-QuotaWindow.weeklyDuration),
            cycleEnd: snapshotCycleEnd
        )
    }

    /// Builds the burndown series for `service` in its current 7-day weekly cycle, or returns `nil`
    /// when unauthenticated, degraded (`.parseError`), or missing a valid future `resetAt`.
    public static func buildSeries(
        for service: PoolKind,
        currentSnapshot: QuotaSnapshot,
        quotaSamples: [QuotaHistorySample],
        resetEvents: [QuotaResetEvent],
        referenceDate: Date = Date()
    ) -> WeeklyBurndownSeries? {
        guard let bounds = resolveCycleBounds(
            for: service,
            currentSnapshot: currentSnapshot,
            quotaSamples: quotaSamples,
            resetEvents: resetEvents,
            referenceDate: referenceDate
        ) else {
            return nil
        }

        let cycleStart = bounds.cycleStart
        let cycleEnd = bounds.cycleEnd
        let latestWeeklyResetAt = resetEvents
            .filter { event in
                event.service == service
                    && event.window == .weekly
                    && event.kind == .scheduled
                    && event.detectedAt > cycleStart
                    && event.detectedAt <= referenceDate
            }
            .map(\.detectedAt)
            .max()
        let effectiveStart = min(referenceDate, max(cycleStart, latestWeeklyResetAt ?? cycleStart))
        let unexpectedRefills = resetEvents
            .filter { event in
                event.service == service
                    && event.window == .weekly
                    && event.kind == .unexpected
                    && event.detectedAt > effectiveStart
                    && event.detectedAt <= referenceDate
            }
            .sorted { $0.detectedAt < $1.detectedAt }

        let filteredSamples: [(timestamp: Date, remainingRatio: Double)] = quotaSamples
            .compactMap { sample in
                guard sample.timestamp >= effectiveStart, sample.timestamp <= referenceDate else {
                    return nil
                }
                if let source = sample.dataSource(for: service),
                   source == .authRequired || source == .parseError {
                    return nil
                }
                guard let ratio = sample.remainingRatio(for: service, window: .weekly),
                      ratio.isFinite else {
                    return nil
                }
                return (timestamp: sample.timestamp, remainingRatio: QuotaWindow.clamp(ratio))
            }
            .sorted { $0.timestamp < $1.timestamp }

        let currentRatio = QuotaWindow.clamp(currentSnapshot.weekly.remainingRatio)
        var points: [WeeklyBurndownPoint] = []

        if effectiveStart >= referenceDate {
            points.append(WeeklyBurndownPoint(timestamp: referenceDate, remainingRatio: currentRatio))
        } else {
            points.append(WeeklyBurndownPoint(timestamp: effectiveStart, remainingRatio: 1.0))

            for sample in filteredSamples {
                let sinceStart = sample.timestamp.timeIntervalSince(effectiveStart)
                if sinceStart < 1.0 {
                    continue
                }
                if sinceStart <= 300.0 && sample.remainingRatio >= 0.995 {
                    continue
                }
                if referenceDate.timeIntervalSince(sample.timestamp) < 1.0 {
                    continue
                }
                let point = WeeklyBurndownPoint(timestamp: sample.timestamp, remainingRatio: sample.remainingRatio)
                if let last = points.last, sample.timestamp.timeIntervalSince(last.timestamp) < 1.0 {
                    points[points.count - 1] = point
                } else {
                    points.append(point)
                }
            }

            points.append(WeeklyBurndownPoint(timestamp: referenceDate, remainingRatio: currentRatio))
        }

        let idealNow = idealRemainingRatio(at: referenceDate, cycleStart: cycleStart, cycleEnd: cycleEnd)
        return WeeklyBurndownSeries(
            service: service,
            cycleStart: cycleStart,
            cycleEnd: cycleEnd,
            effectiveStart: effectiveStart,
            referenceDate: referenceDate,
            points: points,
            currentRemainingRatio: currentRatio,
            idealRemainingRatio: idealNow,
            unexpectedRefillEvents: unexpectedRefills
        )
    }
}
