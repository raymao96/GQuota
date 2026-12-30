import Foundation

/// Presentation-only resolution for a service's latest weekly reset display
/// (prefers persisted recorded events and falls back to cycle inference without mutating storage).
public enum WeeklyResetDisplayResolution: Equatable, Sendable {
    case recorded(QuotaResetEvent)
    case inferred(service: PoolKind, resetAt: Date)

    public var service: PoolKind {
        switch self {
        case .recorded(let event): return event.service
        case .inferred(let service, _): return service
        }
    }

    public var timestamp: Date {
        switch self {
        case .recorded(let event): return event.detectedAt
        case .inferred(_, let resetAt): return resetAt
        }
    }

    public var isInferred: Bool {
        if case .inferred = self { return true }
        return false
    }
}

/// Presentation-only entry for the Reset Event Timeline (persisted events plus optional inferred weekly start).
public enum ResetTimelineEntry: Equatable, Sendable, Identifiable {
    case recorded(QuotaResetEvent)
    case inferredWeekly(service: PoolKind, resetAt: Date)

    public var id: String {
        switch self {
        case .recorded(let event):
            return "recorded-\(event.id.uuidString)"
        case .inferredWeekly(let service, let resetAt):
            return "inferred-\(service.rawValue)-\(Int64(resetAt.timeIntervalSince1970.rounded()))"
        }
    }

    public var service: PoolKind {
        switch self {
        case .recorded(let event): return event.service
        case .inferredWeekly(let service, _): return service
        }
    }

    public var window: QuotaWindowKind {
        switch self {
        case .recorded(let event): return event.window
        case .inferredWeekly: return .weekly
        }
    }

    public var timestamp: Date {
        switch self {
        case .recorded(let event): return event.detectedAt
        case .inferredWeekly(_, let resetAt): return resetAt
        }
    }

    public var isInferred: Bool {
        if case .inferredWeekly = self { return true }
        return false
    }
}

/// Detects quota reset events by comparing adjacent `QuotaHistorySample` snapshots
/// and distinguishing scheduled cycle resets (±10 min tolerance) from unexpected early refills.
public enum QuotaResetDetector {
    /// Minimum remaining ratio increase required to treat a transition as a reset (`+15%`).
    public static let defaultMinimumRatioJump: Double = 0.15
    /// Grace tolerance around `expectedResetAt` (`±10 minutes`).
    public static let defaultExpectedTolerance: TimeInterval = 10 * 60
    /// Tolerance within which `resetAt` is considered unrolled (same cycle anchor).
    public static let anchorUnchangedTolerance: TimeInterval = 3600
    /// Minimum remaining duration expected immediately after a genuine weekly reset (6.5 days).
    public static let weeklyMinimumCycleInterval: TimeInterval = 6.5 * 86_400
    /// Grace window after a weekly cycle start during which a delayed first observation
    /// (e.g. after sleep or polling delay) is still treated as a scheduled cycle reset (12 hours).
    public static let weeklyCycleStartDetectionGrace: TimeInterval = 12 * 3600
    /// Minimum remaining duration expected immediately after a genuine 5-hour reset (4.5 hours).
    public static let fiveHourMinimumCycleInterval: TimeInterval = 4.5 * 3600
    /// Cooldown window within which repeated `.unexpected` `.weekly` refill detections for the same
    /// service (e.g. transient cache/API bounce right after a global refill) are collapsed into the earliest event (4 hours).
    public static let unexpectedWeeklyDeduplicationInterval: TimeInterval = 4 * 3600

    public static func detectResets(
        previous: QuotaHistorySample?,
        current: QuotaHistorySample,
        minimumRatioJump: Double = defaultMinimumRatioJump,
        expectedTolerance: TimeInterval = defaultExpectedTolerance,
        recentResetEvents: [QuotaResetEvent] = []
    ) -> [QuotaResetEvent] {
        guard let previous else { return [] }
        let elapsed = current.timestamp.timeIntervalSince(previous.timestamp)
        guard elapsed > 0 else { return [] }

        var events: [QuotaResetEvent] = []
        for service in PoolKind.allCases {
            let prevSource = previous.dataSource(for: service)
            let currSource = current.dataSource(for: service)
            let switchedSource: Bool = {
                guard let prevSource, let currSource else { return false }
                guard prevSource != .stale, currSource != .stale else { return false }
                return prevSource != currSource
            }()

            for window in QuotaWindowKind.allCases {
                guard let prevRatio = previous.remainingRatio(for: service, window: window),
                      let currRatio = current.remainingRatio(for: service, window: window) else {
                    continue
                }

                guard currRatio - prevRatio >= minimumRatioJump else {
                    continue
                }

                let expectedResetAt = previous.resetAt(for: service, window: window)
                let currentResetAt = current.resetAt(for: service, window: window)
                let cycleDuration = window == .fiveHour ? QuotaWindow.fiveHourDuration : QuotaWindow.weeklyDuration
                let minimumRemainingCycle = window == .fiveHour ? fiveHourMinimumCycleInterval : weeklyMinimumCycleInterval
                let crossedFullCycleGap = elapsed >= cycleDuration
                let hasStaleExpectedReset = expectedResetAt.map { $0 <= previous.timestamp } ?? false

                // Layer 1 (highest priority): resetAt anchor did not roll (< 1h drift) and is still in the future.
                // Unaffected by switchedSource or long sleep gaps.
                let anchorUnchanged: Bool = {
                    guard let prevResetAt = expectedResetAt, let currResetAt = currentResetAt else { return false }
                    return abs(currResetAt.timeIntervalSince(prevResetAt)) < anchorUnchangedTolerance
                        && currResetAt > current.timestamp.addingTimeInterval(expectedTolerance)
                }()

                // Layer 2: current resetAt is still in the future but remaining cycle duration is clearly shorter than a full cycle.
                let remainingCycleTooShort: Bool = {
                    guard let currResetAt = currentResetAt, !crossedFullCycleGap else { return false }
                    let remaining = currResetAt.timeIntervalSince(current.timestamp)
                    return remaining > expectedTolerance && remaining < minimumRemainingCycle
                }()

                // Layer 3: weekly historical guard — previous scheduled weekly reset was < 6.5 days ago.
                // A mid-cycle refill (< 6.5 days into a user's personal 7-day cycle) is always unexpected,
                // even if the upstream API temporarily reports `resetAt ≈ now + 7d` while unconsumed at 100%.
                let withinRecentWeeklyCycle: Bool = {
                    guard window == .weekly else { return false }
                    guard let lastScheduledWeekly = recentResetEvents
                        .filter({
                            $0.service == service
                                && $0.window == .weekly
                                && $0.kind == .scheduled
                                && $0.detectedAt <= current.timestamp
                        })
                        .max(by: { $0.detectedAt < $1.detectedAt }) else {
                        return false
                    }
                    let sinceLast = current.timestamp.timeIntervalSince(lastScheduledWeekly.detectedAt)
                    return sinceLast < weeklyMinimumCycleInterval
                }()

                let kind: QuotaResetEventKind
                if anchorUnchanged || remainingCycleTooShort || withinRecentWeeklyCycle {
                    kind = .unexpected
                } else if let expectedResetAt,
                          !switchedSource,
                          !crossedFullCycleGap,
                          !hasStaleExpectedReset {
                    // Within ±10 minutes of expectedResetAt OR past the expected reset timestamp -> scheduled reset.
                    // Significantly earlier than expectedResetAt - 10 minutes -> unexpected early refill.
                    if current.timestamp >= expectedResetAt.addingTimeInterval(-expectedTolerance) {
                        kind = .scheduled
                    } else {
                        kind = .unexpected
                    }
                } else {
                    // Conservative guard: never misclassify missing expectedResetAt, source switches,
                    // expired expected timestamps, or multi-cycle sampling gaps as unexpected refills.
                    kind = .scheduled
                }

                events.append(QuotaResetEvent(
                    service: service,
                    window: window,
                    detectedAt: current.timestamp,
                    previousRemainingRatio: prevRatio,
                    newRemainingRatio: currRatio,
                    expectedResetAt: expectedResetAt,
                    kind: kind
                ))
            }
        }
        return events
    }

    /// Idempotently and bidirectionally reconciles historical `.weekly` reset events,
    /// correcting both misclassified `.scheduled` mid-cycle refills and delayed-polling
    /// `.unexpected` false positives, while preserving original `id`, `detectedAt`, and ratios.
    public static func reconcileHistoricalWeeklyEvents(
        _ events: [QuotaResetEvent],
        currentBundle: QuotaSnapshotBundle? = nil,
        referenceDate: Date = Date(),
        expectedTolerance: TimeInterval = defaultExpectedTolerance
    ) -> [QuotaResetEvent] {
        guard !events.isEmpty else { return events }

        let chronological = events.sorted { lhs, rhs in
            if lhs.detectedAt != rhs.detectedAt {
                return lhs.detectedAt < rhs.detectedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var lastConfirmedScheduledWeekly: [PoolKind: Date] = [:]
        var lastConfirmedUnexpectedWeekly: [PoolKind: Date] = [:]
        var reconciled: [QuotaResetEvent] = []
        reconciled.reserveCapacity(chronological.count)

        func appendUnexpectedIfNotDuplicate(_ event: QuotaResetEvent) {
            if let prevUnexpected = lastConfirmedUnexpectedWeekly[event.service],
               event.detectedAt.timeIntervalSince(prevUnexpected) < unexpectedWeeklyDeduplicationInterval {
                return
            }
            lastConfirmedUnexpectedWeekly[event.service] = event.detectedAt
            reconciled.append(event)
        }

        for event in chronological {
            guard event.window == .weekly else {
                reconciled.append(event)
                continue
            }

            let isBeforeExpectedReset: Bool = {
                guard let expected = event.expectedResetAt else { return false }
                return event.detectedAt < expected.addingTimeInterval(-expectedTolerance)
            }()

            let isTooSoonAfterPreviousScheduled: Bool = {
                guard let prev = lastConfirmedScheduledWeekly[event.service] else { return false }
                return event.detectedAt.timeIntervalSince(prev) < weeklyMinimumCycleInterval
            }()

            let cycleClassification: (inStartGrace: Bool, isMidCycle: Bool) = {
                guard let bundle = currentBundle else { return (false, false) }
                let snapshot = bundle.snapshot(for: event.service)
                guard snapshot.dataSource.isHealthy || snapshot.dataSource == .stale else { return (false, false) }
                let cycleEnd = snapshot.weekly.resetAt
                guard cycleEnd > referenceDate else { return (false, false) }
                let cycleStart = cycleEnd.addingTimeInterval(-QuotaWindow.weeklyDuration)
                let inStartGrace = event.detectedAt >= cycleStart.addingTimeInterval(-expectedTolerance)
                    && event.detectedAt <= cycleStart.addingTimeInterval(weeklyCycleStartDetectionGrace)
                if inStartGrace {
                    let hasEarlierScheduledInCurrentCycle: Bool = {
                        guard let prev = lastConfirmedScheduledWeekly[event.service] else { return false }
                        return prev >= cycleStart.addingTimeInterval(-expectedTolerance)
                            && prev < cycleEnd.addingTimeInterval(-anchorUnchangedTolerance)
                    }()
                    return (true, hasEarlierScheduledInCurrentCycle)
                }
                let isMidCycle = event.detectedAt > cycleStart.addingTimeInterval(weeklyCycleStartDetectionGrace)
                    && event.detectedAt < cycleEnd.addingTimeInterval(-anchorUnchangedTolerance)
                return (false, isMidCycle)
            }()

            let isMidCurrentCycle = cycleClassification.isMidCycle

            if event.kind == .scheduled {
                if isBeforeExpectedReset || isTooSoonAfterPreviousScheduled || isMidCurrentCycle {
                    appendUnexpectedIfNotDuplicate(QuotaResetEvent(
                        id: event.id,
                        service: event.service,
                        window: event.window,
                        detectedAt: event.detectedAt,
                        previousRemainingRatio: event.previousRemainingRatio,
                        newRemainingRatio: event.newRemainingRatio,
                        expectedResetAt: event.expectedResetAt,
                        kind: .unexpected
                    ))
                } else {
                    lastConfirmedScheduledWeekly[event.service] = event.detectedAt
                    reconciled.append(event)
                }
            } else {
                let hasPassedExpectedReset: Bool = {
                    guard let expected = event.expectedResetAt else { return false }
                    return event.detectedAt >= expected.addingTimeInterval(-expectedTolerance)
                }()
                let isFullCycleAfterPreviousScheduled: Bool = {
                    guard let prev = lastConfirmedScheduledWeekly[event.service] else { return false }
                    return event.detectedAt.timeIntervalSince(prev) >= weeklyMinimumCycleInterval
                }()
                let hasPositiveEvidence = hasPassedExpectedReset
                    || isFullCycleAfterPreviousScheduled
                    || cycleClassification.inStartGrace

                if !isBeforeExpectedReset
                    && !isTooSoonAfterPreviousScheduled
                    && !isMidCurrentCycle
                    && hasPositiveEvidence {
                    lastConfirmedScheduledWeekly[event.service] = event.detectedAt
                    reconciled.append(QuotaResetEvent(
                        id: event.id,
                        service: event.service,
                        window: event.window,
                        detectedAt: event.detectedAt,
                        previousRemainingRatio: event.previousRemainingRatio,
                        newRemainingRatio: event.newRemainingRatio,
                        expectedResetAt: event.expectedResetAt,
                        kind: .scheduled
                    ))
                } else {
                    appendUnexpectedIfNotDuplicate(event)
                }
            }
        }

        return reconciled.sorted { lhs, rhs in
            if lhs.detectedAt != rhs.detectedAt {
                return lhs.detectedAt > rhs.detectedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Selects the highest-priority reset event for the Overview summary footer:
    /// 1) Latest weekly reset event, 2) latest unexpected refill event, 3) latest 5H scheduled reset.
    public static func preferredSummaryEvent(from events: [QuotaResetEvent]) -> QuotaResetEvent? {
        guard !events.isEmpty else { return nil }
        if let latestWeekly = events.filter({ $0.window == .weekly }).max(by: { $0.detectedAt < $1.detectedAt }) {
            return latestWeekly
        }
        if let latestUnexpected = events.filter({ $0.kind == .unexpected }).max(by: { $0.detectedAt < $1.detectedAt }) {
            return latestUnexpected
        }
        return events.max(by: { $0.detectedAt < $1.detectedAt })
    }

    /// Returns the latest scheduled `.weekly` reset event for the specified service,
    /// ignoring `.fiveHour` and `.unexpected` mid-cycle refill events.
    public static func latestWeeklyResetEvent(
        for service: PoolKind,
        from events: [QuotaResetEvent]
    ) -> QuotaResetEvent? {
        events
            .filter { $0.service == service && $0.window == .weekly && $0.kind == .scheduled }
            .max(by: { $0.detectedAt < $1.detectedAt })
    }

    /// Returns the latest `.weekly` reset events independently for both Gemini and Antigravity.
    public static func latestWeeklyResetEvents(
        from events: [QuotaResetEvent]
    ) -> (gemini: QuotaResetEvent?, antigravity: QuotaResetEvent?) {
        (
            gemini: latestWeeklyResetEvent(for: .gemini, from: events),
            antigravity: latestWeeklyResetEvent(for: .antigravity, from: events)
        )
    }

    /// Infers the previous weekly cycle start (`weekly.resetAt - 7 days`) for presentation-only fallback
    /// when no recorded `.weekly` reset event exists yet. Matches `WeeklyQuotaBurndownCalculator.buildSeries`.
    public static func inferredPreviousWeeklyResetAt(
        for snapshot: QuotaSnapshot,
        referenceDate: Date = Date()
    ) -> Date? {
        guard snapshot.dataSource.isHealthy || snapshot.dataSource == .stale else {
            return nil
        }
        guard snapshot.weekly.resetAt > referenceDate else {
            return nil
        }
        return snapshot.weekly.resetAt.addingTimeInterval(-QuotaWindow.weeklyDuration)
    }

    /// Resolves a single service's latest weekly reset for presentation: recorded `.weekly` event first,
    /// otherwise cycle-inferred weekly start when healthy/stale with a future `resetAt`.
    public static func resolvedLatestWeeklyReset(
        for service: PoolKind,
        from events: [QuotaResetEvent],
        snapshot: QuotaSnapshot,
        referenceDate: Date = Date()
    ) -> WeeklyResetDisplayResolution? {
        if let recorded = latestWeeklyResetEvent(for: service, from: events) {
            return .recorded(recorded)
        }
        if let inferredAt = inferredPreviousWeeklyResetAt(for: snapshot, referenceDate: referenceDate) {
            return .inferred(service: service, resetAt: inferredAt)
        }
        return nil
    }

    /// Resolves latest weekly reset entries independently for Gemini and Antigravity.
    public static func resolvedLatestWeeklyResets(
        from events: [QuotaResetEvent],
        bundle: QuotaSnapshotBundle,
        referenceDate: Date = Date()
    ) -> (gemini: WeeklyResetDisplayResolution?, antigravity: WeeklyResetDisplayResolution?) {
        (
            gemini: resolvedLatestWeeklyReset(
                for: .gemini,
                from: events,
                snapshot: bundle.gemini,
                referenceDate: referenceDate
            ),
            antigravity: resolvedLatestWeeklyReset(
                for: .antigravity,
                from: events,
                snapshot: bundle.antigravity,
                referenceDate: referenceDate
            )
        )
    }

    /// Combines recorded `.weekly` `QuotaResetEvent` entries within `range` with presentation-only inferred `.weekly` cycle starts
    /// for services lacking a recorded `.weekly` event in `range`, sorted newest-first by `timestamp`.
    /// `.fiveHour` events are excluded so high-frequency 5-hour resets never crowd out weekly resets.
    public static func resolvedTimelineEntries(
        from events: [QuotaResetEvent],
        bundle: QuotaSnapshotBundle,
        range: UsageDateRangeFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ResetTimelineEntry] {
        let rangeStart = range.startDate(referenceDate: referenceDate, calendar: calendar)
        let upperBound = referenceDate.addingTimeInterval(60)

        let weeklyEventsInRange = events.filter { event in
            guard event.window == .weekly else { return false }
            if let rangeStart, event.detectedAt < rangeStart { return false }
            return event.detectedAt <= upperBound
        }

        var entries: [ResetTimelineEntry] = weeklyEventsInRange.map { .recorded($0) }

        for service in PoolKind.allCases {
            let hasRecordedWeekly = weeklyEventsInRange.contains { $0.service == service }
            guard !hasRecordedWeekly else { continue }
            if let inferredAt = inferredPreviousWeeklyResetAt(
                for: bundle.snapshot(for: service),
                referenceDate: referenceDate
            ) {
                entries.append(.inferredWeekly(service: service, resetAt: inferredAt))
            }
        }

        return entries.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp > rhs.timestamp
            }
            if lhs.isInferred != rhs.isInferred {
                return !lhs.isInferred
            }
            if lhs.service != rhs.service {
                return lhs.service.rawValue < rhs.service.rawValue
            }
            return lhs.id < rhs.id
        }
    }

    /// Formats a reset event timestamp as `MM/dd HH:mm` in the supplied calendar/timezone.
    public static func formatSummaryTimestamp(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: date)
    }
}
