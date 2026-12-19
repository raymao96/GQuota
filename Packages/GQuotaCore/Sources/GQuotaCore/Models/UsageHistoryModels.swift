import Foundation

/// Identifies a rolling quota window (`5H` or `Week`).
public enum QuotaWindowKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case fiveHour
    case weekly

    public var id: String { rawValue }
}

/// Classification of a detected quota reset event.
public enum QuotaResetEventKind: String, Codable, Equatable, Sendable {
    /// Quota recovered near or after the expected cycle reset timestamp.
    case scheduled
    /// Quota recovered significantly ahead of the expected cycle reset timestamp.
    case unexpected
}

/// Client origin dimension for local token records (independent from workspace/project).
public enum UsageClientSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case desktop
    case cli
    case unknown

    public var id: String { rawValue }

    public static func from(rawSource: String?) -> UsageClientSource {
        guard let trimmed = rawSource?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else {
            return .unknown
        }
        if trimmed == "cli" || trimmed.contains("cli") {
            return .cli
        }
        if trimmed == "desktop" || trimmed.contains("desktop") || trimmed == "ide" || trimmed == "app" {
            return .desktop
        }
        return .unknown
    }
}

/// Source filter selector shared by the Dashboard toolbar and `UsageHistoryStore`.
public enum UsageSourceFilter: String, Codable, CaseIterable, Sendable, Identifiable {
    case all
    case desktop
    case cli

    public var id: String { rawValue }

    public func matches(_ clientSource: UsageClientSource) -> Bool {
        switch self {
        case .all:
            return true
        case .desktop:
            return clientSource == .desktop
        case .cli:
            return clientSource == .cli
        }
    }

    public func label(for language: AppLanguage) -> String {
        switch self {
        case .all:
            return GQuotaL10n.string(.dashboardSourceAll, language: language)
        case .desktop:
            return GQuotaL10n.string(.dashboardSourceDesktop, language: language)
        case .cli:
            return GQuotaL10n.string(.dashboardSourceCLI, language: language)
        }
    }
}

/// Persisted point-in-time snapshot of Gemini & Antigravity quota ratios and reset countdowns.
public struct QuotaHistorySample: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let timestamp: Date

    public let geminiFiveHourRemaining: Double?
    public let geminiWeeklyRemaining: Double?
    public let geminiFiveHourResetAt: Date?
    public let geminiWeeklyResetAt: Date?
    public let geminiDataSource: SnapshotDataSource?

    public let antigravityFiveHourRemaining: Double?
    public let antigravityWeeklyRemaining: Double?
    public let antigravityFiveHourResetAt: Date?
    public let antigravityWeeklyResetAt: Date?
    public let antigravityDataSource: SnapshotDataSource?

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        geminiFiveHourRemaining: Double?,
        geminiWeeklyRemaining: Double?,
        geminiFiveHourResetAt: Date? = nil,
        geminiWeeklyResetAt: Date? = nil,
        geminiDataSource: SnapshotDataSource? = nil,
        antigravityFiveHourRemaining: Double?,
        antigravityWeeklyRemaining: Double?,
        antigravityFiveHourResetAt: Date? = nil,
        antigravityWeeklyResetAt: Date? = nil,
        antigravityDataSource: SnapshotDataSource? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.geminiFiveHourRemaining = geminiFiveHourRemaining.map(QuotaWindow.clamp)
        self.geminiWeeklyRemaining = geminiWeeklyRemaining.map(QuotaWindow.clamp)
        self.geminiFiveHourResetAt = geminiFiveHourResetAt
        self.geminiWeeklyResetAt = geminiWeeklyResetAt
        self.geminiDataSource = geminiDataSource
        self.antigravityFiveHourRemaining = antigravityFiveHourRemaining.map(QuotaWindow.clamp)
        self.antigravityWeeklyRemaining = antigravityWeeklyRemaining.map(QuotaWindow.clamp)
        self.antigravityFiveHourResetAt = antigravityFiveHourResetAt
        self.antigravityWeeklyResetAt = antigravityWeeklyResetAt
        self.antigravityDataSource = antigravityDataSource
    }

    /// Creates a history sample from a live `QuotaSnapshotBundle`, storing only healthy/stale numeric ratios.
    public init(bundle: QuotaSnapshotBundle, timestamp: Date? = nil) {
        let ts = timestamp ?? bundle.updatedAt
        let gemValid = bundle.gemini.dataSource.isHealthy || bundle.gemini.dataSource == .stale
        let agyValid = bundle.antigravity.dataSource.isHealthy || bundle.antigravity.dataSource == .stale

        self.init(
            timestamp: ts,
            geminiFiveHourRemaining: gemValid ? bundle.gemini.fiveHour.remainingRatio : nil,
            geminiWeeklyRemaining: gemValid ? bundle.gemini.weekly.remainingRatio : nil,
            geminiFiveHourResetAt: gemValid ? bundle.gemini.fiveHour.resetAt : nil,
            geminiWeeklyResetAt: gemValid ? bundle.gemini.weekly.resetAt : nil,
            geminiDataSource: bundle.gemini.dataSource,
            antigravityFiveHourRemaining: agyValid ? bundle.antigravity.fiveHour.remainingRatio : nil,
            antigravityWeeklyRemaining: agyValid ? bundle.antigravity.weekly.remainingRatio : nil,
            antigravityFiveHourResetAt: agyValid ? bundle.antigravity.fiveHour.resetAt : nil,
            antigravityWeeklyResetAt: agyValid ? bundle.antigravity.weekly.resetAt : nil,
            antigravityDataSource: bundle.antigravity.dataSource
        )
    }

    public func dataSource(for service: PoolKind) -> SnapshotDataSource? {
        switch service {
        case .gemini: return geminiDataSource
        case .antigravity: return antigravityDataSource
        }
    }

    public func remainingRatio(for service: PoolKind, window: QuotaWindowKind) -> Double? {
        switch (service, window) {
        case (.gemini, .fiveHour): return geminiFiveHourRemaining
        case (.gemini, .weekly): return geminiWeeklyRemaining
        case (.antigravity, .fiveHour): return antigravityFiveHourRemaining
        case (.antigravity, .weekly): return antigravityWeeklyRemaining
        }
    }

    public func resetAt(for service: PoolKind, window: QuotaWindowKind) -> Date? {
        switch (service, window) {
        case (.gemini, .fiveHour): return geminiFiveHourResetAt
        case (.gemini, .weekly): return geminiWeeklyResetAt
        case (.antigravity, .fiveHour): return antigravityFiveHourResetAt
        case (.antigravity, .weekly): return antigravityWeeklyResetAt
        }
    }

    public func remainingResetSeconds(for service: PoolKind, window: QuotaWindowKind) -> TimeInterval? {
        guard let resetAt = resetAt(for: service, window: window) else { return nil }
        return max(0, resetAt.timeIntervalSince(timestamp))
    }
}

/// Recorded quota reset event emitted by `QuotaResetDetector`.
public struct QuotaResetEvent: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let service: PoolKind
    public let window: QuotaWindowKind
    public let detectedAt: Date
    public let previousRemainingRatio: Double
    public let newRemainingRatio: Double
    public let expectedResetAt: Date?
    public let kind: QuotaResetEventKind

    public init(
        id: UUID = UUID(),
        service: PoolKind,
        window: QuotaWindowKind,
        detectedAt: Date,
        previousRemainingRatio: Double,
        newRemainingRatio: Double,
        expectedResetAt: Date? = nil,
        kind: QuotaResetEventKind
    ) {
        self.id = id
        self.service = service
        self.window = window
        self.detectedAt = detectedAt
        self.previousRemainingRatio = QuotaWindow.clamp(previousRemainingRatio)
        self.newRemainingRatio = QuotaWindow.clamp(newRemainingRatio)
        self.expectedResetAt = expectedResetAt
        self.kind = kind
    }
}

/// Per-call token and estimated API cost record within a `SessionTokenRecord`.
public struct SessionCallRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let timestamp: Date
    public let durationSeconds: TimeInterval
    public let modelName: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let thinkingTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let estimatedCostUSD: Double
    public let isPriced: Bool

    public init(
        id: String,
        timestamp: Date,
        durationSeconds: TimeInterval = 0,
        modelName: String,
        inputTokens: Int,
        outputTokens: Int,
        thinkingTokens: Int = 0,
        cacheReadTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        totalTokens: Int? = nil,
        estimatedCostUSD: Double,
        isPriced: Bool = true
    ) {
        let clampedInput = max(0, inputTokens)
        let clampedOutput = max(0, outputTokens)
        let clampedThinking = max(0, thinkingTokens)
        let clampedCacheRead = max(0, cacheReadTokens)
        let clampedCacheWrite = max(0, cacheWriteTokens)
        let computedSum = clampedInput + clampedOutput + clampedThinking + clampedCacheRead + clampedCacheWrite

        self.id = id
        self.timestamp = timestamp
        self.durationSeconds = durationSeconds.isFinite ? max(0, durationSeconds) : 0
        self.modelName = modelName.isEmpty ? "Unknown" : modelName
        self.inputTokens = clampedInput
        self.outputTokens = clampedOutput
        self.thinkingTokens = clampedThinking
        self.cacheReadTokens = clampedCacheRead
        self.cacheWriteTokens = clampedCacheWrite
        self.totalTokens = max(0, totalTokens ?? computedSum)
        self.estimatedCostUSD = estimatedCostUSD.isFinite ? max(0, estimatedCostUSD) : 0
        self.isPriced = isPriced
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case timestamp
        case durationSeconds
        case modelName
        case inputTokens
        case outputTokens
        case thinkingTokens
        case cacheReadTokens
        case cacheWriteTokens
        case totalTokens
        case estimatedCostUSD
        case isPriced
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.timestamp = try container.decode(Date.self, forKey: .timestamp)
        let decodedDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .durationSeconds) ?? 0
        self.durationSeconds = decodedDuration.isFinite ? max(0, decodedDuration) : 0
        let decodedModel = try container.decode(String.self, forKey: .modelName)
        self.modelName = decodedModel.isEmpty ? "Unknown" : decodedModel
        self.inputTokens = max(0, try container.decode(Int.self, forKey: .inputTokens))
        self.outputTokens = max(0, try container.decode(Int.self, forKey: .outputTokens))
        self.thinkingTokens = max(0, try container.decodeIfPresent(Int.self, forKey: .thinkingTokens) ?? 0)
        self.cacheReadTokens = max(0, try container.decodeIfPresent(Int.self, forKey: .cacheReadTokens) ?? 0)
        self.cacheWriteTokens = max(0, try container.decodeIfPresent(Int.self, forKey: .cacheWriteTokens) ?? 0)
        let decodedTotal = max(0, try container.decode(Int.self, forKey: .totalTokens))
        self.totalTokens = decodedTotal
        let decodedCost = try container.decode(Double.self, forKey: .estimatedCostUSD)
        let safeCost = decodedCost.isFinite ? max(0, decodedCost) : 0
        self.estimatedCostUSD = safeCost
        self.isPriced = try container.decodeIfPresent(Bool.self, forKey: .isPriced) ?? (safeCost > 0 || decodedTotal == 0)
    }
}

/// Session-level token and estimated API cost record parsed strictly from local usage archives.
public struct SessionTokenRecord: Codable, Equatable, Sendable, Identifiable {
    public static let outsideOfProjectName = "Outside of Project"

    public let id: String
    public let sessionId: String
    public let startedAt: Date
    public let endedAt: Date
    public let projectName: String
    public let modelName: String
    public let source: String
    public let clientSource: UsageClientSource
    public let callCount: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let thinkingTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let estimatedCostUSD: Double
    public let isPriced: Bool
    public let unpricedTokens: Int
    public let calls: [SessionCallRecord]
    public let sessionTitle: String?
    public let sessionSummary: String?
    public let contentHighlights: [String]

    public init(
        sessionId: String,
        startedAt: Date,
        endedAt: Date,
        projectName: String,
        modelName: String,
        source: String = "desktop",
        clientSource: UsageClientSource? = nil,
        callCount: Int = 1,
        inputTokens: Int,
        outputTokens: Int,
        thinkingTokens: Int = 0,
        cacheReadTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        totalTokens: Int? = nil,
        estimatedCostUSD: Double,
        isPriced: Bool = true,
        unpricedTokens: Int = 0,
        calls: [SessionCallRecord] = [],
        sessionTitle: String? = nil,
        sessionSummary: String? = nil,
        contentHighlights: [String] = []
    ) {
        let clampedInput = max(0, inputTokens)
        let clampedOutput = max(0, outputTokens)
        let clampedThinking = max(0, thinkingTokens)
        let clampedCacheRead = max(0, cacheReadTokens)
        let clampedCacheWrite = max(0, cacheWriteTokens)
        let computedSum = clampedInput + clampedOutput + clampedThinking + clampedCacheRead + clampedCacheWrite
        let resolvedTotal = max(0, totalTokens ?? computedSum)

        self.id = sessionId
        self.sessionId = sessionId
        self.startedAt = startedAt
        self.endedAt = max(startedAt, endedAt)
        let trimmedProject = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.projectName = trimmedProject.isEmpty ? Self.outsideOfProjectName : trimmedProject
        self.modelName = modelName.isEmpty ? "Unknown" : modelName
        self.source = source
        self.clientSource = clientSource ?? UsageClientSource.from(rawSource: source)
        self.callCount = max(1, callCount)
        self.inputTokens = clampedInput
        self.outputTokens = clampedOutput
        self.thinkingTokens = clampedThinking
        self.cacheReadTokens = clampedCacheRead
        self.cacheWriteTokens = clampedCacheWrite
        self.totalTokens = resolvedTotal
        self.estimatedCostUSD = estimatedCostUSD.isFinite ? max(0, estimatedCostUSD) : 0
        self.isPriced = isPriced
        self.unpricedTokens = max(0, unpricedTokens)
        self.calls = calls
        self.sessionTitle = Self.normalizedOptionalText(sessionTitle)
        self.sessionSummary = Self.normalizedOptionalText(sessionSummary)
        self.contentHighlights = contentHighlights.compactMap(Self.normalizedOptionalText)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case sessionId
        case startedAt
        case endedAt
        case projectName
        case modelName
        case source
        case clientSource
        case callCount
        case inputTokens
        case outputTokens
        case thinkingTokens
        case cacheReadTokens
        case cacheWriteTokens
        case totalTokens
        case estimatedCostUSD
        case isPriced
        case unpricedTokens
        case calls
        case sessionTitle
        case sessionSummary
        case contentHighlights
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sid = try container.decode(String.self, forKey: .sessionId)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? sid
        self.sessionId = sid
        self.startedAt = try container.decode(Date.self, forKey: .startedAt)
        self.endedAt = try container.decode(Date.self, forKey: .endedAt)
        let rawProject = try container.decode(String.self, forKey: .projectName)
        let rawSource = try container.decodeIfPresent(String.self, forKey: .source) ?? "unknown"
        let decodedClientSource = try container.decodeIfPresent(UsageClientSource.self, forKey: .clientSource)

        self.source = rawSource
        if let decodedClientSource {
            self.clientSource = decodedClientSource
            self.projectName = rawProject.isEmpty ? Self.outsideOfProjectName : rawProject
        } else {
            // Backward compatibility for cached sessions saved before source/project separation
            if rawProject == "Antigravity CLI" {
                self.clientSource = UsageClientSource.from(rawSource: rawSource) == .unknown ? .cli : UsageClientSource.from(rawSource: rawSource)
                self.projectName = Self.outsideOfProjectName
            } else if rawProject == "Antigravity Desktop" || rawProject == "Antigravity" || rawProject.isEmpty {
                self.clientSource = UsageClientSource.from(rawSource: rawSource) == .unknown && rawProject == "Antigravity Desktop"
                    ? .desktop
                    : UsageClientSource.from(rawSource: rawSource)
                self.projectName = Self.outsideOfProjectName
            } else {
                self.clientSource = UsageClientSource.from(rawSource: rawSource)
                self.projectName = rawProject
            }
        }

        self.modelName = try container.decode(String.self, forKey: .modelName)
        self.callCount = try container.decode(Int.self, forKey: .callCount)
        self.inputTokens = try container.decode(Int.self, forKey: .inputTokens)
        self.outputTokens = try container.decode(Int.self, forKey: .outputTokens)
        self.thinkingTokens = try container.decode(Int.self, forKey: .thinkingTokens)
        self.cacheReadTokens = try container.decode(Int.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try container.decode(Int.self, forKey: .cacheWriteTokens)
        self.totalTokens = try container.decode(Int.self, forKey: .totalTokens)
        self.estimatedCostUSD = try container.decode(Double.self, forKey: .estimatedCostUSD)
        self.isPriced = try container.decode(Bool.self, forKey: .isPriced)
        self.unpricedTokens = try container.decode(Int.self, forKey: .unpricedTokens)
        self.calls = try container.decodeIfPresent([SessionCallRecord].self, forKey: .calls) ?? []
        self.sessionTitle = Self.normalizedOptionalText(try container.decodeIfPresent(String.self, forKey: .sessionTitle))
        self.sessionSummary = Self.normalizedOptionalText(try container.decodeIfPresent(String.self, forKey: .sessionSummary))
        self.contentHighlights = (try container.decodeIfPresent([String].self, forKey: .contentHighlights) ?? [])
            .compactMap(Self.normalizedOptionalText)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(sessionId, forKey: .sessionId)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(endedAt, forKey: .endedAt)
        try container.encode(projectName, forKey: .projectName)
        try container.encode(modelName, forKey: .modelName)
        try container.encode(source, forKey: .source)
        try container.encode(clientSource, forKey: .clientSource)
        try container.encode(callCount, forKey: .callCount)
        try container.encode(inputTokens, forKey: .inputTokens)
        try container.encode(outputTokens, forKey: .outputTokens)
        try container.encode(thinkingTokens, forKey: .thinkingTokens)
        try container.encode(cacheReadTokens, forKey: .cacheReadTokens)
        try container.encode(cacheWriteTokens, forKey: .cacheWriteTokens)
        try container.encode(totalTokens, forKey: .totalTokens)
        try container.encode(estimatedCostUSD, forKey: .estimatedCostUSD)
        try container.encode(isPriced, forKey: .isPriced)
        try container.encode(unpricedTokens, forKey: .unpricedTokens)
        try container.encode(calls, forKey: .calls)
        try container.encodeIfPresent(sessionTitle, forKey: .sessionTitle)
        try container.encodeIfPresent(sessionSummary, forKey: .sessionSummary)
        if !contentHighlights.isEmpty {
            try container.encode(contentHighlights, forKey: .contentHighlights)
        }
    }

    public func withEnrichedMetadata(
        projectName: String? = nil,
        sessionTitle: String? = nil,
        sessionSummary: String? = nil,
        contentHighlights: [String]? = nil
    ) -> SessionTokenRecord {
        SessionTokenRecord(
            sessionId: sessionId,
            startedAt: startedAt,
            endedAt: endedAt,
            projectName: projectName ?? self.projectName,
            modelName: modelName,
            source: source,
            clientSource: clientSource,
            callCount: callCount,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            thinkingTokens: thinkingTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            totalTokens: totalTokens,
            estimatedCostUSD: estimatedCostUSD,
            isPriced: isPriced,
            unpricedTokens: unpricedTokens,
            calls: calls,
            sessionTitle: sessionTitle ?? self.sessionTitle,
            sessionSummary: sessionSummary ?? self.sessionSummary,
            contentHighlights: contentHighlights ?? self.contentHighlights
        )
    }

    private static func normalizedOptionalText(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public var durationSeconds: TimeInterval {
        max(0, endedAt.timeIntervalSince(startedAt))
    }

    public var cacheHitRate: Double {
        let denominator = inputTokens + cacheReadTokens + cacheWriteTokens
        guard denominator > 0 else { return 0 }
        return QuotaWindow.clamp(Double(cacheReadTokens) / Double(denominator))
    }
}

/// Date range selector shared by the Dashboard toolbar and store queries.
public enum UsageDateRangeFilter: String, Codable, CaseIterable, Sendable, Identifiable {
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case ninetyDays = "90d"
    case all = "all"

    public var id: String { rawValue }

    /// Toolbar segmented picker options (`7D | 30D | 90D`).
    public static var toolbarCases: [UsageDateRangeFilter] {
        [.sevenDays, .thirtyDays, .ninetyDays]
    }

    public var dayCount: Int? {
        switch self {
        case .sevenDays: return 7
        case .thirtyDays: return 30
        case .ninetyDays: return 90
        case .all: return nil
        }
    }

    public func startDate(referenceDate: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let days = dayCount else { return nil }
        let startOfToday = calendar.startOfDay(for: referenceDate)
        return calendar.date(byAdding: .day, value: -(days - 1), to: startOfToday)
    }
}

/// Daily aggregated token & reference API cost bucket (`yyyy-MM-dd`).
public struct DailyUsageBucket: Codable, Equatable, Sendable, Identifiable {
    public var id: String { dateKey }
    public let dateKey: String
    public let date: Date
    public let inputTokens: Int
    public let outputTokens: Int
    public let thinkingTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let estimatedCostUSD: Double
    public let unpricedTokens: Int
    public let sessionCount: Int
    public let callCount: Int

    public init(
        dateKey: String,
        date: Date,
        inputTokens: Int,
        outputTokens: Int,
        thinkingTokens: Int = 0,
        cacheReadTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        totalTokens: Int,
        estimatedCostUSD: Double,
        unpricedTokens: Int = 0,
        sessionCount: Int = 0,
        callCount: Int = 0
    ) {
        self.dateKey = dateKey
        self.date = date
        self.inputTokens = max(0, inputTokens)
        self.outputTokens = max(0, outputTokens)
        self.thinkingTokens = max(0, thinkingTokens)
        self.cacheReadTokens = max(0, cacheReadTokens)
        self.cacheWriteTokens = max(0, cacheWriteTokens)
        self.totalTokens = max(0, totalTokens)
        self.estimatedCostUSD = max(0, estimatedCostUSD)
        self.unpricedTokens = max(0, unpricedTokens)
        self.sessionCount = max(0, sessionCount)
        self.callCount = max(0, callCount)
    }

    public var cachedTokens: Int {
        cacheReadTokens + cacheWriteTokens
    }
}

/// Monthly aggregated token & reference API cost bucket (`yyyy-MM`).
public struct MonthlyUsageBucket: Codable, Equatable, Sendable, Identifiable {
    public var id: String { monthKey }
    public let monthKey: String
    public let monthDate: Date
    public let inputTokens: Int
    public let outputTokens: Int
    public let thinkingTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let estimatedCostUSD: Double
    public let unpricedTokens: Int
    public let activeDays: Int
    public let sessionCount: Int
    public let dailyAverageCostUSD: Double
    public let topModelName: String?

    public init(
        monthKey: String,
        monthDate: Date,
        inputTokens: Int,
        outputTokens: Int,
        thinkingTokens: Int = 0,
        cacheReadTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        totalTokens: Int,
        estimatedCostUSD: Double,
        unpricedTokens: Int = 0,
        activeDays: Int,
        sessionCount: Int,
        dailyAverageCostUSD: Double,
        topModelName: String?
    ) {
        self.monthKey = monthKey
        self.monthDate = monthDate
        self.inputTokens = max(0, inputTokens)
        self.outputTokens = max(0, outputTokens)
        self.thinkingTokens = max(0, thinkingTokens)
        self.cacheReadTokens = max(0, cacheReadTokens)
        self.cacheWriteTokens = max(0, cacheWriteTokens)
        self.totalTokens = max(0, totalTokens)
        self.estimatedCostUSD = max(0, estimatedCostUSD)
        self.unpricedTokens = max(0, unpricedTokens)
        self.activeDays = max(0, activeDays)
        self.sessionCount = max(0, sessionCount)
        self.dailyAverageCostUSD = max(0, dailyAverageCostUSD)
        self.topModelName = topModelName
    }
}

/// Aggregated usage summary grouped by model.
public struct ModelUsageSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String { modelName }
    public let modelName: String
    public let callCount: Int
    public let sessionCount: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let thinkingTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let estimatedCostUSD: Double
    public let unpricedTokens: Int
    public let isPriced: Bool
    public let cacheHitRate: Double
    public let costShareRatio: Double

    public init(
        modelName: String,
        callCount: Int,
        sessionCount: Int,
        inputTokens: Int,
        outputTokens: Int,
        thinkingTokens: Int,
        cacheReadTokens: Int,
        cacheWriteTokens: Int,
        totalTokens: Int,
        estimatedCostUSD: Double,
        unpricedTokens: Int,
        isPriced: Bool,
        cacheHitRate: Double,
        costShareRatio: Double
    ) {
        self.modelName = modelName
        self.callCount = callCount
        self.sessionCount = sessionCount
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.thinkingTokens = thinkingTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.totalTokens = totalTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.unpricedTokens = unpricedTokens
        self.isPriced = isPriced
        self.cacheHitRate = QuotaWindow.clamp(cacheHitRate)
        self.costShareRatio = QuotaWindow.clamp(costShareRatio)
    }
}

/// Aggregated usage summary grouped by workspace or project name.
public struct ProjectUsageSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String { projectName }
    public let projectName: String
    public let sessionCount: Int
    public let callCount: Int
    public let totalTokens: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheReadTokens: Int
    public let estimatedCostUSD: Double
    public let unpricedTokens: Int
    public let lastActiveAt: Date
    public let costShareRatio: Double

    public init(
        projectName: String,
        sessionCount: Int,
        callCount: Int,
        totalTokens: Int,
        inputTokens: Int,
        outputTokens: Int,
        cacheReadTokens: Int,
        estimatedCostUSD: Double,
        unpricedTokens: Int,
        lastActiveAt: Date,
        costShareRatio: Double
    ) {
        self.projectName = projectName
        self.sessionCount = sessionCount
        self.callCount = callCount
        self.totalTokens = totalTokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.unpricedTokens = unpricedTokens
        self.lastActiveAt = lastActiveAt
        self.costShareRatio = QuotaWindow.clamp(costShareRatio)
    }
}

/// Top-level efficiency KPI summary displayed on the Dashboard overview card.
public struct DashboardEfficiencyMetrics: Codable, Equatable, Sendable {
    public let totalTokens: Int
    public let pricedTokens: Int
    public let unpricedTokens: Int
    public let totalEstimatedCostUSD: Double
    public let dailyAverageTokens: Double
    public let dailyAverageCostUSD: Double
    public let cacheHitRate: Double
    public let blendedCostPerMillionTokensUSD: Double
    public let activeDaysCount: Int
    public let totalSessionsCount: Int

    public init(
        totalTokens: Int = 0,
        pricedTokens: Int = 0,
        unpricedTokens: Int = 0,
        totalEstimatedCostUSD: Double = 0,
        dailyAverageTokens: Double = 0,
        dailyAverageCostUSD: Double = 0,
        cacheHitRate: Double = 0,
        blendedCostPerMillionTokensUSD: Double = 0,
        activeDaysCount: Int = 0,
        totalSessionsCount: Int = 0
    ) {
        self.totalTokens = max(0, totalTokens)
        self.pricedTokens = max(0, pricedTokens)
        self.unpricedTokens = max(0, unpricedTokens)
        self.totalEstimatedCostUSD = max(0, totalEstimatedCostUSD)
        self.dailyAverageTokens = max(0, dailyAverageTokens)
        self.dailyAverageCostUSD = max(0, dailyAverageCostUSD)
        self.cacheHitRate = QuotaWindow.clamp(cacheHitRate)
        self.blendedCostPerMillionTokensUSD = max(0, blendedCostPerMillionTokensUSD)
        self.activeDaysCount = max(0, activeDaysCount)
        self.totalSessionsCount = max(0, totalSessionsCount)
    }

    public static let empty = DashboardEfficiencyMetrics()
}

/// Incremental local archive scan metadata shown in the Dashboard toolbar capsule.
public struct LocalArchiveSyncStatus: Codable, Equatable, Sendable {
    public let syncedDaysCount: Int
    public let cachedFilesCount: Int
    public let lastUpdatedAt: Date?
    public let parsedSessionsCount: Int

    public init(
        syncedDaysCount: Int = 0,
        cachedFilesCount: Int = 0,
        lastUpdatedAt: Date? = nil,
        parsedSessionsCount: Int = 0
    ) {
        self.syncedDaysCount = max(0, syncedDaysCount)
        self.cachedFilesCount = max(0, cachedFilesCount)
        self.lastUpdatedAt = lastUpdatedAt
        self.parsedSessionsCount = max(0, parsedSessionsCount)
    }

    public static let empty = LocalArchiveSyncStatus()
}

/// Combined single-pass analytics snapshot computed by `UsageHistoryStore`.
public struct DashboardAnalyticsSnapshot: Equatable, Sendable {
    public let quotaSamples: [QuotaHistorySample]
    public let resetEvents: [QuotaResetEvent]
    public let sessions: [SessionTokenRecord]
    public let dailyBuckets: [DailyUsageBucket]
    public let currentMonthDailyBuckets: [DailyUsageBucket]
    public let monthlyBuckets: [MonthlyUsageBucket]
    public let modelSummaries: [ModelUsageSummary]
    public let projectSummaries: [ProjectUsageSummary]
    public let efficiencyMetrics: DashboardEfficiencyMetrics

    public init(
        quotaSamples: [QuotaHistorySample],
        resetEvents: [QuotaResetEvent],
        sessions: [SessionTokenRecord],
        dailyBuckets: [DailyUsageBucket],
        currentMonthDailyBuckets: [DailyUsageBucket] = [],
        monthlyBuckets: [MonthlyUsageBucket],
        modelSummaries: [ModelUsageSummary],
        projectSummaries: [ProjectUsageSummary],
        efficiencyMetrics: DashboardEfficiencyMetrics
    ) {
        self.quotaSamples = quotaSamples
        self.resetEvents = resetEvents
        self.sessions = sessions
        self.dailyBuckets = dailyBuckets
        self.currentMonthDailyBuckets = currentMonthDailyBuckets
        self.monthlyBuckets = monthlyBuckets
        self.modelSummaries = modelSummaries
        self.projectSummaries = projectSummaries
        self.efficiencyMetrics = efficiencyMetrics
    }
}
