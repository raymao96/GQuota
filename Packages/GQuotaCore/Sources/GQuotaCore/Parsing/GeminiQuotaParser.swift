import Foundation

/// Outcome of parsing Gemini web usage payload.
public enum GeminiParseResult: Equatable, Sendable {
    case parsed(fiveHour: QuotaWindow, weekly: QuotaWindow)
    case authRequired
    case rateLimited
    case parseError(reason: String)
}

/// Pure, versioned V1 parser for `gemini.google.com` usage/limit HTML or JSON payloads.
/// Never caches or logs prompt content, emails, or cookies.
public enum GeminiQuotaParser {
    private struct GraphQLResponseEnvelope: Decodable {
        struct GraphQLError: Decodable {
            let message: String?
            let extensions: ErrorExtensions?
            struct ErrorExtensions: Decodable {
                let code: String?
                let httpStatus: Int?
            }
        }
        struct DataNode: Decodable {
            let viewer: ViewerNode?
        }
        struct ViewerNode: Decodable {
            let rpcs: RPCsNode?
        }
        struct RPCsNode: Decodable {
            let getUsageInfo: UsageInfoNode?
        }
        struct UsageInfoNode: Decodable {
            let pools: [UsagePoolNode]?
        }
        struct UsagePoolNode: Decodable {
            struct GXUInfo: Decodable {
                let windowRefreshesAt: String?
            }

            let budgetPoolType: String?
            let poolType: String?
            let type: String?
            let percentageUsed: Double?
            let windowRefreshesAt: String?
            let gxu: GXUInfo?

            enum CodingKeys: String, CodingKey {
                case budgetPoolType
                case poolType
                case type
                case percentageUsed
                case windowRefreshesAt
                case gxu
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                budgetPoolType = try c.decodeIfPresent(String.self, forKey: .budgetPoolType)
                poolType = try c.decodeIfPresent(String.self, forKey: .poolType)
                type = try c.decodeIfPresent(String.self, forKey: .type)
                windowRefreshesAt = try c.decodeIfPresent(String.self, forKey: .windowRefreshesAt)
                gxu = try c.decodeIfPresent(GXUInfo.self, forKey: .gxu)

                if let d = try? c.decodeIfPresent(Double.self, forKey: .percentageUsed) {
                    percentageUsed = d
                } else if let i = try? c.decodeIfPresent(Int.self, forKey: .percentageUsed) {
                    percentageUsed = Double(i)
                } else if let s = try? c.decodeIfPresent(String.self, forKey: .percentageUsed),
                          let d = Double(s) {
                    percentageUsed = d
                } else {
                    percentageUsed = nil
                }
            }

            var resolvedPoolType: String? {
                budgetPoolType ?? poolType ?? type
            }

            var resolvedRefreshAtString: String? {
                gxu?.windowRefreshesAt ?? windowRefreshesAt
            }
        }

        let data: DataNode?
        let viewer: ViewerNode?
        let rpcs: RPCsNode?
        let getUsageInfo: UsageInfoNode?
        let pools: [UsagePoolNode]?
        let errors: [GraphQLError]?

        var resolvedPools: [UsagePoolNode]? {
            data?.viewer?.rpcs?.getUsageInfo?.pools
                ?? viewer?.rpcs?.getUsageInfo?.pools
                ?? rpcs?.getUsageInfo?.pools
                ?? getUsageInfo?.pools
                ?? pools
        }
    }

    private struct StructuredPayload: Decodable {
        let fiveHourRemainingRatio: Double?
        let fiveHourRemainingPercent: Double?
        let fiveHourUsedPercent: Double?
        let fiveHourResetAt: Date?
        let fiveHourResetSeconds: TimeInterval?

        let weeklyRemainingRatio: Double?
        let weeklyRemainingPercent: Double?
        let weeklyUsedPercent: Double?
        let weeklyResetAt: Date?
        let weeklyResetSeconds: TimeInterval?
    }

    public static func parse(payload: String, now: Date = Date()) -> GeminiParseResult {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .parseError(reason: "Empty Gemini payload")
        }

        let stripped = stripXSSIPrefix(trimmed)
        if (stripped.hasPrefix("{") || stripped.hasPrefix("[")) && isPreloadedQueryDefinitionJSON(stripped) {
            return .parseError(reason: "Ignored preloaded GraphQL query definition")
        }

        // 1. Try direct structured JSON (or JSON embedded in data attribute / SSR script tag)
        for jsonData in extractJSONCandidates(from: trimmed) {
            if let parsed = decodeStructuredJSON(jsonData, now: now) {
                return parsed
            }
        }

        let sanitized = sanitizeHTMLForUsageParsing(trimmed)
        let lower = sanitized.lowercased()
        if lower.contains("too many requests") || lower.contains("http 429") || lower.contains("\"status\":429") {
            return .rateLimited
        }

        if looksLikeSignInPage(lower) {
            return .authRequired
        }

        // 2. Try resilient regex extraction on rendered usage HTML/text (stripped of chat/sidebar containers)
        let plainText = stripHTMLTags(in: sanitized)
        if let htmlParsed = parseUsageText(plainText, now: now) {
            return htmlParsed
        }

        return .parseError(reason: "Unsupported Gemini usage structure")
    }

    /// Returns `true` when `text` represents a preloaded GraphQL query definition
    /// (containing `"expected"` + `"querySignature"` without actual usage quota pools/values).
    public static func isPreloadedQueryDefinitionJSON(_ text: String) -> Bool {
        let stripped = stripXSSIPrefix(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard stripped.hasPrefix("{") || stripped.hasPrefix("[") else {
            return false
        }
        guard let data = stripped.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return false
        }
        return isPreloadedQueryDefinitionObject(object)
    }

    /// Exports a strictly redacted structural tree (JSON key skeleton or HTML tag/class skeleton)
    /// stripping all text values, numbers, emails, cookies, and tokens for upstream debugging.
    public static func redactedStructureSummary(from payload: String) -> String {
        for data in extractJSONCandidates(from: payload) {
            if let object = try? JSONSerialization.jsonObject(with: data),
               !isPreloadedQueryDefinitionObject(object) {
                let skeleton = redactJSONObject(object, depth: 0)
                if let out = try? JSONSerialization.data(withJSONObject: skeleton, options: [.prettyPrinted, .sortedKeys]),
                   let str = String(data: out, encoding: .utf8) {
                    return str
                }
            }
        }

        if isPreloadedQueryDefinitionJSON(payload) {
            return "<ignored preloaded query definition>"
        }

        // Fallback: extract HTML tag names + data-testid/aria-role attributes only (no inner text)
        let tagPattern = #"<([a-zA-Z0-9\-]+)([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: tagPattern) else {
            return "<unparseable>"
        }
        let nsRange = NSRange(payload.startIndex..<payload.endIndex, in: payload)
        let matches = regex.matches(in: payload, range: nsRange).prefix(60)
        var lines: [String] = []
        for match in matches {
            guard let tagRange = Range(match.range(at: 1), in: payload) else { continue }
            let tag = String(payload[tagRange]).lowercased()
            lines.append("<\(tag)>")
        }
        return lines.isEmpty ? "<non-html length=\(payload.count)>" : lines.joined(separator: "\n")
    }

    // MARK: - Private Helpers

    private static func sanitizeHTMLForUsageParsing(_ input: String) -> String {
        guard input.contains("<") && input.contains(">") else {
            return input
        }
        var result = input
        // Strip non-usage semantic containers (sidebars, chat transcripts, inputs, scripts, styles)
        let excludedTags = [
            "script", "style", "noscript", "textarea",
            "nav", "aside", "bard-sidenav", "side-nav",
            "chat-window", "conversation-container", "infinite-scroller",
            "user-query", "model-response"
        ]
        for tag in excludedTags {
            let pattern = "(?is)<\(tag)(?:\\s[^>]*)?>[\\s\\S]*?</\(tag)>"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..<result.endIndex, in: result),
                    withTemplate: "\n"
                )
            }
        }
        return result
    }

    private static func stripHTMLTags(in input: String) -> String {
        guard input.contains("<") && input.contains(">") else {
            return input
        }
        var result = input
        if let blockRegex = try? NSRegularExpression(pattern: "(?i)</?(?:p|div|li|tr|br|h[1-6]|section|article|header|footer)[^>]*>") {
            result = blockRegex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..<result.endIndex, in: result),
                withTemplate: "\n"
            )
        }
        if let tagRegex = try? NSRegularExpression(pattern: "<[^>]+>") {
            result = tagRegex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..<result.endIndex, in: result),
                withTemplate: " "
            )
        }
        return result
    }

    private static func looksLikeSignInPage(_ lowercased: String) -> Bool {
        let lines = lowercased
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 1. Final page URL on line 1 is accounts.google.com or ServiceLogin
        if let firstLine = lines.first,
           firstLine.hasPrefix("http://") || firstLine.hasPrefix("https://") {
            if let url = URL(string: firstLine),
               let host = url.host?.lowercased(),
               host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
                return true
            }
            if firstLine.contains("accounts.google.com/") || firstLine.contains("/servicelogin") {
                return true
            }
        }

        // 2. Page title is "Sign in - Google Accounts" (either HTML <title> or line 2 from extraction script)
        if lines.dropFirst().first == "sign in - google accounts"
            || matchesRegex(#"<title[^>]*>[^<]*sign in - google accounts[^<]*</title>"#, in: lowercased) {
            return true
        }

        // 3. Explicit password/sign-in form elements
        if matchesRegex(#"<input\b[^>]*\btype\s*=\s*["']?password["']?"#, in: lowercased)
            || matchesRegex(#"<form\b[^>]*\baction\s*=\s*["'][^"']*signin"#, in: lowercased) {
            return true
        }

        // 4. Explicit JSON authentication flags
        if matchesRegex(#""(?:is)?authenticated"\s*:\s*false"#, in: lowercased) {
            return true
        }

        return false
    }

    private static func matchesRegex(_ pattern: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) != nil
    }

    private static func stripXSSIPrefix(_ input: String) -> String {
        var normalized = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.hasPrefix(")]}'") {
            if let newlineRange = normalized.range(of: "\n") {
                normalized = String(normalized[newlineRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                normalized = String(normalized.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return normalized
    }

    private static func isPreloadedQueryDefinitionObject(_ object: Any) -> Bool {
        var sawExpected = false
        var sawQuerySignature = false
        var sawQuotaData = false

        func walk(_ node: Any, depth: Int) {
            guard depth <= 6, !sawQuotaData else { return }
            if let dict = node as? [String: Any] {
                if dict["expected"] != nil {
                    sawExpected = true
                }
                if dict["querySignature"] is String {
                    sawQuerySignature = true
                }
                if dict["getUsageInfo"] != nil
                    || dict["percentageUsed"] != nil
                    || dict["fiveHourRemainingRatio"] != nil
                    || dict["fiveHourRemainingPercent"] != nil
                    || dict["fiveHourUsedPercent"] != nil {
                    sawQuotaData = true
                    return
                }
                if let pools = dict["pools"] as? [Any], !pools.isEmpty {
                    sawQuotaData = true
                    return
                }
                for value in dict.values {
                    walk(value, depth: depth + 1)
                }
            } else if let array = node as? [Any] {
                for item in array {
                    walk(item, depth: depth + 1)
                }
            } else if let str = node as? String {
                let upper = str.uppercased()
                if upper == "GXU_FIVE_HOURLY" || upper == "GXU_WEEKLY" {
                    sawQuotaData = true
                }
            }
        }

        walk(object, depth: 0)
        return sawExpected && sawQuerySignature && !sawQuotaData
    }

    private static func extractJSONCandidates(from text: String) -> [Data] {
        let normalized = stripXSSIPrefix(text)
        if normalized.hasPrefix("{") || normalized.hasPrefix("[") {
            if isPreloadedQueryDefinitionJSON(normalized) {
                return []
            }
            return normalized.data(using: .utf8).map { [$0] } ?? []
        }

        var candidates: [Data] = []
        var seenStrings: Set<String> = []

        func appendIfValid(_ rawCandidate: String) {
            let trimmed = stripXSSIPrefix(rawCandidate)
            guard (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
                  !seenStrings.contains(trimmed),
                  !isPreloadedQueryDefinitionJSON(trimmed),
                  let data = trimmed.data(using: .utf8),
                  (try? JSONSerialization.jsonObject(with: data)) != nil else {
                return
            }
            seenStrings.insert(trimmed)
            candidates.append(data)
        }

        // 1. Scan all <script>...</script> tags (including non-application/json SSR scripts)
        if let scriptRegex = try? NSRegularExpression(pattern: #"(?is)<script\b([^>]*)>([\s\S]*?)</script>"#) {
            let matches = scriptRegex.matches(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized))
            for match in matches {
                guard let bodyRange = Range(match.range(at: 2), in: normalized) else { continue }
                let inner = stripXSSIPrefix(String(normalized[bodyRange]))
                guard !inner.isEmpty else { continue }

                if inner.hasPrefix("{") || inner.hasPrefix("[") {
                    appendIfValid(inner)
                    continue
                }

                if inner.contains("getUsageInfo") || inner.contains("GXU_FIVE_HOURLY") {
                    for extracted in extractBalancedJSONObjects(in: inner, keywords: ["getUsageInfo", "GXU_FIVE_HOURLY"]) {
                        appendIfValid(extracted)
                    }
                    if inner.contains("\\\"getUsageInfo\\\"") || inner.contains("\\\"GXU_FIVE_HOURLY\\\"") {
                        let unescaped = inner
                            .replacingOccurrences(of: "\\\"", with: "\"")
                            .replacingOccurrences(of: "\\\\", with: "\\")
                        for extracted in extractBalancedJSONObjects(in: unescaped, keywords: ["getUsageInfo", "GXU_FIVE_HOURLY"]) {
                            appendIfValid(extracted)
                        }
                    }
                }
            }
        }

        // 2. Scan standalone JSON lines (e.g. extracted by WKWebView SSR script scanner)
        for lineSub in normalized.split(whereSeparator: \.isNewline) {
            let line = String(lineSub).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("{") || line.hasPrefix("[") {
                appendIfValid(line)
            }
        }

        // 3. Fallback `usageLimits: {...}` pattern
        if let limitsRegex = try? NSRegularExpression(pattern: #"usageLimits\s*[:=]\s*(\{[\s\S]*?\})"#, options: .caseInsensitive) {
            let matches = limitsRegex.matches(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized))
            for match in matches {
                guard let range = Range(match.range(at: 1), in: normalized) else { continue }
                appendIfValid(String(normalized[range]))
            }
        }

        return candidates
    }

    private static func extractBalancedJSONObjects(in source: String, keywords: [String]) -> [String] {
        var results: [String] = []
        let utf16 = Array(source.utf16)
        let maxCandidates = 24

        for keyword in keywords {
            var searchStart = source.startIndex
            var hits = 0
            while hits < 4, let range = source.range(of: keyword, range: searchStart..<source.endIndex) {
                hits += 1
                searchStart = range.upperBound

                let matchOffset = source.utf16.distance(from: source.startIndex, to: range.lowerBound)
                var openBraceOffsets: [Int] = []
                var idx = matchOffset - 1
                while idx >= 0 && openBraceOffsets.count < maxCandidates {
                    if utf16[idx] == 0x7B { // '{'
                        openBraceOffsets.append(idx)
                    }
                    idx -= 1
                }

                for openOffset in openBraceOffsets {
                    if let jsonSlice = sliceBalancedJSONObject(utf16: utf16, startOffset: openOffset),
                       jsonSlice.contains(keyword) {
                        results.append(jsonSlice)
                    }
                }
            }
        }
        return results
    }

    private static func sliceBalancedJSONObject(utf16: [UInt16], startOffset: Int) -> String? {
        guard startOffset >= 0, startOffset < utf16.count, utf16[startOffset] == 0x7B else {
            return nil
        }
        let maxEnd = min(utf16.count, startOffset + 65_536)
        var depth = 0
        var inString = false
        var escaped = false
        var i = startOffset

        while i < maxEnd {
            let ch = utf16[i]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == 0x5C { // '\'
                    escaped = true
                } else if ch == 0x22 { // '"'
                    inString = false
                }
            } else {
                if ch == 0x22 { // '"'
                    inString = true
                } else if ch == 0x7B { // '{'
                    depth += 1
                } else if ch == 0x7D { // '}'
                    depth -= 1
                    if depth == 0 {
                        return String(utf16CodeUnits: Array(utf16[startOffset...i]), count: i - startOffset + 1)
                    }
                }
            }
            i += 1
        }
        return nil
    }

    private static func decodeStructuredJSON(_ data: Data, now: Date) -> GeminiParseResult? {
        if let graphQLResult = decodeGraphQLUsageJSON(data, now: now) {
            return graphQLResult
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(StructuredPayload.self, from: data) else {
            return nil
        }

        let fiveHourRatio: Double? = decoded.fiveHourRemainingRatio
            ?? decoded.fiveHourRemainingPercent.map { $0 / 100.0 }
            ?? decoded.fiveHourUsedPercent.map { 1.0 - ($0 / 100.0) }

        let weeklyRatio: Double? = decoded.weeklyRemainingRatio
            ?? decoded.weeklyRemainingPercent.map { $0 / 100.0 }
            ?? decoded.weeklyUsedPercent.map { 1.0 - ($0 / 100.0) }

        guard let fhRatio = fiveHourRatio, let wkRatio = weeklyRatio else {
            return nil
        }

        let fhReset = decoded.fiveHourResetAt
            ?? decoded.fiveHourResetSeconds.map { now.addingTimeInterval($0) }
            ?? now.addingTimeInterval(QuotaWindow.fiveHourDuration)

        let wkReset = decoded.weeklyResetAt
            ?? decoded.weeklyResetSeconds.map { now.addingTimeInterval($0) }
            ?? now.addingTimeInterval(QuotaWindow.weeklyDuration)

        return .parsed(
            fiveHour: QuotaWindow(remainingRatio: fhRatio, resetAt: fhReset, windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: wkRatio, resetAt: wkReset, windowDuration: QuotaWindow.weeklyDuration)
        )
    }

    private static func decodeGraphQLUsageJSON(_ data: Data, now: Date) -> GeminiParseResult? {
        let decoder = JSONDecoder()
        let envelopes: [GraphQLResponseEnvelope]
        if let single = try? decoder.decode(GraphQLResponseEnvelope.self, from: data),
           single.data != nil || single.viewer != nil || single.rpcs != nil || single.getUsageInfo != nil || single.pools != nil || single.errors != nil {
            envelopes = [single]
        } else if let batch = try? decoder.decode([GraphQLResponseEnvelope].self, from: data), !batch.isEmpty {
            envelopes = batch
        } else {
            return nil
        }

        for envelope in envelopes {
            if let errors = envelope.errors, !errors.isEmpty {
                for err in errors {
                    if err.extensions?.httpStatus == 429 {
                        return .rateLimited
                    }
                    let msg = (err.message ?? "").lowercased()
                    let code = (err.extensions?.code ?? "").lowercased()
                    if err.extensions?.httpStatus == 401
                        || code.contains("unauth")
                        || msg.contains("unauthenticated")
                        || msg.contains("sign in") {
                        return .authRequired
                    }
                }
            }

            guard let pools = envelope.resolvedPools else {
                continue
            }

            var fiveHourWindow: QuotaWindow?
            var weeklyWindow: QuotaWindow?

            for pool in pools {
                guard let rawType = pool.resolvedPoolType?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                      let usedRaw = pool.percentageUsed else {
                    continue
                }

                let normalizedUsed = (usedRaw > 1.0 && usedRaw <= 100.0) ? (usedRaw / 100.0) : usedRaw
                let remainingRatio = QuotaWindow.clamp(1.0 - normalizedUsed)
                let parsedReset = AntigravityArchiveParser.parseFlexibleTimestamp(pool.resolvedRefreshAtString)

                if rawType == "GXU_FIVE_HOURLY" || rawType.contains("FIVE_HOUR") || rawType == "5H" {
                    fiveHourWindow = QuotaWindow(
                        remainingRatio: remainingRatio,
                        resetAt: parsedReset ?? now.addingTimeInterval(QuotaWindow.fiveHourDuration),
                        windowDuration: QuotaWindow.fiveHourDuration
                    )
                } else if rawType == "GXU_WEEKLY" || rawType.contains("WEEKLY") {
                    weeklyWindow = QuotaWindow(
                        remainingRatio: remainingRatio,
                        resetAt: parsedReset ?? now.addingTimeInterval(QuotaWindow.weeklyDuration),
                        windowDuration: QuotaWindow.weeklyDuration
                    )
                }
            }

            if let fh = fiveHourWindow, let wk = weeklyWindow {
                return .parsed(fiveHour: fh, weekly: wk)
            }
        }

        return nil
    }

    private static func parseUsageText(_ text: String, now: Date) -> GeminiParseResult? {
        // Match lines/blocks mentioning 5-hour / 5h and Weekly / 7-day percentages
        let fiveHourRemaining = extractPercent(in: text, labels: ["5h", "5-hour", "5 hour"])
        let weeklyRemaining = extractPercent(in: text, labels: ["week", "weekly", "7-day", "7 day"])

        guard let fh = fiveHourRemaining, let wk = weeklyRemaining else {
            return nil
        }

        let fhReset = extractResetInterval(in: text, nearLabels: ["5h", "5-hour", "5 hour"])
            .map { now.addingTimeInterval($0) } ?? now.addingTimeInterval(QuotaWindow.fiveHourDuration)
        let wkReset = extractResetInterval(in: text, nearLabels: ["week", "weekly", "7-day", "7 day"])
            .map { now.addingTimeInterval($0) } ?? now.addingTimeInterval(QuotaWindow.weeklyDuration)

        return .parsed(
            fiveHour: QuotaWindow(remainingRatio: fh, resetAt: fhReset, windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: wk, resetAt: wkReset, windowDuration: QuotaWindow.weeklyDuration)
        )
    }

    private static func extractPercent(in text: String, labels: [String]) -> Double? {
        for label in labels {
            let escaped = NSRegularExpression.escapedPattern(for: label)
            // e.g. "5H ... 82% remaining" or "5H ... 18% used" (word boundary prevents "15 hours" matching "5 hour")
            let pattern = "(?i)\\b\(escaped)[^\\n\\r%]{0,80}?(\\d{1,3}(?:\\.\\d+)?)\\s*%(\\s*(?:used|consumed|remaining|left))?"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
               let numRange = Range(match.range(at: 1), in: text),
               let value = Double(text[numRange]) {
                let ratio = value / 100.0
                if let qualifierRange = Range(match.range(at: 2), in: text) {
                    let q = text[qualifierRange].lowercased()
                    if q.contains("used") || q.contains("consumed") {
                        return QuotaWindow.clamp(1.0 - ratio)
                    }
                }
                return QuotaWindow.clamp(ratio)
            }
        }
        return nil
    }

    private static func extractResetInterval(in text: String, nearLabels: [String]) -> TimeInterval? {
        for label in nearLabels {
            let escaped = NSRegularExpression.escapedPattern(for: label)
            let pattern = "(?i)\\b\(escaped)[^\\n\\r]{0,120}?resets?\\s*(?:in\\s*)?(?:(\\d+)\\s*d)?\\s*(?:(\\d+)\\s*h)?\\s*(?:(\\d+)\\s*m)?"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) {
                let days = match.range(at: 1).location != NSNotFound ? Double(text[Range(match.range(at: 1), in: text)!]) ?? 0 : 0
                let hours = match.range(at: 2).location != NSNotFound ? Double(text[Range(match.range(at: 2), in: text)!]) ?? 0 : 0
                let mins = match.range(at: 3).location != NSNotFound ? Double(text[Range(match.range(at: 3), in: text)!]) ?? 0 : 0
                let total = days * 86400 + hours * 3600 + mins * 60
                if total > 0 {
                    return total
                }
            }
        }
        return nil
    }

    private static func redactJSONObject(_ object: Any, depth: Int) -> Any {
        if depth > 6 { return "<nested>" }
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
}
