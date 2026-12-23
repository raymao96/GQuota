import Foundation

/// Parsed dual-window quota for a single pool (`Gemini` or `Antigravity`) returned by
/// Antigravity's local Language Server Connect-RPC (`RetrieveUserQuotaSummary`).
public struct AntigravityPoolQuota: Equatable, Sendable {
    public let pool: PoolKind
    public let fiveHour: QuotaWindow
    public let weekly: QuotaWindow
    public let groupDisplayName: String?

    public init(
        pool: PoolKind,
        fiveHour: QuotaWindow,
        weekly: QuotaWindow,
        groupDisplayName: String? = nil
    ) {
        self.pool = pool
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.groupDisplayName = groupDisplayName
    }
}

public enum AntigravityConnectRPCParseResult: Equatable, Sendable {
    case parsed(gemini: AntigravityPoolQuota?, antigravity: AntigravityPoolQuota?)
    case parseError(reason: String)
}

/// Pure parser for Antigravity local Language Server Connect-RPC responses
/// (`RetrieveUserQuotaSummary` primary and `GetUserStatus` 5H-only fallback).
public enum AntigravityConnectRPCParser {
    private enum WindowSlot {
        case fiveHour
        case weekly
    }

    private struct SummaryEnvelope: Decodable {
        let response: SummaryBody?
        let groups: [GroupPayload]?
        let buckets: [BucketPayload]?

        var resolvedGroups: [GroupPayload]? {
            response?.groups ?? groups
        }

        var resolvedBuckets: [BucketPayload]? {
            response?.buckets ?? buckets
        }
    }

    private struct SummaryBody: Decodable {
        let groups: [GroupPayload]?
        let buckets: [BucketPayload]?
    }

    private struct GroupPayload: Decodable {
        let groupId: String?
        let displayName: String?
        let disabled: Bool?
        let buckets: [BucketPayload]?
    }

    private struct BucketRemainingPayload: Decodable {
        let remainingFraction: Double?
        let resetTime: FlexibleTimestamp?
        let windowRefreshesAt: FlexibleTimestamp?

        enum CodingKeys: String, CodingKey {
            case remainingFraction
            case resetTime
            case windowRefreshesAt
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.resetTime = try container.decodeIfPresent(FlexibleTimestamp.self, forKey: .resetTime)
            self.windowRefreshesAt = try container.decodeIfPresent(FlexibleTimestamp.self, forKey: .windowRefreshesAt)

            if let doubleVal = try? container.decodeIfPresent(Double.self, forKey: .remainingFraction) {
                self.remainingFraction = doubleVal
            } else if let strVal = try? container.decodeIfPresent(String.self, forKey: .remainingFraction),
                      let parsed = Double(strVal) {
                self.remainingFraction = parsed
            } else {
                self.remainingFraction = nil
            }
        }
    }

    private struct BucketPayload: Decodable {
        let bucketId: String?
        let modelId: String?
        let displayName: String?
        let window: String?
        let windowType: String?
        let remainingFraction: Double?
        let remaining: BucketRemainingPayload?
        let resetTime: FlexibleTimestamp?
        let windowRefreshesAt: FlexibleTimestamp?
        let disabled: Bool?

        init(
            bucketId: String?,
            modelId: String?,
            displayName: String?,
            window: String?,
            windowType: String?,
            remainingFraction: Double?,
            remaining: BucketRemainingPayload?,
            resetTime: FlexibleTimestamp?,
            windowRefreshesAt: FlexibleTimestamp?,
            disabled: Bool?
        ) {
            self.bucketId = bucketId
            self.modelId = modelId
            self.displayName = displayName
            self.window = window
            self.windowType = windowType
            self.remainingFraction = remainingFraction
            self.remaining = remaining
            self.resetTime = resetTime
            self.windowRefreshesAt = windowRefreshesAt
            self.disabled = disabled
        }

        enum CodingKeys: String, CodingKey {
            case bucketId
            case modelId
            case displayName
            case window
            case windowType
            case remainingFraction
            case remaining
            case resetTime
            case windowRefreshesAt
            case disabled
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.bucketId = try container.decodeIfPresent(String.self, forKey: .bucketId)
            self.modelId = try container.decodeIfPresent(String.self, forKey: .modelId)
            self.displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
            self.window = try container.decodeIfPresent(String.self, forKey: .window)
            self.windowType = try container.decodeIfPresent(String.self, forKey: .windowType)
            self.disabled = try container.decodeIfPresent(Bool.self, forKey: .disabled)
            self.remaining = try container.decodeIfPresent(BucketRemainingPayload.self, forKey: .remaining)
            self.resetTime = try container.decodeIfPresent(FlexibleTimestamp.self, forKey: .resetTime)
            self.windowRefreshesAt = try container.decodeIfPresent(FlexibleTimestamp.self, forKey: .windowRefreshesAt)

            if let doubleVal = try? container.decodeIfPresent(Double.self, forKey: .remainingFraction) {
                self.remainingFraction = doubleVal
            } else if let strVal = try? container.decodeIfPresent(String.self, forKey: .remainingFraction),
                      let parsed = Double(strVal) {
                self.remainingFraction = parsed
            } else {
                self.remainingFraction = nil
            }
        }

        var resolvedRemainingFraction: Double? {
            remainingFraction ?? remaining?.remainingFraction
        }

        var resolvedResetTime: FlexibleTimestamp? {
            resetTime ?? remaining?.resetTime ?? windowRefreshesAt ?? remaining?.windowRefreshesAt
        }
    }

    private struct FlexibleTimestamp: Decodable {
        let date: Date?

        private struct ProtoTimestamp: Decodable {
            let seconds: FlexibleInt64?
            let nanos: Int?
        }

        private struct FlexibleInt64: Decodable {
            let value: Int64?
            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let intVal = try? container.decode(Int64.self) {
                    value = intVal
                } else if let strVal = try? container.decode(String.self), let parsed = Int64(strVal) {
                    value = parsed
                } else {
                    value = nil
                }
            }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let isoString = try? container.decode(String.self) {
                self.date = AntigravityArchiveParser.parseFlexibleTimestamp(isoString)
                return
            }
            if let epochSeconds = try? container.decode(Double.self) {
                self.date = Date(timeIntervalSince1970: epochSeconds)
                return
            }
            if let proto = try? container.decode(ProtoTimestamp.self), let seconds = proto.seconds?.value {
                let nanos = TimeInterval(proto.nanos ?? 0) / 1_000_000_000.0
                self.date = Date(timeIntervalSince1970: TimeInterval(seconds) + nanos)
                return
            }
            self.date = nil
        }
    }

    // MARK: - RetrieveUserQuotaSummary

    public static func parseRetrieveUserQuotaSummary(data: Data, now: Date = Date()) -> AntigravityConnectRPCParseResult {
        guard !data.isEmpty else {
            return .parseError(reason: "Empty Connect-RPC response")
        }

        guard let envelope = try? JSONDecoder().decode(SummaryEnvelope.self, from: data) else {
            return .parseError(reason: "Invalid Connect-RPC JSON payload")
        }

        guard let groups = envelope.resolvedGroups, !groups.isEmpty else {
            return .parseError(reason: "Missing quota groups in Connect-RPC payload")
        }

        var geminiFiveHour: QuotaWindow?
        var geminiWeekly: QuotaWindow?
        var geminiName: String?

        var agyFiveHour: QuotaWindow?
        var agyWeekly: QuotaWindow?
        var agyName: String?

        for group in groups {
            if group.disabled == true {
                continue
            }
            let buckets = group.buckets ?? []
            guard let pool = classifyPool(group: group, buckets: buckets) else {
                continue
            }

            var groupFiveHour: QuotaWindow?
            var groupWeekly: QuotaWindow?

            for bucket in buckets {
                // Skip explicitly disabled buckets
                if bucket.disabled == true {
                    continue
                }
                guard let slot = classifyWindow(bucket: bucket),
                      let resetAt = bucket.resolvedResetTime?.date else {
                    continue
                }

                // Proto3 omits zero-value `remainingFraction` fields on exhausted active buckets -> treat as 0.0
                let ratio = QuotaWindow.clamp(bucket.resolvedRemainingFraction ?? 0.0)
                let duration = slot == .fiveHour ? QuotaWindow.fiveHourDuration : QuotaWindow.weeklyDuration
                let window = QuotaWindow(remainingRatio: ratio, resetAt: resetAt, windowDuration: duration)

                switch slot {
                case .fiveHour:
                    groupFiveHour = pickMoreConstrained(existing: groupFiveHour, candidate: window)
                case .weekly:
                    groupWeekly = pickMoreConstrained(existing: groupWeekly, candidate: window)
                }
            }

            switch pool {
            case .gemini:
                if let fh = groupFiveHour {
                    geminiFiveHour = pickMoreConstrained(existing: geminiFiveHour, candidate: fh)
                }
                if let wk = groupWeekly {
                    geminiWeekly = pickMoreConstrained(existing: geminiWeekly, candidate: wk)
                }
                geminiName = geminiName ?? group.displayName
            case .antigravity:
                if let fh = groupFiveHour {
                    agyFiveHour = pickMoreConstrained(existing: agyFiveHour, candidate: fh)
                }
                if let wk = groupWeekly {
                    agyWeekly = pickMoreConstrained(existing: agyWeekly, candidate: wk)
                }
                agyName = agyName ?? group.displayName
            }
        }

        let geminiPool: AntigravityPoolQuota? = if let fh = geminiFiveHour, let wk = geminiWeekly {
            AntigravityPoolQuota(pool: .gemini, fiveHour: fh, weekly: wk, groupDisplayName: geminiName)
        } else {
            nil
        }

        let agyPool: AntigravityPoolQuota? = if let fh = agyFiveHour, let wk = agyWeekly {
            AntigravityPoolQuota(pool: .antigravity, fiveHour: fh, weekly: wk, groupDisplayName: agyName)
        } else {
            nil
        }

        guard geminiPool != nil || agyPool != nil else {
            return .parseError(reason: "No active 5H/Weekly quota buckets found")
        }

        return .parsed(gemini: geminiPool, antigravity: agyPool)
    }

    // MARK: - retrieveUserQuota (Cloud fallback buckets[])

    /// Parses fallback `v1internal:retrieveUserQuota` responses containing flat `buckets[]`
    /// with `remainingFraction` (or `remaining.remainingFraction`) and `resetTime`.
    public static func parseRetrieveUserQuota(data: Data, now: Date = Date()) -> AntigravityConnectRPCParseResult {
        guard !data.isEmpty else {
            return .parseError(reason: "Empty retrieveUserQuota response")
        }
        guard let envelope = try? JSONDecoder().decode(SummaryEnvelope.self, from: data) else {
            return .parseError(reason: "Invalid retrieveUserQuota JSON payload")
        }
        if let groups = envelope.resolvedGroups, !groups.isEmpty {
            return parseRetrieveUserQuotaSummary(data: data, now: now)
        }
        guard let buckets = envelope.resolvedBuckets, !buckets.isEmpty else {
            return .parseError(reason: "Missing buckets in retrieveUserQuota payload")
        }

        var geminiFiveHour: QuotaWindow?
        var geminiWeekly: QuotaWindow?
        var geminiFallback: QuotaWindow?

        var agyFiveHour: QuotaWindow?
        var agyWeekly: QuotaWindow?
        var agyFallback: QuotaWindow?

        for bucket in buckets {
            if bucket.disabled == true {
                continue
            }
            guard let resetAt = bucket.resolvedResetTime?.date else {
                continue
            }
            let ratio = QuotaWindow.clamp(bucket.resolvedRemainingFraction ?? 0.0)
            let pool = classifyBucketPool(bucket)

            if let slot = classifyWindow(bucket: bucket) {
                let duration = slot == .fiveHour ? QuotaWindow.fiveHourDuration : QuotaWindow.weeklyDuration
                let window = QuotaWindow(remainingRatio: ratio, resetAt: resetAt, windowDuration: duration)
                switch (pool, slot) {
                case (.gemini, .fiveHour):
                    geminiFiveHour = pickMoreConstrained(existing: geminiFiveHour, candidate: window)
                case (.gemini, .weekly):
                    geminiWeekly = pickMoreConstrained(existing: geminiWeekly, candidate: window)
                case (.antigravity, .fiveHour):
                    agyFiveHour = pickMoreConstrained(existing: agyFiveHour, candidate: window)
                case (.antigravity, .weekly):
                    agyWeekly = pickMoreConstrained(existing: agyWeekly, candidate: window)
                }
            } else {
                let window = QuotaWindow(remainingRatio: ratio, resetAt: resetAt, windowDuration: QuotaWindow.fiveHourDuration)
                switch pool {
                case .gemini:
                    geminiFallback = pickMoreConstrained(existing: geminiFallback, candidate: window)
                case .antigravity:
                    agyFallback = pickMoreConstrained(existing: agyFallback, candidate: window)
                }
            }
        }

        let resolvedGeminiFH = geminiFiveHour ?? geminiFallback
        let resolvedGeminiWK = geminiWeekly ?? resolvedGeminiFH.map {
            QuotaWindow(remainingRatio: $0.remainingRatio, resetAt: $0.resetAt, windowDuration: QuotaWindow.weeklyDuration)
        }
        let geminiPool = resolvedGeminiFH.flatMap { fh in
            resolvedGeminiWK.map { wk in
                AntigravityPoolQuota(pool: .gemini, fiveHour: fh, weekly: wk, groupDisplayName: "Gemini (retrieveUserQuota)")
            }
        }

        let resolvedAgyFH = agyFiveHour ?? agyFallback
        let resolvedAgyWK = agyWeekly ?? resolvedAgyFH.map {
            QuotaWindow(remainingRatio: $0.remainingRatio, resetAt: $0.resetAt, windowDuration: QuotaWindow.weeklyDuration)
        }
        let agyPool = resolvedAgyFH.flatMap { fh in
            resolvedAgyWK.map { wk in
                AntigravityPoolQuota(pool: .antigravity, fiveHour: fh, weekly: wk, groupDisplayName: "Antigravity (retrieveUserQuota)")
            }
        }

        guard geminiPool != nil || agyPool != nil else {
            return .parseError(reason: "No valid buckets found in retrieveUserQuota payload")
        }
        return .parsed(gemini: geminiPool, antigravity: agyPool)
    }

    // MARK: - GetUserStatus (5H-only fallback)

    private struct GetUserStatusEnvelope: Decodable {
        struct UserStatus: Decodable {
            struct CascadeModelConfigData: Decodable {
                struct ClientModelConfig: Decodable {
                    struct QuotaInfo: Decodable {
                        let remainingFraction: Double?
                        let resetTime: FlexibleTimestamp?
                    }
                    let label: String?
                    let quotaInfo: QuotaInfo?
                }
                let clientModelConfigs: [ClientModelConfig]?
            }
            let cascadeModelConfigData: CascadeModelConfigData?
        }
        let userStatus: UserStatus?
    }

    /// Parses 5H-only model quota information from `GetUserStatus` when `RetrieveUserQuotaSummary` is unsupported.
    public static func parseGetUserStatusFiveHourOnly(data: Data) -> (gemini: QuotaWindow?, antigravity: QuotaWindow?)? {
        guard !data.isEmpty,
              let envelope = try? JSONDecoder().decode(GetUserStatusEnvelope.self, from: data),
              let configs = envelope.userStatus?.cascadeModelConfigData?.clientModelConfigs,
              !configs.isEmpty else {
            return nil
        }

        var geminiFiveHour: QuotaWindow?
        var agyFiveHour: QuotaWindow?

        for config in configs {
            guard let label = config.label?.lowercased(),
                  let quotaInfo = config.quotaInfo,
                  let resetAt = quotaInfo.resetTime?.date else {
                continue
            }
            let ratio = QuotaWindow.clamp(quotaInfo.remainingFraction ?? 0.0)
            let window = QuotaWindow(
                remainingRatio: ratio,
                resetAt: resetAt,
                windowDuration: QuotaWindow.fiveHourDuration
            )

            if label.contains("claude") || label.contains("gpt") || label.contains("antigravity") {
                agyFiveHour = pickMoreConstrained(existing: agyFiveHour, candidate: window)
            } else if label.contains("gemini") {
                geminiFiveHour = pickMoreConstrained(existing: geminiFiveHour, candidate: window)
            }
        }

        guard geminiFiveHour != nil || agyFiveHour != nil else {
            return nil
        }
        return (gemini: geminiFiveHour, antigravity: agyFiveHour)
    }

    // MARK: - Web Session Unified Parser

    /// Parses web-intercepted Antigravity quota JSON payloads across `retrieveUserQuotaSummary`,
    /// `retrieveUserQuota`, `fetchAvailableModels`, and `getUsageInfo` schemas.
    public static func parseWebQuotaPayload(data: Data, now: Date = Date()) -> AntigravityConnectRPCParseResult {
        let normalized = stripXSSIPrefixIfNeeded(data)
        guard !normalized.isEmpty else {
            return .parseError(reason: "Empty Antigravity web payload")
        }

        let summaryResult = parseRetrieveUserQuotaSummary(data: normalized, now: now)
        if case .parsed = summaryResult {
            return summaryResult
        }
        let retrieveResult = parseRetrieveUserQuota(data: normalized, now: now)
        if case .parsed = retrieveResult {
            return retrieveResult
        }
        if let modelsParsed = parseFetchAvailableModels(data: normalized, now: now) {
            return modelsParsed
        }
        if let text = String(data: normalized, encoding: .utf8),
           let domParsed = parseWebModelsAndUsageDOM(text: text, now: now) {
            return domParsed
        }
        if let usageInfoParsed = parseGetUsageInfoPools(data: normalized, now: now) {
            return usageInfoParsed
        }
        return .parseError(reason: "Unsupported Antigravity web quota structure")
    }

    private struct FetchAvailableModelsEnvelope: Decodable {
        struct ModelEntry: Decodable {
            struct QuotaInfo: Decodable {
                let remainingFraction: Double?
                let percentageUsed: Double?
                let resetTime: FlexibleTimestamp?
                let windowRefreshesAt: FlexibleTimestamp?
            }
            let modelId: String?
            let displayName: String?
            let window: String?
            let windowType: String?
            let quotaInfo: QuotaInfo?
            let remainingFraction: Double?
            let percentageUsed: Double?
            let resetTime: FlexibleTimestamp?
            let windowRefreshesAt: FlexibleTimestamp?
        }
        let models: [String: ModelEntry]?
        let response: ResponseWrapper?
        struct ResponseWrapper: Decodable {
            let models: [String: ModelEntry]?
        }

        var resolvedModels: [String: ModelEntry]? {
            response?.models ?? models
        }
    }

    private static func parseFetchAvailableModels(data: Data, now: Date) -> AntigravityConnectRPCParseResult? {
        guard let envelope = try? JSONDecoder().decode(FetchAvailableModelsEnvelope.self, from: data),
              let models = envelope.resolvedModels,
              !models.isEmpty else {
            return nil
        }

        var geminiFiveHour: QuotaWindow?
        var geminiWeekly: QuotaWindow?
        var geminiFallback: QuotaWindow?
        var agyFiveHour: QuotaWindow?
        var agyWeekly: QuotaWindow?
        var agyFallback: QuotaWindow?

        for (key, entry) in models {
            let resetAt = entry.quotaInfo?.resetTime?.date
                ?? entry.quotaInfo?.windowRefreshesAt?.date
                ?? entry.resetTime?.date
                ?? entry.windowRefreshesAt?.date
            guard let resetAt else { continue }

            let rawFraction: Double? = entry.quotaInfo?.remainingFraction
                ?? entry.remainingFraction
                ?? entry.quotaInfo?.percentageUsed.map { used in
                    let norm = (used > 1.0 && used <= 100.0) ? (used / 100.0) : used
                    return 1.0 - norm
                }
                ?? entry.percentageUsed.map { used in
                    let norm = (used > 1.0 && used <= 100.0) ? (used / 100.0) : used
                    return 1.0 - norm
                }

            guard let fraction = rawFraction else { continue }
            let ratio = QuotaWindow.clamp(fraction)

            let combinedName = [key, entry.modelId, entry.displayName]
                .compactMap { $0?.lowercased() }
                .joined(separator: " ")
            let pool: PoolKind = combinedName.contains("gemini") ? .gemini : .antigravity

            let bucketProxy = BucketPayload(
                bucketId: key,
                modelId: entry.modelId ?? key,
                displayName: entry.displayName,
                window: entry.window,
                windowType: entry.windowType,
                remainingFraction: ratio,
                remaining: nil,
                resetTime: nil,
                windowRefreshesAt: nil,
                disabled: false
            )
            if let slot = classifyWindow(bucket: bucketProxy) {
                let duration = slot == .fiveHour ? QuotaWindow.fiveHourDuration : QuotaWindow.weeklyDuration
                let win = QuotaWindow(remainingRatio: ratio, resetAt: resetAt, windowDuration: duration)
                switch (pool, slot) {
                case (.gemini, .fiveHour):
                    geminiFiveHour = pickMoreConstrained(existing: geminiFiveHour, candidate: win)
                case (.gemini, .weekly):
                    geminiWeekly = pickMoreConstrained(existing: geminiWeekly, candidate: win)
                case (.antigravity, .fiveHour):
                    agyFiveHour = pickMoreConstrained(existing: agyFiveHour, candidate: win)
                case (.antigravity, .weekly):
                    agyWeekly = pickMoreConstrained(existing: agyWeekly, candidate: win)
                }
            } else {
                let win = QuotaWindow(remainingRatio: ratio, resetAt: resetAt, windowDuration: QuotaWindow.fiveHourDuration)
                switch pool {
                case .gemini:
                    geminiFallback = pickMoreConstrained(existing: geminiFallback, candidate: win)
                case .antigravity:
                    agyFallback = pickMoreConstrained(existing: agyFallback, candidate: win)
                }
            }
        }

        let resolvedGeminiFH = geminiFiveHour ?? geminiFallback
        let resolvedGeminiWK = geminiWeekly ?? resolvedGeminiFH.map {
            QuotaWindow(remainingRatio: $0.remainingRatio, resetAt: $0.resetAt, windowDuration: QuotaWindow.weeklyDuration)
        }
        let geminiPool = resolvedGeminiFH.flatMap { fh in
            resolvedGeminiWK.map { wk in
                AntigravityPoolQuota(pool: .gemini, fiveHour: fh, weekly: wk, groupDisplayName: "Gemini (fetchAvailableModels)")
            }
        }

        let resolvedAgyFH = agyFiveHour ?? agyFallback
        let resolvedAgyWK = agyWeekly ?? resolvedAgyFH.map {
            QuotaWindow(remainingRatio: $0.remainingRatio, resetAt: $0.resetAt, windowDuration: QuotaWindow.weeklyDuration)
        }
        let agyPool = resolvedAgyFH.flatMap { fh in
            resolvedAgyWK.map { wk in
                AntigravityPoolQuota(pool: .antigravity, fiveHour: fh, weekly: wk, groupDisplayName: "Antigravity (fetchAvailableModels)")
            }
        }

        guard geminiPool != nil || agyPool != nil else { return nil }
        return .parsed(gemini: geminiPool, antigravity: agyPool)
    }

    private static func parseGetUsageInfoPools(data: Data, now: Date) -> AntigravityConnectRPCParseResult? {
        let normalized = stripXSSIPrefixIfNeeded(data)
        guard let str = String(data: normalized, encoding: .utf8) else {
            return nil
        }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else {
            return nil
        }
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: trimmed, now: now) else {
            return nil
        }
        let pool = AntigravityPoolQuota(
            pool: .antigravity,
            fiveHour: fh,
            weekly: wk,
            groupDisplayName: "Antigravity (getUsageInfo)"
        )
        return .parsed(gemini: nil, antigravity: pool)
    }

    private static func stripXSSIPrefixIfNeeded(_ data: Data) -> Data {
        guard let str = String(data: data, encoding: .utf8) else { return data }
        var trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(")]}'") {
            if let newline = trimmed.range(of: "\n") {
                trimmed = String(trimmed[newline.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                trimmed = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return Data(trimmed.utf8)
        }
        return data
    }

    /// Produces a strictly redacted summary containing only group/bucket identifiers or JSON key skeleton (zero PII/tokens).
    public static func redactedStructureSummary(from data: Data) -> String {
        let normalized = stripXSSIPrefixIfNeeded(data)
        if let envelope = try? JSONDecoder().decode(SummaryEnvelope.self, from: normalized) {
            if let groups = envelope.resolvedGroups {
                var lines: [String] = []
                for group in groups {
                    let name = group.displayName ?? group.groupId ?? "<unnamed>"
                    let disabledTag = group.disabled == true ? " [disabled]" : ""
                    let bucketDesc = (group.buckets ?? []).map(redactBucketSummary).joined(separator: ", ")
                    lines.append("- group=\(name)\(disabledTag): [\(bucketDesc)]")
                }
                return lines.isEmpty ? "<empty groups>" : lines.joined(separator: "\n")
            }
            if let buckets = envelope.resolvedBuckets {
                let bucketDesc = buckets.map(redactBucketSummary).joined(separator: ", ")
                return buckets.isEmpty ? "<empty buckets>" : "- buckets: [\(bucketDesc)]"
            }
        }
        if let object = try? JSONSerialization.jsonObject(with: normalized) {
            let skeleton = redactJSONObject(object, depth: 0)
            if let out = try? JSONSerialization.data(withJSONObject: skeleton, options: [.prettyPrinted, .sortedKeys]),
               let str = String(data: out, encoding: .utf8) {
                return str
            }
        }
        if let text = String(data: normalized, encoding: .utf8),
           case .parsed(let gemini, let agy) = parseWebModelsAndUsageDOM(text: text, now: Date()) {
            return "Models & Usage DOM (gemini=\(gemini != nil ? "ok" : "missing"), antigravity=\(agy != nil ? "ok" : "missing"))"
        }
        return "<invalid Connect-RPC/Web payload>"
    }

    // MARK: - Antigravity Web Settings > Models & Usage DOM Parser

    /// Parses the rendered `Models & Usage` screen on `https://antigravity.google.com/remote?settingsOpen=true&settingsScreen=Models`,
    /// extracting `Gemini Models` and `Claude and GPT models` weekly and 5-hour remaining percentages + relative refresh countdowns.
    public static func parseWebModelsAndUsageDOM(text: String, now: Date = Date()) -> AntigravityConnectRPCParseResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        guard lower.contains("weekly limit") || lower.contains("five hour limit") || lower.contains("5-hour limit") || lower.contains("5 hour limit") else {
            return nil
        }

        let geminiRange = trimmed.range(of: "gemini models", options: [.caseInsensitive])
        let claudeRange = trimmed.range(of: "claude and gpt models", options: [.caseInsensitive])
            ?? trimmed.range(of: "claude & gpt", options: [.caseInsensitive])

        var geminiSection: String?
        var claudeSection: String?

        if let g = geminiRange, let c = claudeRange {
            if g.lowerBound < c.lowerBound {
                geminiSection = String(trimmed[g.lowerBound..<c.lowerBound])
                claudeSection = String(trimmed[c.lowerBound...])
            } else {
                claudeSection = String(trimmed[c.lowerBound..<g.lowerBound])
                geminiSection = String(trimmed[g.lowerBound...])
            }
        } else if let c = claudeRange {
            claudeSection = String(trimmed[c.lowerBound...])
        } else if let g = geminiRange {
            geminiSection = String(trimmed[g.lowerBound...])
        } else {
            claudeSection = trimmed
        }

        let geminiPool = geminiSection.flatMap { parseModelsUsageSection($0, pool: .gemini, displayName: "Gemini Models", now: now) }
        let agyPool = claudeSection.flatMap { parseModelsUsageSection($0, pool: .antigravity, displayName: "Claude and GPT models", now: now) }

        guard geminiPool != nil || agyPool != nil else { return nil }
        return .parsed(gemini: geminiPool, antigravity: agyPool)
    }

    private static func parseModelsUsageSection(
        _ section: String,
        pool: PoolKind,
        displayName: String,
        now: Date
    ) -> AntigravityPoolQuota? {
        let weeklyRange = section.range(of: "weekly limit remaining", options: [.caseInsensitive])
            ?? section.range(of: "weekly limit", options: [.caseInsensitive])
        let fiveHourRange = section.range(of: "five hour limit remaining", options: [.caseInsensitive])
            ?? section.range(of: "5-hour limit remaining", options: [.caseInsensitive])
            ?? section.range(of: "5 hour limit remaining", options: [.caseInsensitive])
            ?? section.range(of: "five hour limit", options: [.caseInsensitive])
            ?? section.range(of: "5-hour limit", options: [.caseInsensitive])
            ?? section.range(of: "5 hour limit", options: [.caseInsensitive])

        var weeklySlice: String?
        var fiveHourSlice: String?

        if let w = weeklyRange, let f = fiveHourRange {
            if w.lowerBound < f.lowerBound {
                weeklySlice = String(section[w.lowerBound..<f.lowerBound])
                fiveHourSlice = String(section[f.lowerBound...])
            } else {
                fiveHourSlice = String(section[f.lowerBound..<w.lowerBound])
                weeklySlice = String(section[w.lowerBound...])
            }
        } else if let w = weeklyRange {
            weeklySlice = String(section[w.lowerBound...])
        } else if let f = fiveHourRange {
            fiveHourSlice = String(section[f.lowerBound...])
        }

        let weeklyWindow = weeklySlice.flatMap { parseDOMWindowSlice($0, duration: QuotaWindow.weeklyDuration, now: now) }
        let fiveHourWindow = fiveHourSlice.flatMap { parseDOMWindowSlice($0, duration: QuotaWindow.fiveHourDuration, now: now) }

        guard let fh = fiveHourWindow, let wk = weeklyWindow else { return nil }
        return AntigravityPoolQuota(pool: pool, fiveHour: fh, weekly: wk, groupDisplayName: displayName)
    }

    private static func parseDOMWindowSlice(_ slice: String, duration: TimeInterval, now: Date) -> QuotaWindow? {
        guard let pctRegex = try? NSRegularExpression(pattern: "(\\d{1,3}(?:\\.\\d+)?)\\s*%") else {
            return nil
        }
        let nsRange = NSRange(slice.startIndex..<slice.endIndex, in: slice)
        guard let match = pctRegex.firstMatch(in: slice, range: nsRange),
              match.numberOfRanges >= 2,
              let numRange = Range(match.range(at: 1), in: slice),
              let pctValue = Double(slice[numRange]) else {
            return nil
        }

        let ratio = QuotaWindow.clamp(pctValue / 100.0)
        if let relativeSeconds = parseRelativeRefreshDuration(slice) {
            return QuotaWindow(
                remainingRatio: ratio,
                resetAt: now.addingTimeInterval(relativeSeconds),
                windowDuration: duration
            )
        }
        return QuotaWindow(
            remainingRatio: ratio,
            resetAt: now.addingTimeInterval(duration),
            windowDuration: duration
        )
    }

    private static func parseRelativeRefreshDuration(_ text: String) -> TimeInterval? {
        let lower = text.lowercased()
        let searchTarget: String
        if let refreshIdx = lower.range(of: "refresh") ?? lower.range(of: "reset") ?? lower.range(of: "重置") {
            searchTarget = String(lower[refreshIdx.lowerBound...])
        } else {
            return nil
        }

        var totalSeconds: TimeInterval = 0
        var matchedAny = false
        let patterns: [(String, TimeInterval)] = [
            ("(\\d+)\\s*(?:days?|天)", 86_400),
            ("(\\d+)\\s*(?:hours?|hrs?|小時|小时)", 3_600),
            ("(\\d+)\\s*(?:minutes?|mins?|分鐘|分钟)", 60)
        ]

        for (pattern, multiplier) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(searchTarget.startIndex..<searchTarget.endIndex, in: searchTarget)
            if let match = regex.firstMatch(in: searchTarget, range: range),
               match.numberOfRanges >= 2,
               let numRange = Range(match.range(at: 1), in: searchTarget),
               let val = Double(searchTarget[numRange]) {
                totalSeconds += val * multiplier
                matchedAny = true
            }
        }
        return matchedAny && totalSeconds > 0 ? totalSeconds : nil
    }

    private static func redactJSONObject(_ object: Any, depth: Int) -> Any {
        if depth > 4 { return "<nested>" }
        if let dict = object as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                out[k] = redactJSONObject(v, depth: depth + 1)
            }
            return out
        }
        if let array = object as? [Any] {
            guard let first = array.first else { return [] }
            return [redactJSONObject(first, depth: depth + 1)]
        }
        if object is NSNumber { return "<number>" }
        if object is String { return "<string>" }
        if object is NSNull { return "<null>" }
        return "<value>"
    }

    private static func redactBucketSummary(_ bucket: BucketPayload) -> String {
        let w = bucket.window ?? bucket.windowType ?? bucket.bucketId ?? bucket.modelId ?? "unknown"
        let d = bucket.disabled == true ? ":disabled" : ""
        let hasReset = bucket.resolvedResetTime?.date != nil ? "reset=ok" : "reset=missing"
        let fracTag = bucket.resolvedRemainingFraction != nil ? "frac=present" : "frac=omitted(0.0)"
        return "\(w)\(d)(\(fracTag),\(hasReset))"
    }

    // MARK: - Helpers

    private static func classifyBucketPool(_ bucket: BucketPayload) -> PoolKind {
        let combined = [bucket.modelId, bucket.bucketId, bucket.displayName]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        if combined.contains("gemini") {
            return .gemini
        }
        return .antigravity
    }

    private static func classifyPool(group: GroupPayload, buckets: [BucketPayload]) -> PoolKind? {
        let parts = [group.displayName, group.groupId] + buckets.map(\.bucketId)
        let combined = parts.compactMap { $0?.lowercased() }.joined(separator: " ")

        if combined.contains("claude")
            || combined.contains("gpt")
            || combined.contains("3p")
            || combined.contains("antigravity")
            || combined.contains("anthropic")
            || combined.contains("openai")
            || combined.contains("third") {
            return .antigravity
        }
        if combined.contains("gemini") {
            return .gemini
        }
        return nil
    }

    private static func classifyWindow(bucket: BucketPayload) -> WindowSlot? {
        if let rawWindow = (bucket.window ?? bucket.windowType)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if rawWindow == "5h"
                || rawWindow == "5_h"
                || rawWindow == "five_hour"
                || rawWindow == "5_hour"
                || rawWindow == "fivehour"
                || rawWindow == "five_hourly"
                || rawWindow == "gxu_five_hourly" {
                return .fiveHour
            }
            if rawWindow == "weekly"
                || rawWindow == "week"
                || rawWindow == "7d"
                || rawWindow == "1w"
                || rawWindow == "gxu_weekly" {
                return .weekly
            }
        }

        let fallback = [bucket.bucketId, bucket.displayName]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        if fallback.contains("5h") || fallback.contains("5-hour") || fallback.contains("five hour") {
            return .fiveHour
        }
        if fallback.contains("weekly") || fallback.contains("week") {
            return .weekly
        }
        return nil
    }

    private static func pickMoreConstrained(existing: QuotaWindow?, candidate: QuotaWindow) -> QuotaWindow {
        guard let existing else { return candidate }
        return candidate.remainingRatio < existing.remainingRatio ? candidate : existing
    }
}
