import Foundation

/// Read-only parser extracting numeric token counts, session-level usage records,
/// and local session titles/summaries from local Antigravity archives (`token_usage_archive_v2.json`,
/// `token_usage_archive_v1.json`, `pricing_ledger_v1.json`, `conversation_summaries.db`, `brain/`,
/// `annotations/`, and optional `sessions/*.json|jsonl`) strictly for local macOS UI display.
public enum LocalTokenArchiveParser {
    public struct SourceBreakdown: Equatable, Sendable {
        public let combined: LocalTokens
        public let cliOnly: LocalTokens
        public let desktopOnly: LocalTokens

        public init(combined: LocalTokens, cliOnly: LocalTokens, desktopOnly: LocalTokens) {
            self.combined = combined
            self.cliOnly = cliOnly
            self.desktopOnly = desktopOnly
        }
    }

    public struct ScanResult: Equatable, Sendable {
        public let breakdown: SourceBreakdown?
        public let sessions: [SessionTokenRecord]
        public let archiveDailyBuckets: [DailyUsageBucket]
        public let syncStatus: LocalArchiveSyncStatus

        public init(
            breakdown: SourceBreakdown?,
            sessions: [SessionTokenRecord],
            archiveDailyBuckets: [DailyUsageBucket],
            syncStatus: LocalArchiveSyncStatus
        ) {
            self.breakdown = breakdown
            self.sessions = sessions
            self.archiveDailyBuckets = archiveDailyBuckets
            self.syncStatus = syncStatus
        }
    }

    private struct DayMetrics: Decodable {
        let total: Int?
        let input: Int?
        let output: Int?
        let cache: Int?
        let steps: Int?
    }

    private struct ArchiveV2: Decodable {
        struct DailyBySource: Decodable {
            let all: [String: DayMetrics]?
            let desktop: [String: DayMetrics]?
            let cli: [String: DayMetrics]?
        }
        let dailyMapBySource: DailyBySource?
    }

    private struct ArchiveV1: Decodable {
        let dailyMap: [String: DayMetrics]?
    }

    // MARK: - V1/V2 Daily Breakdown (Backward Compatible)

    public static func parse(
        data: Data,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> SourceBreakdown? {
        parseDailyBreakdownMaps(data: data)?.breakdown(referenceDate: referenceDate, calendar: calendar)
    }

    struct CachedBreakdownMaps: Sendable {
        let all: [String: Int]
        let cli: [String: Int]
        let desktop: [String: Int]

        func breakdown(referenceDate: Date, calendar: Calendar) -> SourceBreakdown {
            SourceBreakdown(
                combined: LocalTokenArchiveParser.aggregateTokenMap(all, referenceDate: referenceDate, calendar: calendar),
                cliOnly: LocalTokenArchiveParser.aggregateTokenMap(cli, referenceDate: referenceDate, calendar: calendar),
                desktopOnly: LocalTokenArchiveParser.aggregateTokenMap(desktop, referenceDate: referenceDate, calendar: calendar)
            )
        }
    }

    static func parseDailyBreakdownMaps(data: Data) -> CachedBreakdownMaps? {
        if let v2 = try? JSONDecoder().decode(ArchiveV2.self, from: data),
           let bySource = v2.dailyMapBySource {
            return CachedBreakdownMaps(
                all: (bySource.all ?? [:]).mapValues { tokenCount(for: $0) },
                cli: (bySource.cli ?? [:]).mapValues { tokenCount(for: $0) },
                desktop: (bySource.desktop ?? [:]).mapValues { tokenCount(for: $0) }
            )
        }

        if let v1 = try? JSONDecoder().decode(ArchiveV1.self, from: data),
           let dailyMap = v1.dailyMap {
            let combined = dailyMap.mapValues { tokenCount(for: $0) }
            return CachedBreakdownMaps(all: combined, cli: [:], desktop: combined)
        }

        return nil
    }

    /// Parses all daily entries from `token_usage_archive_v2.json` or `token_usage_archive_v1.json`.
    public static func parseDailyArchiveBuckets(
        data: Data,
        calendar: Calendar = .current
    ) -> [DailyUsageBucket] {
        let formatter = dayFormatter(calendar: calendar)
        let map: [String: DayMetrics]?
        if let v2 = try? JSONDecoder().decode(ArchiveV2.self, from: data),
           let all = v2.dailyMapBySource?.all {
            map = all
        } else if let v1 = try? JSONDecoder().decode(ArchiveV1.self, from: data),
                  let dailyMap = v1.dailyMap {
            map = dailyMap
        } else {
            map = nil
        }

        guard let map else { return [] }
        return map.compactMap { key, metrics in
            guard let date = formatter.date(from: key) else { return nil }
            let input = max(0, metrics.input ?? 0)
            let output = max(0, metrics.output ?? 0)
            let cache = max(0, metrics.cache ?? 0)
            let total = max(0, metrics.total ?? (input + output + cache))
            guard total > 0 else { return nil }
            return DailyUsageBucket(
                dateKey: key,
                date: date,
                inputTokens: input,
                outputTokens: output,
                thinkingTokens: 0,
                cacheReadTokens: cache,
                cacheWriteTokens: 0,
                totalTokens: total,
                estimatedCostUSD: 0,
                unpricedTokens: total,
                sessionCount: 0,
                callCount: max(0, metrics.steps ?? 0)
            )
        }
        .sorted { $0.date < $1.date }
    }

    // MARK: - Session-Level Parsing (`pricing_ledger_v1.json` & generic JSON/JSONL)

    private struct PricingLedgerFile: Decodable {
        let calls: [String: LedgerCallEntry]?
    }

    private struct LedgerCallEntry: Decodable {
        let callId: String?
        let cascadeId: String?
        let sessionId: String?
        let source: String?
        let _convDirNorm: String?
        let workspace: String?
        let project: String?
        let projectName: String?
        let cwd: String?
        let workingDir: String?
        let repo: String?
        let model: String?
        let modelLabel: String?
        let modelKey: String?
        let requestedModel: String?
        let inputTokens: Int?
        let outputTokens: Int?
        let thinkingTokens: Int?
        let cacheReadTokens: Int?
        let cacheTokens: Int?
        let cacheWriteTokens: Int?
        let totalTokens: Int?
        let durationSec: Double?
        let date: String?
        let created_at: String?
        let createdAt: String?
        let timestamp: FlexibleTimestampValue?
    }

    private enum FlexibleTimestampValue: Decodable {
        case double(Double)
        case string(String)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let num = try? container.decode(Double.self) {
                self = .double(num)
            } else if let str = try? container.decode(String.self) {
                self = .string(str)
            } else {
                throw DecodingError.typeMismatch(
                    FlexibleTimestampValue.self,
                    DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported timestamp")
                )
            }
        }
    }

    private struct GenericSessionEntry: Decodable {
        let sessionId: String?
        let id: String?
        let cascadeId: String?
        let startedAt: FlexibleTimestampValue?
        let endedAt: FlexibleTimestampValue?
        let timestamp: FlexibleTimestampValue?
        let createdAt: FlexibleTimestampValue?
        let created_at: String?
        let date: String?
        let workspace: String?
        let project: String?
        let projectName: String?
        let cwd: String?
        let workingDir: String?
        let repo: String?
        let _convDirNorm: String?
        let source: String?
        let model: String?
        let modelName: String?
        let modelLabel: String?
        let inputTokens: Int?
        let input_tokens: Int?
        let prompt_tokens: Int?
        let outputTokens: Int?
        let output_tokens: Int?
        let completion_tokens: Int?
        let thinkingTokens: Int?
        let thinking_tokens: Int?
        let reasoning_tokens: Int?
        let cacheReadTokens: Int?
        let cache_read_tokens: Int?
        let cached_tokens: Int?
        let cacheWriteTokens: Int?
        let cache_write_tokens: Int?
        let cache_creation_input_tokens: Int?
        let cacheTokens: Int?
        let totalTokens: Int?
        let total_tokens: Int?
        let callCount: Int?
        let durationSec: Double?
    }

    private struct NormalizedStep {
        let callId: String
        let sessionId: String
        let timestamp: Date
        let endTimestamp: Date
        let dateString: String?
        let projectName: String
        let modelName: String
        let source: String
        let clientSource: UsageClientSource
        let inputTokens: Int
        let outputTokens: Int
        let thinkingTokens: Int
        let cacheReadTokens: Int
        let cacheWriteTokens: Int
        let totalTokens: Int
        let callCount: Int
    }

    /// Parses `pricing_ledger_v1.json` into grouped `[SessionTokenRecord]`, gracefully handling missing fields.
    public static func parseSessionsFromPricingLedger(
        data: Data,
        calendar: Calendar = .current
    ) -> [SessionTokenRecord] {
        guard !data.isEmpty,
              let ledger = try? JSONDecoder().decode(PricingLedgerFile.self, from: data),
              let calls = ledger.calls,
              !calls.isEmpty else {
            return []
        }

        let formatter = dayFormatter(calendar: calendar)
        var steps: [NormalizedStep] = []
        steps.reserveCapacity(calls.count)

        for (key, entry) in calls {
            let sid = nonEmpty(entry.cascadeId)
                ?? nonEmpty(entry.sessionId)
                ?? sessionPrefix(fromCallId: entry.callId ?? key)
            let callId = nonEmpty(entry.callId) ?? nonEmpty(key) ?? "\(sid)#\(steps.count)"
            let start = resolveDate(
                flexible: entry.timestamp,
                isoStrings: [entry.created_at, entry.createdAt],
                dateKey: entry.date,
                formatter: formatter
            ) ?? Date(timeIntervalSince1970: 0)
            let duration = max(0, entry.durationSec ?? 0)
            let end = start.addingTimeInterval(duration)

            let rawInput = max(0, entry.inputTokens ?? 0)
            let rawOutput = max(0, entry.outputTokens ?? 0)
            let rawThinking = max(0, entry.thinkingTokens ?? 0)
            let rawCacheRead = max(0, entry.cacheReadTokens ?? 0)
            let rawCacheTotal = max(0, entry.cacheTokens ?? 0)
            let explicitCacheWrite = entry.cacheWriteTokens
            let rawCacheWrite = max(0, explicitCacheWrite ?? 0)
            let effectiveCacheRead: Int = if explicitCacheWrite != nil {
                rawCacheRead > 0 ? rawCacheRead : max(0, rawCacheTotal - rawCacheWrite)
            } else {
                max(rawCacheRead, rawCacheTotal)
            }

            let normalized = normalizeTokenComponents(
                input: rawInput,
                output: rawOutput,
                thinking: rawThinking,
                cacheRead: effectiveCacheRead,
                cacheWrite: rawCacheWrite,
                reportedTotal: entry.totalTokens
            )
            guard normalized.total > 0 else { continue }

            let source = nonEmpty(entry.source) ?? "unknown"
            let clientSource = UsageClientSource.from(rawSource: entry.source)
            let project = sanitizeProjectName(
                candidates: [
                    entry.projectName,
                    entry.project,
                    entry.workspace,
                    entry.cwd,
                    entry.workingDir,
                    entry.repo,
                    entry._convDirNorm
                ]
            )
            let model = nonEmpty(entry.modelLabel)
                ?? nonEmpty(entry.model)
                ?? nonEmpty(entry.modelKey)
                ?? nonEmpty(entry.requestedModel)
                ?? "Unknown"

            steps.append(NormalizedStep(
                callId: callId,
                sessionId: sid,
                timestamp: start,
                endTimestamp: end,
                dateString: nonEmpty(entry.date),
                projectName: project,
                modelName: model,
                source: source,
                clientSource: clientSource,
                inputTokens: normalized.input,
                outputTokens: normalized.output,
                thinkingTokens: normalized.thinking,
                cacheReadTokens: normalized.cacheRead,
                cacheWriteTokens: normalized.cacheWrite,
                totalTokens: normalized.total,
                callCount: 1
            ))
        }

        return groupStepsIntoSessions(steps, calendar: calendar)
    }

    /// Parses generic session JSON arrays, wrapped `{ "sessions": [...] }`, single objects, or JSONL files.
    public static func parseSessionsFromJSONLOrSessionFile(
        data: Data,
        fallbackSessionId: String = "session",
        calendar: Calendar = .current
    ) -> [SessionTokenRecord] {
        guard !data.isEmpty else { return [] }
        let formatter = dayFormatter(calendar: calendar)
        let decoder = JSONDecoder()

        var entries: [GenericSessionEntry] = []
        if let array = try? decoder.decode([GenericSessionEntry].self, from: data) {
            entries = array
        } else if let wrapper = try? decoder.decode(SessionArrayWrapper.self, from: data),
                  let items = wrapper.sessions ?? wrapper.records ?? wrapper.items {
            entries = items
        } else if let single = try? decoder.decode(GenericSessionEntry.self, from: data),
                  single.totalTokens != nil || single.total_tokens != nil || single.inputTokens != nil || single.input_tokens != nil || single.prompt_tokens != nil {
            entries = [single]
        } else if let text = String(data: data, encoding: .utf8) {
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, let lineData = trimmed.data(using: .utf8),
                      let entry = try? decoder.decode(GenericSessionEntry.self, from: lineData) else {
                    continue
                }
                entries.append(entry)
            }
        }

        var steps: [NormalizedStep] = []
        for (index, entry) in entries.enumerated() {
            let sid = nonEmpty(entry.sessionId)
                ?? nonEmpty(entry.cascadeId)
                ?? nonEmpty(entry.id)
                ?? "\(fallbackSessionId)-\(index)"
            let rawCallId = nonEmpty(entry.id)
            let callId = (rawCallId != nil && rawCallId != sid) ? rawCallId! : "\(sid)#\(index)"
            let started = resolveDate(
                flexible: entry.startedAt ?? entry.timestamp ?? entry.createdAt,
                isoStrings: [entry.created_at],
                dateKey: entry.date,
                formatter: formatter
            ) ?? Date(timeIntervalSince1970: 0)
            let ended = resolveDate(
                flexible: entry.endedAt,
                isoStrings: [],
                dateKey: nil,
                formatter: formatter
            ) ?? started.addingTimeInterval(max(0, entry.durationSec ?? 0))

            let rawInput = max(0, entry.inputTokens ?? entry.input_tokens ?? entry.prompt_tokens ?? 0)
            let rawOutput = max(0, entry.outputTokens ?? entry.output_tokens ?? entry.completion_tokens ?? 0)
            let rawThinking = max(0, entry.thinkingTokens ?? entry.thinking_tokens ?? entry.reasoning_tokens ?? 0)
            let rawCacheRead = max(0, entry.cacheReadTokens ?? entry.cache_read_tokens ?? entry.cached_tokens ?? 0)
            let rawCacheTotal = max(0, entry.cacheTokens ?? 0)
            let explicitCacheWrite = entry.cacheWriteTokens ?? entry.cache_write_tokens ?? entry.cache_creation_input_tokens
            let rawCacheWrite = max(0, explicitCacheWrite ?? 0)
            let effectiveCacheRead: Int = if explicitCacheWrite != nil {
                rawCacheRead > 0 ? rawCacheRead : max(0, rawCacheTotal - rawCacheWrite)
            } else {
                max(rawCacheRead, rawCacheTotal)
            }
            let reportedTotal = entry.totalTokens ?? entry.total_tokens

            let normalized = normalizeTokenComponents(
                input: rawInput,
                output: rawOutput,
                thinking: rawThinking,
                cacheRead: effectiveCacheRead,
                cacheWrite: rawCacheWrite,
                reportedTotal: reportedTotal
            )
            guard normalized.total > 0 else { continue }

            let source = nonEmpty(entry.source) ?? "unknown"
            let clientSource = UsageClientSource.from(rawSource: entry.source)
            let project = sanitizeProjectName(
                candidates: [
                    entry.projectName,
                    entry.project,
                    entry.workspace,
                    entry.cwd,
                    entry.workingDir,
                    entry.repo,
                    entry._convDirNorm
                ]
            )
            let model = nonEmpty(entry.modelName)
                ?? nonEmpty(entry.modelLabel)
                ?? nonEmpty(entry.model)
                ?? "Unknown"

            steps.append(NormalizedStep(
                callId: callId,
                sessionId: sid,
                timestamp: started,
                endTimestamp: max(started, ended),
                dateString: nonEmpty(entry.date),
                projectName: project,
                modelName: model,
                source: source,
                clientSource: clientSource,
                inputTokens: normalized.input,
                outputTokens: normalized.output,
                thinkingTokens: normalized.thinking,
                cacheReadTokens: normalized.cacheRead,
                cacheWriteTokens: normalized.cacheWrite,
                totalTokens: normalized.total,
                callCount: max(1, entry.callCount ?? 1)
            ))
        }

        return groupStepsIntoSessions(steps, calendar: calendar)
    }

    private struct SessionArrayWrapper: Decodable {
        let sessions: [GenericSessionEntry]?
        let records: [GenericSessionEntry]?
        let items: [GenericSessionEntry]?
    }

    // MARK: - Helpers

    private static func groupStepsIntoSessions(_ steps: [NormalizedStep], calendar: Calendar) -> [SessionTokenRecord] {
        guard !steps.isEmpty else { return [] }
        let grouped = Dictionary(grouping: steps, by: \.sessionId)

        return grouped.compactMap { sessionId, sessionSteps in
            guard let first = sessionSteps.first else { return nil }
            let startedAt = sessionSteps.map(\.timestamp).min() ?? first.timestamp
            let endedAt = sessionSteps.map(\.endTimestamp).max() ?? first.endTimestamp

            // Group by model inside the session to sum exact reference cost across multi-model sessions
            var modelTotals: [String: Int] = [:]
            var projectVotes: [String: Int] = [:]
            var sourceVotes: [UsageClientSource: Int] = [:]
            var totalInput = 0
            var totalOutput = 0
            var totalThinking = 0
            var totalCacheRead = 0
            var totalCacheWrite = 0
            var grandTotal = 0
            var callCount = 0
            var estimatedCost = 0.0
            var anyPriced = false
            var unpricedTokens = 0
            var callRecords: [SessionCallRecord] = []
            callRecords.reserveCapacity(sessionSteps.count)
            var seenCallIds: Set<String> = []

            for step in sessionSteps {
                totalInput += step.inputTokens
                totalOutput += step.outputTokens
                totalThinking += step.thinkingTokens
                totalCacheRead += step.cacheReadTokens
                totalCacheWrite += step.cacheWriteTokens
                grandTotal += step.totalTokens
                callCount += step.callCount

                modelTotals[step.modelName, default: 0] += step.totalTokens
                projectVotes[step.projectName, default: 0] += step.totalTokens
                sourceVotes[step.clientSource, default: 0] += step.totalTokens

                let est = TokenCostEstimator.estimate(
                    modelName: step.modelName,
                    inputTokens: step.inputTokens,
                    outputTokens: step.outputTokens,
                    thinkingTokens: step.thinkingTokens,
                    cacheReadTokens: step.cacheReadTokens,
                    cacheWriteTokens: step.cacheWriteTokens,
                    date: step.timestamp,
                    dateString: step.dateString,
                    calendar: calendar
                )
                let stepCost: Double
                if est.isPriced {
                    anyPriced = true
                    stepCost = est.estimatedCostUSD
                    estimatedCost += est.estimatedCostUSD
                } else {
                    stepCost = 0
                    unpricedTokens += step.totalTokens
                }

                var uniqueCallId = step.callId
                if seenCallIds.contains(uniqueCallId) {
                    var suffix = 2
                    while seenCallIds.contains("\(step.callId)#\(suffix)") {
                        suffix += 1
                    }
                    uniqueCallId = "\(step.callId)#\(suffix)"
                }
                seenCallIds.insert(uniqueCallId)

                callRecords.append(SessionCallRecord(
                    id: uniqueCallId,
                    timestamp: step.timestamp,
                    durationSeconds: max(0, step.endTimestamp.timeIntervalSince(step.timestamp)),
                    modelName: step.modelName,
                    inputTokens: step.inputTokens,
                    outputTokens: step.outputTokens,
                    thinkingTokens: step.thinkingTokens,
                    cacheReadTokens: step.cacheReadTokens,
                    cacheWriteTokens: step.cacheWriteTokens,
                    totalTokens: step.totalTokens,
                    estimatedCostUSD: stepCost,
                    isPriced: est.isPriced
                ))
            }

            callRecords.sort { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp < rhs.timestamp
                }
                return lhs.id < rhs.id
            }

            let primaryModel = modelTotals.max(by: { $0.value < $1.value })?.key ?? first.modelName
            let primaryProject = projectVotes.max(by: { $0.value < $1.value })?.key ?? first.projectName
            let primaryClientSource = sourceVotes.max(by: { $0.value < $1.value })?.key ?? first.clientSource

            return SessionTokenRecord(
                sessionId: sessionId,
                startedAt: startedAt,
                endedAt: endedAt,
                projectName: primaryProject,
                modelName: primaryModel,
                source: first.source,
                clientSource: primaryClientSource,
                callCount: callCount,
                inputTokens: totalInput,
                outputTokens: totalOutput,
                thinkingTokens: totalThinking,
                cacheReadTokens: totalCacheRead,
                cacheWriteTokens: totalCacheWrite,
                totalTokens: grandTotal,
                estimatedCostUSD: estimatedCost,
                isPriced: anyPriced,
                unpricedTokens: unpricedTokens,
                calls: callRecords
            )
        }
        .sorted { $0.endedAt > $1.endedAt }
    }

    private static func normalizeTokenComponents(
        input: Int,
        output: Int,
        thinking: Int,
        cacheRead: Int,
        cacheWrite: Int,
        reportedTotal: Int?
    ) -> (input: Int, output: Int, thinking: Int, cacheRead: Int, cacheWrite: Int, total: Int) {
        let cacheSum = cacheRead + cacheWrite
        if let reportedTotal, reportedTotal > 0 {
            // Antigravity pricing_ledger_v1 includes thinkingTokens inside outputTokens (`input + output + cache == total`)
            if input + output + cacheSum == reportedTotal && thinking <= output {
                return (input, output - thinking, thinking, cacheRead, cacheWrite, reportedTotal)
            }
            if input + output + thinking + cacheSum == reportedTotal {
                return (input, output, thinking, cacheRead, cacheWrite, reportedTotal)
            }
            return (input, output, thinking, cacheRead, cacheWrite, reportedTotal)
        }
        let sum = input + output + thinking + cacheSum
        return (input, output, thinking, cacheRead, cacheWrite, sum)
    }

    static func sanitizeProjectName(candidates: [String?]) -> String {
        for raw in candidates {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else { continue }
            let lastComponent = URL(fileURLWithPath: trimmed).lastPathComponent
            let lowered = lastComponent.lowercased()
            if lowered == "conversations"
                || lowered == "antigravity"
                || lowered == "antigravity cli"
                || lowered == "antigravity desktop"
                || lowered == ".gemini"
                || lowered == "/"
                || lowered.isEmpty {
                continue
            }
            // Strip any accidental leading home path components: only return the basename (or worktree project name)
            return extractWorktreeProjectName(from: lastComponent) ?? lastComponent
        }
        return SessionTokenRecord.outsideOfProjectName
    }

    private static let worktreePrefixRegex = try? NSRegularExpression(pattern: #"^\d{8}_\d{4}_([^_/]+)"#)

    private static func extractWorktreeProjectName(from component: String) -> String? {
        guard let regex = worktreePrefixRegex else { return nil }
        let range = NSRange(component.startIndex..<component.endIndex, in: component)
        guard let match = regex.firstMatch(in: component, options: [], range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: component) else {
            return nil
        }
        let extracted = String(component[captureRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        return extracted.isEmpty ? nil : extracted
    }

    private static func sessionPrefix(fromCallId callId: String) -> String {
        if let hashIndex = callId.firstIndex(of: "#") {
            let prefix = String(callId[..<hashIndex])
            if !prefix.isEmpty { return prefix }
        }
        return callId.isEmpty ? UUID().uuidString : callId
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func resolveDate(
        flexible: FlexibleTimestampValue?,
        isoStrings: [String?],
        dateKey: String?,
        formatter: DateFormatter
    ) -> Date? {
        for iso in isoStrings {
            if let parsed = AntigravityArchiveParser.parseFlexibleTimestamp(iso) {
                return parsed
            }
        }
        if let flexible {
            switch flexible {
            case .double(let numeric):
                // Epoch ms vs seconds heuristic
                if numeric > 1_000_000_000_000 {
                    return Date(timeIntervalSince1970: numeric / 1000.0)
                } else if numeric > 1_000_000_000 {
                    return Date(timeIntervalSince1970: numeric)
                }
            case .string(let str):
                if let parsed = AntigravityArchiveParser.parseFlexibleTimestamp(str) {
                    return parsed
                }
            }
        }
        if let dateKey, let parsed = formatter.date(from: dateKey) {
            return parsed
        }
        return nil
    }

    private static func dayFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    private static func aggregateTokenMap(
        _ map: [String: Int],
        referenceDate: Date,
        calendar: Calendar
    ) -> LocalTokens {
        let formatter = dayFormatter(calendar: calendar)
        let todayKey = formatter.string(from: referenceDate)
        let todayCount = max(0, map[todayKey] ?? 0)

        var weekKeys: Set<String> = []
        for offset in 0..<7 {
            if let date = calendar.date(byAdding: .day, value: -offset, to: referenceDate) {
                weekKeys.insert(formatter.string(from: date))
            }
        }

        let weekCount = weekKeys.reduce(0) { sum, key in
            sum + max(0, map[key] ?? 0)
        }

        return LocalTokens(todayTokens: todayCount, weekTokens: weekCount)
    }

    private static func tokenCount(for metrics: DayMetrics?) -> Int {
        guard let metrics else { return 0 }
        if let total = metrics.total {
            return max(0, total)
        }
        return max(0, (metrics.input ?? 0) + (metrics.output ?? 0) + (metrics.cache ?? 0))
    }
}

/// Incremental file-modification-time cache scanner for local Antigravity usage directories.
/// Reads only files whose modification timestamp or byte size changed since the previous scan.
public final class LocalArchiveIncrementalScanner: @unchecked Sendable {
    private static let metadataParserVersion = 5

    private struct FileFingerprint: Equatable {
        let modificationDate: Date?
        let fileSize: UInt64
        let timeZoneIdentifier: String
        let parserVersion: Int
    }

    private struct DatabaseFingerprint: Equatable {
        let dbMtime: Date?
        let dbSize: UInt64
        let walMtime: Date?
        let walSize: UInt64
        let parserVersion: Int
    }

    private struct SessionFilesFingerprint: Equatable {
        let components: [String: FileFingerprint]
        let parserVersion: Int
    }

    private struct CachedArchiveFile {
        let fingerprint: FileFingerprint
        let breakdownMaps: LocalTokenArchiveParser.CachedBreakdownMaps?
        let sessions: [SessionTokenRecord]
        let dailyBuckets: [DailyUsageBucket]
    }

    private struct CachedSessionFilesEntry {
        let fingerprint: SessionFilesFingerprint
        let metadata: LocalSessionMetadataResolver.SessionMetadata?
    }

    private let lock = NSLock()
    private var cache: [String: CachedArchiveFile] = [:]
    private var cachedDBFingerprint: DatabaseFingerprint?
    private var cachedDBMetadata: [String: LocalSessionMetadataResolver.SessionMetadata] = [:]
    private var cachedSessionFiles: [String: CachedSessionFilesEntry] = [:]
    private var lastScanStatus: LocalArchiveSyncStatus = .empty

    public init() {}

    public func currentSyncStatus() -> LocalArchiveSyncStatus {
        lock.lock()
        defer { lock.unlock() }
        return lastScanStatus
    }

    public func clearCache() {
        lock.lock()
        cache.removeAll()
        cachedDBFingerprint = nil
        cachedDBMetadata.removeAll()
        cachedSessionFiles.removeAll()
        lastScanStatus = .empty
        lock.unlock()
    }

    /// Scans `directoryURL` incrementally (`forceRescan == true` clears cache and re-reads all files).
    public func scan(
        directoryURL: URL,
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        forceRescan: Bool = false
    ) -> LocalTokenArchiveParser.ScanResult {
        if forceRescan {
            clearCache()
        }

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            let status = LocalArchiveSyncStatus(syncedDaysCount: 0, cachedFilesCount: 0, lastUpdatedAt: referenceDate, parsedSessionsCount: 0)
            lock.lock()
            lastScanStatus = status
            lock.unlock()
            return LocalTokenArchiveParser.ScanResult(breakdown: nil, sessions: [], archiveDailyBuckets: [], syncStatus: status)
        }

        let candidateFiles = collectCandidateFiles(in: directoryURL, fileManager: fileManager)

        var resolvedBreakdown: LocalTokenArchiveParser.SourceBreakdown?
        var sessionsById: [String: SessionTokenRecord] = [:]
        var dailyBucketsByKey: [String: DailyUsageBucket] = [:]
        var activeFileCount = 0

        for fileURL in candidateFiles {
            guard let fingerprint = readFingerprint(for: fileURL, fileManager: fileManager, timeZoneIdentifier: calendar.timeZone.identifier) else { continue }
            activeFileCount += 1

            let cacheKey = fileURL.path
            let cachedEntry: CachedArchiveFile? = lock.withLock {
                if let existing = cache[cacheKey], existing.fingerprint == fingerprint {
                    return existing
                }
                return nil
            }

            let entry: CachedArchiveFile
            if let cachedEntry {
                entry = cachedEntry
            } else {
                entry = parseFile(at: fileURL, fingerprint: fingerprint, calendar: calendar)
                lock.withLock {
                    cache[cacheKey] = entry
                }
            }

            if resolvedBreakdown == nil, let breakdownMaps = entry.breakdownMaps {
                resolvedBreakdown = breakdownMaps.breakdown(referenceDate: referenceDate, calendar: calendar)
            }
            for session in entry.sessions {
                // Prefer richer session record (higher token total or later update)
                if let existing = sessionsById[session.sessionId] {
                    if session.totalTokens >= existing.totalTokens {
                        sessionsById[session.sessionId] = session
                    }
                } else {
                    sessionsById[session.sessionId] = session
                }
            }
            for bucket in entry.dailyBuckets {
                if dailyBucketsByKey[bucket.dateKey] == nil {
                    dailyBucketsByKey[bucket.dateKey] = bucket
                }
            }
        }

        let enrichedSessions = enrichSessionsWithLocalMetadata(
            Array(sessionsById.values),
            in: directoryURL,
            fileManager: fileManager
        )
        let sessions = enrichedSessions.sorted { $0.endedAt > $1.endedAt }
        let archiveDaily = dailyBucketsByKey.values.sorted { $0.date < $1.date }

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"

        var uniqueDays = Set(archiveDaily.map(\.dateKey))
        for session in sessions {
            uniqueDays.insert(dayFormatter.string(from: session.startedAt))
        }

        let syncStatus = LocalArchiveSyncStatus(
            syncedDaysCount: uniqueDays.count,
            cachedFilesCount: activeFileCount,
            lastUpdatedAt: referenceDate,
            parsedSessionsCount: sessions.count
        )
        lock.withLock {
            lastScanStatus = syncStatus
        }

        return LocalTokenArchiveParser.ScanResult(
            breakdown: resolvedBreakdown,
            sessions: sessions,
            archiveDailyBuckets: archiveDaily,
            syncStatus: syncStatus
        )
    }

    private func collectCandidateFiles(in directoryURL: URL, fileManager: FileManager) -> [URL] {
        var urls: [URL] = []
        let primaryNames = ["token_usage_archive_v2.json", "token_usage_archive_v1.json", "pricing_ledger_v1.json"]
        for name in primaryNames {
            let candidate = directoryURL.appendingPathComponent(name)
            if fileManager.fileExists(atPath: candidate.path) {
                urls.append(candidate)
            }
        }

        let sessionsDir = directoryURL.appendingPathComponent("sessions", isDirectory: true)
        if let enumerator = fileManager.enumerator(
            at: sessionsDir,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                if ext == "json" || ext == "jsonl" {
                    urls.append(fileURL)
                }
            }
        }
        return urls
    }

    private func readFingerprint(for url: URL, fileManager: FileManager, timeZoneIdentifier: String) -> FileFingerprint? {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path) else {
            return nil
        }
        let mtime = attrs[.modificationDate] as? Date
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return FileFingerprint(
            modificationDate: mtime,
            fileSize: size,
            timeZoneIdentifier: timeZoneIdentifier,
            parserVersion: Self.metadataParserVersion
        )
    }

    private func parseFile(
        at url: URL,
        fingerprint: FileFingerprint,
        calendar: Calendar
    ) -> CachedArchiveFile {
        guard let data = try? Data(contentsOf: url) else {
            return CachedArchiveFile(fingerprint: fingerprint, breakdownMaps: nil, sessions: [], dailyBuckets: [])
        }
        let name = url.lastPathComponent
        if name == "token_usage_archive_v2.json" || name == "token_usage_archive_v1.json" {
            let breakdownMaps = LocalTokenArchiveParser.parseDailyBreakdownMaps(data: data)
            let daily = LocalTokenArchiveParser.parseDailyArchiveBuckets(data: data, calendar: calendar)
            return CachedArchiveFile(fingerprint: fingerprint, breakdownMaps: breakdownMaps, sessions: [], dailyBuckets: daily)
        }
        if name == "pricing_ledger_v1.json" {
            let sessions = LocalTokenArchiveParser.parseSessionsFromPricingLedger(data: data, calendar: calendar)
            return CachedArchiveFile(fingerprint: fingerprint, breakdownMaps: nil, sessions: sessions, dailyBuckets: [])
        }
        let sessions = LocalTokenArchiveParser.parseSessionsFromJSONLOrSessionFile(
            data: data,
            fallbackSessionId: url.deletingPathExtension().lastPathComponent,
            calendar: calendar
        )
        return CachedArchiveFile(fingerprint: fingerprint, breakdownMaps: nil, sessions: sessions, dailyBuckets: [])
    }

    private func enrichSessionsWithLocalMetadata(
        _ sessions: [SessionTokenRecord],
        in directoryURL: URL,
        fileManager: FileManager
    ) -> [SessionTokenRecord] {
        guard !sessions.isEmpty else { return [] }

        let dbMetadata = loadCachedDatabaseMetadata(in: directoryURL, fileManager: fileManager)
        var enriched: [SessionTokenRecord] = []
        enriched.reserveCapacity(sessions.count)

        for session in sessions {
            let dbMeta = dbMetadata[session.sessionId]
            let fileMeta = loadCachedSessionFilesMetadata(
                sessionId: session.sessionId,
                in: directoryURL,
                fileManager: fileManager
            )
            guard let merged = LocalSessionMetadataResolver.merge(primary: fileMeta, fallback: dbMeta) else {
                enriched.append(session)
                continue
            }

            // Prefer workspace_uris from conversation_summaries.db when ledger lacks project info.
            let resolvedProject: String? = if session.projectName == SessionTokenRecord.outsideOfProjectName {
                dbMeta?.projectName ?? merged.projectName
            } else {
                nil
            }

            enriched.append(session.withEnrichedMetadata(
                projectName: resolvedProject,
                sessionTitle: merged.resolvedTitle,
                sessionSummary: merged.summary,
                contentHighlights: merged.highlights
            ))
        }

        return enriched
    }

    private func loadCachedDatabaseMetadata(
        in directoryURL: URL,
        fileManager: FileManager
    ) -> [String: LocalSessionMetadataResolver.SessionMetadata] {
        let dbURL = directoryURL.appendingPathComponent("conversation_summaries.db", isDirectory: false)
        guard fileManager.fileExists(atPath: dbURL.path) else {
            lock.withLock {
                cachedDBFingerprint = nil
                cachedDBMetadata.removeAll()
            }
            return [:]
        }

        let walURL = directoryURL.appendingPathComponent("conversation_summaries.db-wal", isDirectory: false)
        let dbFP = readFingerprint(for: dbURL, fileManager: fileManager, timeZoneIdentifier: "")
        let walFP = readFingerprint(for: walURL, fileManager: fileManager, timeZoneIdentifier: "")
        let currentFP = DatabaseFingerprint(
            dbMtime: dbFP?.modificationDate,
            dbSize: dbFP?.fileSize ?? 0,
            walMtime: walFP?.modificationDate,
            walSize: walFP?.fileSize ?? 0,
            parserVersion: Self.metadataParserVersion
        )

        if let cached = lock.withLock({ cachedDBFingerprint == currentFP ? cachedDBMetadata : nil }) {
            return cached
        }

        let loaded = LocalSessionMetadataResolver.loadDatabaseMetadata(in: directoryURL, fileManager: fileManager)
        lock.withLock {
            cachedDBFingerprint = currentFP
            cachedDBMetadata = loaded
        }
        return loaded
    }

    private func loadCachedSessionFilesMetadata(
        sessionId: String,
        in directoryURL: URL,
        fileManager: FileManager
    ) -> LocalSessionMetadataResolver.SessionMetadata? {
        let brainDir = directoryURL
            .appendingPathComponent("brain", isDirectory: true)
            .appendingPathComponent(sessionId, isDirectory: true)
        let annotationURL = directoryURL
            .appendingPathComponent("annotations", isDirectory: true)
            .appendingPathComponent("\(sessionId).pbtxt", isDirectory: false)

        let brainExists = fileManager.fileExists(atPath: brainDir.path)
        let annotationExists = fileManager.fileExists(atPath: annotationURL.path)
        guard brainExists || annotationExists else {
            return nil
        }

        var components: [String: FileFingerprint] = [:]
        if brainExists {
            if let fp = readFingerprint(for: brainDir, fileManager: fileManager, timeZoneIdentifier: "") {
                components["brain_dir"] = fp
            }
            for name in ["task.md", "implementation_plan.md", "walkthrough.md", "task.md.metadata.json", "implementation_plan.md.metadata.json", "walkthrough.md.metadata.json"] {
                let candidate = brainDir.appendingPathComponent(name, isDirectory: false)
                if let fp = readFingerprint(for: candidate, fileManager: fileManager, timeZoneIdentifier: "") {
                    components[name] = fp
                }
            }
            let transcriptURL = brainDir
                .appendingPathComponent(".system_generated", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("transcript.jsonl", isDirectory: false)
            if let fp = readFingerprint(for: transcriptURL, fileManager: fileManager, timeZoneIdentifier: "") {
                components["transcript"] = fp
            }
        }
        if annotationExists, let fp = readFingerprint(for: annotationURL, fileManager: fileManager, timeZoneIdentifier: "") {
            components["annotation"] = fp
        }

        let fingerprint = SessionFilesFingerprint(
            components: components,
            parserVersion: Self.metadataParserVersion
        )
        let cacheKey = "\(directoryURL.path)::\(sessionId)"
        if let cached = lock.withLock({
            if let existing = cachedSessionFiles[cacheKey], existing.fingerprint == fingerprint {
                return existing
            }
            return nil
        }) {
            return cached.metadata
        }

        let parsed = LocalSessionMetadataResolver.parseSessionFiles(
            sessionId: sessionId,
            in: directoryURL,
            fileManager: fileManager
        )
        lock.withLock {
            cachedSessionFiles[cacheKey] = CachedSessionFilesEntry(fingerprint: fingerprint, metadata: parsed)
        }
        return parsed
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
