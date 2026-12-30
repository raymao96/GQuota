import Foundation

/// Zero-dependency atomic JSON file store retaining at least 180 days of quota snapshots,
/// reset events, and session-level token usage records.
public final class UsageHistoryStore: @unchecked Sendable {
    public static let defaultRetentionDays = 180
    public static let defaultMinimumSampleInterval: TimeInterval = 5 * 60
    public static let defaultMinimumRatioDelta: Double = 0.01

    private let baseDirectoryURL: URL?
    private let retentionDays: Int
    private let minimumSampleInterval: TimeInterval
    private let minimumRatioDelta: Double
    private let lock = NSLock()

    private var cachedLatestSample: QuotaHistorySample?
    private var hasLoadedLatestSample = false
    private var cachedAllQuotaSamples: [QuotaHistorySample]?
    private var cachedAllResetEvents: [QuotaResetEvent]?
    private var cachedAllSessions: [SessionTokenRecord]?
    private var cachedFallbackDaily: [DailyUsageBucket]?

    public init(
        baseDirectoryURL: URL? = nil,
        retentionDays: Int = UsageHistoryStore.defaultRetentionDays,
        minimumSampleInterval: TimeInterval = UsageHistoryStore.defaultMinimumSampleInterval,
        minimumRatioDelta: Double = UsageHistoryStore.defaultMinimumRatioDelta
    ) {
        self.baseDirectoryURL = baseDirectoryURL
        self.retentionDays = max(1, retentionDays)
        self.minimumSampleInterval = max(0, minimumSampleInterval)
        self.minimumRatioDelta = max(0, minimumRatioDelta)
    }

    // MARK: - Directories

    public func resolvedBaseDirectoryURL() throws -> URL {
        if let baseDirectoryURL {
            return baseDirectoryURL
        }
        let root = try AppGroupSnapshotStore().storageDirectoryURL()
        return root.appendingPathComponent("UsageHistory", isDirectory: true)
    }

    private func samplesDirectoryURL() throws -> URL {
        try resolvedBaseDirectoryURL().appendingPathComponent("quota_samples", isDirectory: true)
    }

    private func sessionsDirectoryURL() throws -> URL {
        try resolvedBaseDirectoryURL().appendingPathComponent("sessions", isDirectory: true)
    }

    private func resetEventsFileURL() throws -> URL {
        try resolvedBaseDirectoryURL().appendingPathComponent("reset_events.json", isDirectory: false)
    }

    private func archiveDailyFallbackFileURL() throws -> URL {
        try resolvedBaseDirectoryURL().appendingPathComponent("archive_daily_fallback.json", isDirectory: false)
    }

    // MARK: - Quota Samples & Reset Events

    /// Returns the most recently persisted `QuotaHistorySample`, if any.
    public func latestQuotaSample() -> QuotaHistorySample? {
        lock.withLock {
            loadLatestSampleIfNeededLocked()
        }
    }

    /// Persists `sample` (and any `resetEvents`) only when throttling/deduplication rules allow:
    /// - First sample ever, OR
    /// - At least one reset event occurred, OR
    /// - Elapsed time since last sample >= `minimumSampleInterval` (5 min), OR
    /// - Any window remaining ratio changed by >= `minimumRatioDelta` (1%) or availability changed.
    @discardableResult
    public func recordQuotaSample(
        _ sample: QuotaHistorySample,
        resetEvents: [QuotaResetEvent] = [],
        calendar: Calendar = .current
    ) throws -> Bool {
        try lock.withLock {
            let previous = loadLatestSampleIfNeededLocked()
            let shouldWrite = shouldPersistSample(previous: previous, current: sample, resetEvents: resetEvents)

            if !resetEvents.isEmpty {
                try appendResetEventsLocked(resetEvents, referenceDate: sample.timestamp, calendar: calendar)
            }

            guard shouldWrite else { return false }

            let dir = try samplesDirectoryURL()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let monthKey = Self.monthFormatter(calendar: calendar).string(from: sample.timestamp)
            let fileURL = dir.appendingPathComponent("\(monthKey).json", isDirectory: false)

            var items = (try? loadArray(QuotaHistorySample.self, from: fileURL)) ?? []
            items.append(sample)
            items.sort { $0.timestamp < $1.timestamp }

            let cutoff = cutoffDate(from: sample.timestamp, calendar: calendar)
            items.removeAll { $0.timestamp < cutoff }

            try writeArrayAtomically(items, to: fileURL)
            try pruneMonthlyFilesLocked(in: dir, cutoff: cutoff, calendar: calendar)

            cachedLatestSample = sample
            hasLoadedLatestSample = true
            cachedAllQuotaSamples = nil
            return true
        }
    }

    /// Persists an explicit list of reset events with deduplication and 180-day pruning.
    public func recordResetEvents(_ events: [QuotaResetEvent], referenceDate: Date = Date(), calendar: Calendar = .current) throws {
        guard !events.isEmpty else { return }
        try lock.withLock {
            try appendResetEventsLocked(events, referenceDate: referenceDate, calendar: calendar)
        }
    }

    public func quotaSamples(
        in range: UsageDateRangeFilter,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [QuotaHistorySample] {
        lock.withLock {
            filterQuotaSamples(
                loadAllQuotaSamplesLocked(),
                in: range,
                referenceDate: referenceDate,
                calendar: calendar
            )
        }
    }

    public func resetEvents(
        in range: UsageDateRangeFilter = .all,
        currentBundle: QuotaSnapshotBundle? = nil,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [QuotaResetEvent] {
        lock.withLock {
            filterResetEvents(
                loadAllResetEventsLocked(currentBundle: currentBundle, referenceDate: referenceDate),
                in: range,
                referenceDate: referenceDate,
                calendar: calendar
            )
        }
    }

    // MARK: - Sessions & Archive Daily Persistence

    /// Upserts session records partitioned by `YYYY-MM.json` and stores archive daily fallbacks,
    /// pruning records older than `retentionDays` (default 180 days).
    public func saveSessions(
        _ sessions: [SessionTokenRecord],
        archiveDailyBuckets: [DailyUsageBucket] = [],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws {
        try lock.withLock {
            let dir = try sessionsDirectoryURL()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let cutoff = cutoffDate(from: referenceDate, calendar: calendar)
            let monthFmt = Self.monthFormatter(calendar: calendar)

            let validSessions = sessions.filter { $0.endedAt >= cutoff }
            let groupedByMonth = Dictionary(grouping: validSessions) { monthFmt.string(from: $0.startedAt) }

            for (monthKey, incoming) in groupedByMonth {
                let fileURL = dir.appendingPathComponent("\(monthKey).json", isDirectory: false)
                let existing = (try? loadArray(SessionTokenRecord.self, from: fileURL)) ?? []
                var merged: [String: SessionTokenRecord] = [:]
                for item in existing where item.endedAt >= cutoff {
                    merged[item.sessionId] = item
                }
                for item in incoming {
                    merged[item.sessionId] = item
                }
                let sorted = merged.values.sorted { $0.endedAt > $1.endedAt }
                try writeArrayAtomically(sorted, to: fileURL)
            }

            try pruneMonthlyFilesLocked(in: dir, cutoff: cutoff, calendar: calendar)
            cachedAllSessions = nil

            if !archiveDailyBuckets.isEmpty {
                let fallbackURL = try archiveDailyFallbackFileURL()
                let existingFallback = (try? loadArray(DailyUsageBucket.self, from: fallbackURL)) ?? []
                var byDay: [String: DailyUsageBucket] = [:]
                for b in existingFallback where b.date >= cutoff {
                    byDay[b.dateKey] = b
                }
                for b in archiveDailyBuckets where b.date >= cutoff {
                    byDay[b.dateKey] = b
                }
                let sortedFallback = byDay.values.sorted { $0.date < $1.date }
                try writeArrayAtomically(sortedFallback, to: fallbackURL)
                cachedFallbackDaily = sortedFallback
            }
        }
    }

    public func sessions(
        in range: UsageDateRangeFilter = .all,
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [SessionTokenRecord] {
        lock.withLock {
            filterSessions(
                loadAllSessionsLocked(),
                in: range,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
        }
    }

    // MARK: - Single-Pass Snapshot & Multi-Dimensional Aggregations

    /// Reads persisted usage stores at most once (and reuses `NSLock`-protected in-memory caches)
    /// to compute all Dashboard analytics views consistently in a single pass.
    public func dashboardAnalyticsSnapshot(
        in range: UsageDateRangeFilter,
        sourceFilter: UsageSourceFilter = .all,
        currentBundle: QuotaSnapshotBundle? = nil,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> DashboardAnalyticsSnapshot {
        lock.withLock {
            let allQuota = loadAllQuotaSamplesLocked()
            let allResets = loadAllResetEventsLocked(currentBundle: currentBundle, referenceDate: referenceDate)
            let allSessions = loadAllSessionsLocked()
            let fallbacks = sourceFilter == .all ? loadFallbackDailyLocked() : []

            let sourceScopedSessions = filterSessions(
                allSessions,
                in: .all,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let filteredQuota = filterQuotaSamples(allQuota, in: range, referenceDate: referenceDate, calendar: calendar)
            let filteredResets = filterResetEvents(allResets, in: .all, referenceDate: referenceDate, calendar: calendar)
            let filteredSessions = filterSessions(
                sourceScopedSessions,
                in: range,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )

            let daily = computeDailyBuckets(
                matchingSessions: filteredSessions,
                fallbacks: fallbacks,
                range: range,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let allDaily = range == .all
                ? daily
                : computeDailyBuckets(
                    matchingSessions: sourceScopedSessions,
                    fallbacks: fallbacks,
                    range: .all,
                    referenceDate: referenceDate,
                    calendar: calendar
                )
            let currentMonthKey = Self.monthFormatter(calendar: calendar).string(from: referenceDate)
            let currentMonthDaily = allDaily.filter { $0.dateKey.hasPrefix(currentMonthKey) && $0.date <= referenceDate.addingTimeInterval(86_400) }
            let monthly = computeMonthlyBuckets(allSessions: sourceScopedSessions, allDaily: allDaily, calendar: calendar)
            let models = computeModelSummaries(from: filteredSessions)
            let projects = computeProjectSummaries(from: filteredSessions)
            let efficiency = computeEfficiencyMetrics(daily: daily, matchingSessions: filteredSessions)

            return DashboardAnalyticsSnapshot(
                quotaSamples: filteredQuota,
                resetEvents: filteredResets,
                sessions: filteredSessions,
                dailyBuckets: daily,
                currentMonthDailyBuckets: currentMonthDaily,
                monthlyBuckets: monthly,
                modelSummaries: models,
                projectSummaries: projects,
                efficiencyMetrics: efficiency
            )
        }
    }

    public func dailyBuckets(
        in range: UsageDateRangeFilter,
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [DailyUsageBucket] {
        lock.withLock {
            let matchingSessions = filterSessions(
                loadAllSessionsLocked(),
                in: range,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let fallbacks = sourceFilter == .all ? loadFallbackDailyLocked() : []
            return computeDailyBuckets(
                matchingSessions: matchingSessions,
                fallbacks: fallbacks,
                range: range,
                referenceDate: referenceDate,
                calendar: calendar
            )
        }
    }

    public func monthlyBuckets(
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [MonthlyUsageBucket] {
        lock.withLock {
            let scopedSessions = filterSessions(
                loadAllSessionsLocked(),
                in: .all,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let fallbacks = sourceFilter == .all ? loadFallbackDailyLocked() : []
            let allDaily = computeDailyBuckets(
                matchingSessions: scopedSessions,
                fallbacks: fallbacks,
                range: .all,
                referenceDate: referenceDate,
                calendar: calendar
            )
            return computeMonthlyBuckets(allSessions: scopedSessions, allDaily: allDaily, calendar: calendar)
        }
    }

    public func modelSummaries(
        in range: UsageDateRangeFilter,
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ModelUsageSummary] {
        lock.withLock {
            let matching = filterSessions(
                loadAllSessionsLocked(),
                in: range,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
            return computeModelSummaries(from: matching)
        }
    }

    public func projectSummaries(
        in range: UsageDateRangeFilter,
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ProjectUsageSummary] {
        lock.withLock {
            let matching = filterSessions(
                loadAllSessionsLocked(),
                in: range,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
            return computeProjectSummaries(from: matching)
        }
    }

    public func efficiencyMetrics(
        in range: UsageDateRangeFilter,
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> DashboardEfficiencyMetrics {
        lock.withLock {
            let matchingSessions = filterSessions(
                loadAllSessionsLocked(),
                in: range,
                sourceFilter: sourceFilter,
                referenceDate: referenceDate,
                calendar: calendar
            )
            let fallbacks = sourceFilter == .all ? loadFallbackDailyLocked() : []
            let daily = computeDailyBuckets(
                matchingSessions: matchingSessions,
                fallbacks: fallbacks,
                range: range,
                referenceDate: referenceDate,
                calendar: calendar
            )
            return computeEfficiencyMetrics(daily: daily, matchingSessions: matchingSessions)
        }
    }

    /// Removes all persisted usage history files from disk and clears in-memory state.
    public func clearAll() throws {
        try lock.withLock {
            let base = try resolvedBaseDirectoryURL()
            if FileManager.default.fileExists(atPath: base.path) {
                try FileManager.default.removeItem(at: base)
            }
            cachedLatestSample = nil
            hasLoadedLatestSample = false
            cachedAllQuotaSamples = nil
            cachedAllResetEvents = nil
            cachedAllSessions = nil
            cachedFallbackDaily = nil
        }
    }

    // MARK: - Cloud Folder Sync Helpers

    /// Exports a sanitized snapshot of persisted usage & reset history for cloud folder synchronization.
    public func exportSyncPayload(
        currentBundle: QuotaSnapshotBundle? = nil,
        referenceDate: Date = Date()
    ) -> CloudSyncPayload {
        lock.withLock {
            let events = loadAllResetEventsLocked(currentBundle: currentBundle, referenceDate: referenceDate)
            let samples = loadAllQuotaSamplesLocked()
            let sessions = loadAllSessionsLocked().map(CloudFolderSyncManager.sanitizeSessionForSync)
            let fallback = loadFallbackDailyLocked()
            return CloudSyncPayload(
                updatedAt: referenceDate,
                resetEvents: events,
                quotaSamples: samples,
                sessions: sessions,
                archiveDailyFallback: fallback
            )
        }
    }

    /// Persists a merged `CloudSyncPayload` atomically without losing richer local session titles/summaries.
    public func applyMergedSyncPayload(
        _ payload: CloudSyncPayload,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws {
        try lock.withLock {
            let base = try resolvedBaseDirectoryURL()
            let fm = FileManager.default
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            let cutoff = cutoffDate(from: referenceDate, calendar: calendar)
            let monthFmt = Self.monthFormatter(calendar: calendar)

            // 1. Reset events
            let eventsURL = try resetEventsFileURL()
            let validEvents = payload.resetEvents
                .filter { $0.detectedAt >= cutoff }
                .sorted { $0.detectedAt > $1.detectedAt }
            try writeArrayAtomically(validEvents, to: eventsURL)
            cachedAllResetEvents = validEvents

            // 2. Quota samples partitioned by YYYY-MM.json
            let samplesDir = try samplesDirectoryURL()
            try fm.createDirectory(at: samplesDir, withIntermediateDirectories: true)
            let validSamples = payload.quotaSamples
                .filter { $0.timestamp >= cutoff }
                .sorted { $0.timestamp < $1.timestamp }
            let samplesByMonth = Dictionary(grouping: validSamples) { monthFmt.string(from: $0.timestamp) }
            for (monthKey, items) in samplesByMonth {
                let fileURL = samplesDir.appendingPathComponent("\(monthKey).json", isDirectory: false)
                try writeArrayAtomically(items.sorted { $0.timestamp < $1.timestamp }, to: fileURL)
            }
            try pruneMonthlyFilesLocked(in: samplesDir, cutoff: cutoff, calendar: calendar)
            cachedAllQuotaSamples = validSamples
            cachedLatestSample = validSamples.max(by: { $0.timestamp < $1.timestamp })
            hasLoadedLatestSample = true

            // 3. Sessions partitioned by YYYY-MM.json (preserve local title/summary/highlights when available)
            let existingLocalByID = Dictionary(
                uniqueKeysWithValues: loadAllSessionsLocked().map { ($0.sessionId, $0) }
            )
            let mergedSessions: [SessionTokenRecord] = payload.sessions
                .filter { $0.endedAt >= cutoff }
                .map { incoming in
                    guard let local = existingLocalByID[incoming.sessionId] else { return incoming }
                    if local.totalTokens > incoming.totalTokens {
                        return local
                    }
                    return SessionTokenRecord(
                        sessionId: incoming.sessionId,
                        startedAt: incoming.startedAt,
                        endedAt: incoming.endedAt,
                        projectName: local.projectName.isEmpty ? incoming.projectName : local.projectName,
                        modelName: incoming.modelName,
                        source: incoming.source,
                        clientSource: incoming.clientSource,
                        callCount: incoming.callCount,
                        inputTokens: incoming.inputTokens,
                        outputTokens: incoming.outputTokens,
                        thinkingTokens: incoming.thinkingTokens,
                        cacheReadTokens: incoming.cacheReadTokens,
                        cacheWriteTokens: incoming.cacheWriteTokens,
                        totalTokens: incoming.totalTokens,
                        estimatedCostUSD: incoming.estimatedCostUSD,
                        isPriced: incoming.isPriced,
                        unpricedTokens: incoming.unpricedTokens,
                        calls: incoming.calls,
                        sessionTitle: local.sessionTitle ?? incoming.sessionTitle,
                        sessionSummary: local.sessionSummary ?? incoming.sessionSummary,
                        contentHighlights: local.contentHighlights.isEmpty ? incoming.contentHighlights : local.contentHighlights
                    )
                }
            let sessionsDir = try sessionsDirectoryURL()
            try fm.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
            let sessionsByMonth = Dictionary(grouping: mergedSessions) { monthFmt.string(from: $0.startedAt) }
            for (monthKey, items) in sessionsByMonth {
                let fileURL = sessionsDir.appendingPathComponent("\(monthKey).json", isDirectory: false)
                try writeArrayAtomically(items.sorted { $0.endedAt > $1.endedAt }, to: fileURL)
            }
            try pruneMonthlyFilesLocked(in: sessionsDir, cutoff: cutoff, calendar: calendar)
            cachedAllSessions = mergedSessions.sorted { $0.endedAt > $1.endedAt }

            // 4. Archive daily fallback
            let fallbackURL = try archiveDailyFallbackFileURL()
            let validFallback = payload.archiveDailyFallback
                .filter { $0.date >= cutoff }
                .sorted { $0.date < $1.date }
            try writeArrayAtomically(validFallback, to: fallbackURL)
            cachedFallbackDaily = validFallback
        }
    }

    // MARK: - Internal Helpers & Pure Aggregations

    private func loadAllQuotaSamplesLocked() -> [QuotaHistorySample] {
        if let cachedAllQuotaSamples {
            return cachedAllQuotaSamples
        }
        guard let dir = try? samplesDirectoryURL(),
              let files = try? listJSONFiles(in: dir) else {
            cachedAllQuotaSamples = []
            return []
        }
        var all: [QuotaHistorySample] = []
        for file in files {
            if let chunk = try? loadArray(QuotaHistorySample.self, from: file) {
                all.append(contentsOf: chunk)
            }
        }
        let sorted = all.sorted { $0.timestamp < $1.timestamp }
        cachedAllQuotaSamples = sorted
        return sorted
    }

    private func loadAllResetEventsLocked(
        currentBundle: QuotaSnapshotBundle? = nil,
        referenceDate: Date = Date()
    ) -> [QuotaResetEvent] {
        let baseEvents: [QuotaResetEvent]
        if let cachedAllResetEvents {
            baseEvents = cachedAllResetEvents
        } else if let url = try? resetEventsFileURL(),
                  let events = try? loadArray(QuotaResetEvent.self, from: url) {
            baseEvents = events.sorted { $0.detectedAt > $1.detectedAt }
        } else {
            cachedAllResetEvents = []
            return []
        }

        let reconciled = QuotaResetDetector.reconcileHistoricalWeeklyEvents(
            baseEvents,
            currentBundle: currentBundle,
            referenceDate: referenceDate
        )
        if reconciled != baseEvents, let url = try? resetEventsFileURL() {
            try? writeArrayAtomically(reconciled, to: url)
        }
        cachedAllResetEvents = reconciled
        return reconciled
    }

    private func loadAllSessionsLocked() -> [SessionTokenRecord] {
        if let cachedAllSessions {
            return cachedAllSessions
        }
        guard let dir = try? sessionsDirectoryURL(),
              let files = try? listJSONFiles(in: dir) else {
            cachedAllSessions = []
            return []
        }
        var deduped: [String: SessionTokenRecord] = [:]
        for file in files {
            if let chunk = try? loadArray(SessionTokenRecord.self, from: file) {
                for session in chunk {
                    if let existing = deduped[session.sessionId] {
                        if session.totalTokens >= existing.totalTokens {
                            deduped[session.sessionId] = session
                        }
                    } else {
                        deduped[session.sessionId] = session
                    }
                }
            }
        }
        let sorted = deduped.values.sorted { $0.endedAt > $1.endedAt }
        cachedAllSessions = sorted
        return sorted
    }

    private func loadFallbackDailyLocked() -> [DailyUsageBucket] {
        if let cachedFallbackDaily {
            return cachedFallbackDaily
        }
        guard let url = try? archiveDailyFallbackFileURL(),
              let items = try? loadArray(DailyUsageBucket.self, from: url) else {
            cachedFallbackDaily = []
            return []
        }
        cachedFallbackDaily = items
        return items
    }

    private func filterQuotaSamples(
        _ all: [QuotaHistorySample],
        in range: UsageDateRangeFilter,
        referenceDate: Date,
        calendar: Calendar
    ) -> [QuotaHistorySample] {
        let start = rangeStartDate(for: range, referenceDate: referenceDate, calendar: calendar)
        return all.filter { sample in
            if let start, sample.timestamp < start { return false }
            return sample.timestamp <= referenceDate.addingTimeInterval(60)
        }
    }

    private func filterResetEvents(
        _ all: [QuotaResetEvent],
        in range: UsageDateRangeFilter,
        referenceDate: Date,
        calendar: Calendar
    ) -> [QuotaResetEvent] {
        let start = rangeStartDate(for: range, referenceDate: referenceDate, calendar: calendar)
        return all.filter { event in
            if let start, event.detectedAt < start { return false }
            return event.detectedAt <= referenceDate.addingTimeInterval(60)
        }
    }

    private func filterSessions(
        _ all: [SessionTokenRecord],
        in range: UsageDateRangeFilter,
        sourceFilter: UsageSourceFilter = .all,
        referenceDate: Date,
        calendar: Calendar
    ) -> [SessionTokenRecord] {
        let start = rangeStartDate(for: range, referenceDate: referenceDate, calendar: calendar)
        return all.filter { session in
            if !sourceFilter.matches(session.clientSource) {
                return false
            }
            if let start, session.endedAt < start {
                return false
            }
            return true
        }
    }

    private func computeDailyBuckets(
        matchingSessions: [SessionTokenRecord],
        fallbacks: [DailyUsageBucket],
        range: UsageDateRangeFilter,
        referenceDate: Date,
        calendar: Calendar
    ) -> [DailyUsageBucket] {
        let dayFmt = Self.dayFormatter(calendar: calendar)
        let start = rangeStartDate(for: range, referenceDate: referenceDate, calendar: calendar)

        var grouped: [String: [SessionTokenRecord]] = [:]
        for s in matchingSessions {
            // Cross-midnight sessions that started before `start` but ended within `range`
            // must not produce a daily bucket earlier than `rangeStartDate`.
            let effectiveDate = (start != nil && s.startedAt < start!) ? start! : s.startedAt
            let key = dayFmt.string(from: effectiveDate)
            grouped[key, default: []].append(s)
        }

        var bucketsByKey: [String: DailyUsageBucket] = [:]
        for (dateKey, daySessions) in grouped {
            guard let date = dayFmt.date(from: dateKey) else { continue }
            if let start, date < start { continue }
            var input = 0, output = 0, thinking = 0, cacheRead = 0, cacheWrite = 0, total = 0, unpriced = 0, calls = 0
            var cost = 0.0
            for s in daySessions {
                input += s.inputTokens
                output += s.outputTokens
                thinking += s.thinkingTokens
                cacheRead += s.cacheReadTokens
                cacheWrite += s.cacheWriteTokens
                total += s.totalTokens
                unpriced += s.unpricedTokens
                calls += s.callCount
                cost += s.estimatedCostUSD
            }
            bucketsByKey[dateKey] = DailyUsageBucket(
                dateKey: dateKey,
                date: date,
                inputTokens: input,
                outputTokens: output,
                thinkingTokens: thinking,
                cacheReadTokens: cacheRead,
                cacheWriteTokens: cacheWrite,
                totalTokens: total,
                estimatedCostUSD: cost,
                unpricedTokens: unpriced,
                sessionCount: daySessions.count,
                callCount: calls
            )
        }

        // Fill dates that exist only in archive daily fallback (without double-counting session days)
        for fb in fallbacks {
            if let start, fb.date < start { continue }
            if fb.date > referenceDate.addingTimeInterval(86_400) { continue }
            if bucketsByKey[fb.dateKey] == nil {
                bucketsByKey[fb.dateKey] = fb
            }
        }

        return bucketsByKey.values.sorted { $0.date < $1.date }
    }

    private func computeMonthlyBuckets(
        allSessions: [SessionTokenRecord],
        allDaily: [DailyUsageBucket],
        calendar: Calendar
    ) -> [MonthlyUsageBucket] {
        let monthFmt = Self.monthFormatter(calendar: calendar)
        let dayFmt = Self.dayFormatter(calendar: calendar)

        var sessionsByMonth: [String: [SessionTokenRecord]] = [:]
        for s in allSessions {
            let mKey = monthFmt.string(from: s.startedAt)
            sessionsByMonth[mKey, default: []].append(s)
        }

        var dailyByMonth: [String: [DailyUsageBucket]] = [:]
        for d in allDaily {
            let mKey = monthFmt.string(from: d.date)
            dailyByMonth[mKey, default: []].append(d)
        }

        let allMonthKeys = Set(sessionsByMonth.keys).union(dailyByMonth.keys)
        return allMonthKeys.compactMap { monthKey in
            guard let monthDate = monthFmt.date(from: monthKey) else { return nil }
            let days = dailyByMonth[monthKey] ?? []
            let monthSessions = sessionsByMonth[monthKey] ?? []

            var input = 0, output = 0, thinking = 0, cacheRead = 0, cacheWrite = 0, total = 0, unpriced = 0
            var cost = 0.0
            var activeDayKeys = Set<String>()

            for d in days where d.totalTokens > 0 {
                input += d.inputTokens
                output += d.outputTokens
                thinking += d.thinkingTokens
                cacheRead += d.cacheReadTokens
                cacheWrite += d.cacheWriteTokens
                total += d.totalTokens
                unpriced += d.unpricedTokens
                cost += d.estimatedCostUSD
                activeDayKeys.insert(d.dateKey)
            }
            for s in monthSessions {
                activeDayKeys.insert(dayFmt.string(from: s.startedAt))
            }

            var modelTokens: [String: Int] = [:]
            for s in monthSessions {
                modelTokens[s.modelName, default: 0] += s.totalTokens
            }
            let topModel = modelTokens.max(by: { $0.value < $1.value })?.key
            let activeDays = max(activeDayKeys.count, days.isEmpty ? 0 : 1)
            let dailyAvgCost = activeDays > 0 ? cost / Double(activeDays) : 0

            return MonthlyUsageBucket(
                monthKey: monthKey,
                monthDate: monthDate,
                inputTokens: input,
                outputTokens: output,
                thinkingTokens: thinking,
                cacheReadTokens: cacheRead,
                cacheWriteTokens: cacheWrite,
                totalTokens: total,
                estimatedCostUSD: cost,
                unpricedTokens: unpriced,
                activeDays: activeDays,
                sessionCount: monthSessions.count,
                dailyAverageCostUSD: dailyAvgCost,
                topModelName: topModel
            )
        }
        .sorted { $0.monthDate > $1.monthDate }
    }

    private func computeModelSummaries(from matching: [SessionTokenRecord]) -> [ModelUsageSummary] {
        guard !matching.isEmpty else { return [] }

        let grouped = Dictionary(grouping: matching, by: \.modelName)
        let grandCost = matching.reduce(0.0) { $0 + $1.estimatedCostUSD }
        let grandTokens = matching.reduce(0) { $0 + $1.totalTokens }

        return grouped.map { modelName, items in
            var calls = 0, input = 0, output = 0, thinking = 0, cacheRead = 0, cacheWrite = 0, total = 0, unpriced = 0
            var cost = 0.0
            var anyPriced = false
            for item in items {
                calls += item.callCount
                input += item.inputTokens
                output += item.outputTokens
                thinking += item.thinkingTokens
                cacheRead += item.cacheReadTokens
                cacheWrite += item.cacheWriteTokens
                total += item.totalTokens
                unpriced += item.unpricedTokens
                cost += item.estimatedCostUSD
                if item.isPriced { anyPriced = true }
            }
            let cacheDenom = input + cacheRead + cacheWrite
            let cacheRate = cacheDenom > 0 ? Double(cacheRead) / Double(cacheDenom) : 0
            let share: Double
            if grandCost > 0 {
                share = cost / grandCost
            } else if grandTokens > 0 {
                share = Double(total) / Double(grandTokens)
            } else {
                share = 0
            }

            return ModelUsageSummary(
                modelName: modelName,
                callCount: calls,
                sessionCount: items.count,
                inputTokens: input,
                outputTokens: output,
                thinkingTokens: thinking,
                cacheReadTokens: cacheRead,
                cacheWriteTokens: cacheWrite,
                totalTokens: total,
                estimatedCostUSD: cost,
                unpricedTokens: unpriced,
                isPriced: anyPriced,
                cacheHitRate: cacheRate,
                costShareRatio: share
            )
        }
        .sorted {
            if abs($0.estimatedCostUSD - $1.estimatedCostUSD) > 1e-6 {
                return $0.estimatedCostUSD > $1.estimatedCostUSD
            }
            return $0.totalTokens > $1.totalTokens
        }
    }

    private func computeProjectSummaries(from matching: [SessionTokenRecord]) -> [ProjectUsageSummary] {
        guard !matching.isEmpty else { return [] }

        let grouped = Dictionary(grouping: matching, by: \.projectName)
        let grandCost = matching.reduce(0.0) { $0 + $1.estimatedCostUSD }
        let grandTokens = matching.reduce(0) { $0 + $1.totalTokens }

        return grouped.map { projectName, items in
            var calls = 0, total = 0, input = 0, output = 0, cacheRead = 0, unpriced = 0
            var cost = 0.0
            var lastActive = Date.distantPast
            for item in items {
                calls += item.callCount
                total += item.totalTokens
                input += item.inputTokens
                output += item.outputTokens
                cacheRead += item.cacheReadTokens
                unpriced += item.unpricedTokens
                cost += item.estimatedCostUSD
                if item.endedAt > lastActive {
                    lastActive = item.endedAt
                }
            }
            let share: Double
            if grandCost > 0 {
                share = cost / grandCost
            } else if grandTokens > 0 {
                share = Double(total) / Double(grandTokens)
            } else {
                share = 0
            }

            return ProjectUsageSummary(
                projectName: projectName,
                sessionCount: items.count,
                callCount: calls,
                totalTokens: total,
                inputTokens: input,
                outputTokens: output,
                cacheReadTokens: cacheRead,
                estimatedCostUSD: cost,
                unpricedTokens: unpriced,
                lastActiveAt: lastActive,
                costShareRatio: share
            )
        }
        .sorted {
            if abs($0.estimatedCostUSD - $1.estimatedCostUSD) > 1e-6 {
                return $0.estimatedCostUSD > $1.estimatedCostUSD
            }
            return $0.totalTokens > $1.totalTokens
        }
    }

    private func computeEfficiencyMetrics(
        daily: [DailyUsageBucket],
        matchingSessions: [SessionTokenRecord]
    ) -> DashboardEfficiencyMetrics {
        guard !daily.isEmpty || !matchingSessions.isEmpty else {
            return .empty
        }

        var totalTokens = 0
        var unpricedTokens = 0
        var totalCost = 0.0
        var totalInput = 0
        var totalCacheRead = 0
        var totalCacheWrite = 0
        var activeDays = 0

        for day in daily where day.totalTokens > 0 {
            activeDays += 1
            totalTokens += day.totalTokens
            unpricedTokens += day.unpricedTokens
            totalCost += day.estimatedCostUSD
            totalInput += day.inputTokens
            totalCacheRead += day.cacheReadTokens
            totalCacheWrite += day.cacheWriteTokens
        }

        let pricedTokens = max(0, totalTokens - unpricedTokens)
        let dayDivisor = Double(max(1, activeDays))
        let cacheDenom = totalInput + totalCacheRead + totalCacheWrite
        let cacheRate = cacheDenom > 0 ? Double(totalCacheRead) / Double(cacheDenom) : 0
        let blended = pricedTokens > 0 ? (totalCost / Double(pricedTokens)) * 1_000_000.0 : 0

        return DashboardEfficiencyMetrics(
            totalTokens: totalTokens,
            pricedTokens: pricedTokens,
            unpricedTokens: unpricedTokens,
            totalEstimatedCostUSD: totalCost,
            dailyAverageTokens: Double(totalTokens) / dayDivisor,
            dailyAverageCostUSD: totalCost / dayDivisor,
            cacheHitRate: cacheRate,
            blendedCostPerMillionTokensUSD: blended,
            activeDaysCount: activeDays,
            totalSessionsCount: matchingSessions.count
        )
    }

    private func shouldPersistSample(
        previous: QuotaHistorySample?,
        current: QuotaHistorySample,
        resetEvents: [QuotaResetEvent]
    ) -> Bool {
        guard let previous else { return true }
        if !resetEvents.isEmpty { return true }
        if current.timestamp.timeIntervalSince(previous.timestamp) >= minimumSampleInterval {
            return true
        }
        for service in PoolKind.allCases {
            for window in QuotaWindowKind.allCases {
                let prevVal = previous.remainingRatio(for: service, window: window)
                let currVal = current.remainingRatio(for: service, window: window)
                switch (prevVal, currVal) {
                case (nil, nil):
                    continue
                case (nil, .some), (.some, nil):
                    return true
                case (.some(let p), .some(let c)):
                    if abs(c - p) >= minimumRatioDelta {
                        return true
                    }
                }
            }
        }
        return false
    }

    private func appendResetEventsLocked(
        _ incoming: [QuotaResetEvent],
        referenceDate: Date,
        calendar: Calendar
    ) throws {
        let base = try resolvedBaseDirectoryURL()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let url = try resetEventsFileURL()
        var existing = (try? loadArray(QuotaResetEvent.self, from: url)) ?? []

        for event in incoming {
            let dedupWindow: TimeInterval = (event.window == .weekly && event.kind == .unexpected)
                ? QuotaResetDetector.unexpectedWeeklyDeduplicationInterval
                : 300
            let isDuplicate = existing.contains { old in
                old.service == event.service
                    && old.window == event.window
                    && old.kind == event.kind
                    && abs(old.detectedAt.timeIntervalSince(event.detectedAt)) < dedupWindow
            }
            if !isDuplicate {
                existing.append(event)
            }
        }

        let cutoff = cutoffDate(from: referenceDate, calendar: calendar)
        existing.removeAll { $0.detectedAt < cutoff }
        existing.sort { $0.detectedAt > $1.detectedAt }
        try writeArrayAtomically(existing, to: url)
        cachedAllResetEvents = existing
    }

    private func loadLatestSampleIfNeededLocked() -> QuotaHistorySample? {
        if hasLoadedLatestSample {
            return cachedLatestSample
        }
        hasLoadedLatestSample = true
        guard let dir = try? samplesDirectoryURL(),
              let files = try? listJSONFiles(in: dir) else {
            cachedLatestSample = nil
            return nil
        }
        for file in files.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
            if let chunk = try? loadArray(QuotaHistorySample.self, from: file),
               let latest = chunk.max(by: { $0.timestamp < $1.timestamp }) {
                cachedLatestSample = latest
                return latest
            }
        }
        cachedLatestSample = nil
        return nil
    }

    private func pruneMonthlyFilesLocked(in dir: URL, cutoff: Date, calendar: Calendar) throws {
        let cutoffMonthKey = Self.monthFormatter(calendar: calendar).string(from: cutoff)
        let files = try listJSONFiles(in: dir)
        for file in files {
            let stem = file.deletingPathExtension().lastPathComponent
            if stem < cutoffMonthKey {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func listJSONFiles(in dir: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension.lowercased() == "json" }
    }

    private func loadArray<T: Decodable>(_ type: T.Type, from url: URL) throws -> [T] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { return [] }
        do {
            return try QuotaSnapshot.makeJSONDecoder().decode([T].self, from: data)
        } catch {
            backupCorruptedFile(at: url)
            throw error
        }
    }

    private func backupCorruptedFile(at url: URL) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let backupURL = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupted-\(stamp).bak", isDirectory: false)
        if !FileManager.default.fileExists(atPath: backupURL.path) {
            try? FileManager.default.copyItem(at: url, to: backupURL)
        }
    }

    private func writeArrayAtomically<T: Encodable>(_ items: [T], to url: URL) throws {
        let data = try QuotaSnapshot.makeJSONEncoder().encode(items)
        try data.write(to: url, options: .atomic)
    }

    private func cutoffDate(from referenceDate: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -retentionDays, to: referenceDate) ?? referenceDate
    }

    private func rangeStartDate(for range: UsageDateRangeFilter, referenceDate: Date, calendar: Calendar) -> Date? {
        range.startDate(referenceDate: referenceDate, calendar: calendar)
    }

    private static func dayFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    private static func monthFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
