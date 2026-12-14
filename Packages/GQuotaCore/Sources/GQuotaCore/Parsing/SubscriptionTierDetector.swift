import Foundation

/// Safe, PII-free result of detecting a user's Google AI subscription tier from RPC JSON,
/// binary RPC hints, or sanitized account/plan DOM badges.
public struct SubscriptionTierDetectionResult: Equatable, Sendable {
    public let plan: SubscriptionPlanPreset
    public let source: String
    public let redactedTierFieldSummary: String?

    public init(
        plan: SubscriptionPlanPreset,
        source: String,
        redactedTierFieldSummary: String? = nil
    ) {
        self.plan = plan
        self.source = source
        self.redactedTierFieldSummary = redactedTierFieldSummary
    }
}

/// Pure detector for Google AI subscription tiers (`Google AI Ultra`, `Google AI Pro`, `Free`)
/// from Antigravity/Gemini RPC responses or sanitized account/plan/quota DOM badges.
/// Never reads or exposes emails, cookies, tokens, prompts, or conversation text.
public enum SubscriptionTierDetector {
    private static let explicitTierKeys: Set<String> = [
        "tier",
        "subscriptiontier",
        "plantier",
        "usertier",
        "plan",
        "planname",
        "subscriptionplan",
        "productname",
        "membershiptier",
        "entitlement",
        "entitlements",
        "sku",
        "subscription",
        "plantype",
        "accounttier",
        "billingtier",
        "g1tier",
        "googleonetier",
        "planinfo",
        "usertierid",
        "tierid",
        "tiername",
        "subscriptionstatus",
        "activesubscription",
        "planid",
        "planbadge",
        "membership",
        "g1membership",
        "aitier"
    ]

    private static let excludedPrivacyKeys: Set<String> = [
        "email",
        "emails",
        "cookie",
        "cookies",
        "token",
        "accesstoken",
        "refreshtoken",
        "idtoken",
        "password",
        "secret",
        "prompt",
        "prompts",
        "conversation",
        "conversations",
        "message",
        "messages",
        "code",
        "files",
        "avatar",
        "photourl",
        "givenname",
        "familyname",
        "fullname",
        "displayname",
        "username"
    ]

    private static let excludedUpsellKeySubstrings: [String] = [
        "available",
        "upgrade",
        "upsell",
        "offer",
        "catalog",
        "eligible",
        "options",
        "allplans",
        "supported",
        "compare",
        "marketing",
        "recommend"
    ]

    private static let upsellDOMPhrases: [String] = [
        "upgrade",
        "try ",
        "get ",
        "switch to",
        "learn more",
        "compare",
        "subscribe",
        "manage plan",
        "cancel",
        "pricing",
        "for free",
        "free trial",
        "升級",
        "升级",
        "瞭解更多",
        "了解更多",
        "立即訂閱",
        "立即订阅",
        "比較方案",
        "比较方案",
        "免費試用",
        "免费试用"
    ]

    /// Inspects an RPC or SSR JSON payload (including XSSI `)]}'`-prefixed payloads) for subscription tier fields.
    public static func detectFromJSON(data: Data, endpointHint: String? = nil) -> SubscriptionTierDetectionResult? {
        guard !data.isEmpty else { return nil }
        guard var raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }

        if raw.hasPrefix(")]}'") {
            if let nl = raw.range(of: "\n") {
                raw = String(raw[nl.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                raw = String(raw.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        guard let cleanData = raw.data(using: .utf8),
              let jsonObject = try? JSONSerialization.jsonObject(with: cleanData) else {
            return nil
        }

        var candidates: [(plan: SubscriptionPlanPreset, path: String)] = []
        collectJSONTierCandidates(
            node: jsonObject,
            path: [],
            insideTierContext: false,
            depth: 0,
            into: &candidates
        )

        guard let best = pickHighestConfidenceCandidate(from: candidates) else {
            return nil
        }

        let endpointPrefix = endpointHint.map { "[\($0)] " } ?? ""
        let pathText = best.path.isEmpty ? "root" : best.path
        return SubscriptionTierDetectionResult(
            plan: best.plan,
            source: "rpc_json",
            redactedTierFieldSummary: "\(endpointPrefix)\(pathText) -> \(best.plan.rawValue)"
        )
    }

    /// Inspects binary protobuf/Connect-RPC payloads strictly for explicit allowlisted tier tokens.
    public static func detectFromBinaryRPC(data: Data, endpointHint: String? = nil) -> SubscriptionTierDetectionResult? {
        guard !data.isEmpty, data.count <= 262_144 else { return nil }
        let runs = extractPrintableASCIIRuns(from: data, minLength: 5, maxLength: 64)
        guard !runs.isEmpty else { return nil }

        var matchedPlans: [SubscriptionPlanPreset] = []
        for run in runs {
            let lower = run.lowercased()
            if upsellDOMPhrases.contains(where: { lower.contains($0) }) || lower.contains("@") {
                continue
            }
            if let plan = matchExplicitBinaryTierToken(run) {
                matchedPlans.append(plan)
            }
        }

        guard let bestPlan = pickHighestPriorityPlan(matchedPlans) else {
            return nil
        }

        let endpointPrefix = endpointHint.map { "[\($0)] " } ?? ""
        return SubscriptionTierDetectionResult(
            plan: bestPlan,
            source: "binary_rpc_hint",
            redactedTierFieldSummary: "\(endpointPrefix)<binary-tier> -> \(bestPlan.rawValue)"
        )
    }

    /// Inspects sanitized DOM text extracted exclusively from account/plan/quota header or badge blocks.
    public static func detectFromDOMText(_ text: String) -> SubscriptionPlanPreset? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let segments = trimmed
            .components(separatedBy: CharacterSet(charactersIn: "\n\r|·•"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return detectFromDOMBadgeSnippets(segments)
    }

    /// Inspects an array of sanitized DOM badge/label snippets.
    public static func detectFromDOMBadgeSnippets(_ snippets: [String]) -> SubscriptionPlanPreset? {
        var matched: [SubscriptionPlanPreset] = []
        for raw in snippets {
            let clean = raw
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 100 else { continue }
            let lower = clean.lowercased()
            if lower.contains("@") { continue }
            if upsellDOMPhrases.contains(where: { lower.contains($0) }) { continue }

            if matchesRegex(in: lower, pattern: #"\b(google\s+ai\s+ultra|ai\s+ultra)\b"#) {
                matched.append(.googleAIUltra)
            } else if matchesRegex(in: lower, pattern: #"\b(google\s+ai\s+pro|ai\s+pro|google\s+one\s+ai\s+premium)\b"#) {
                matched.append(.googleAIPro)
            } else if matchesFreeDOMBadge(lower) {
                matched.append(.freeOrPromo)
            }
        }
        return pickHighestPriorityPlan(matched)
    }

    // MARK: - Private Helpers

    private static func normalizeKey(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func isExcludedKey(_ normalizedKey: String) -> Bool {
        if excludedPrivacyKeys.contains(normalizedKey) {
            return true
        }
        return excludedUpsellKeySubstrings.contains { normalizedKey.contains($0) }
    }

    private static func collectJSONTierCandidates(
        node: Any,
        path: [String],
        insideTierContext: Bool,
        depth: Int,
        into candidates: inout [(plan: SubscriptionPlanPreset, path: String)]
    ) {
        guard depth <= 10 else { return }

        if let dict = node as? [String: Any] {
            for (key, value) in dict {
                let norm = normalizeKey(key)
                if isExcludedKey(norm) {
                    continue
                }
                let keyIsTier = explicitTierKeys.contains(norm)
                    || norm.hasSuffix("tier")
                    || norm.hasSuffix("subscriptionplan")
                    || norm == "planname"
                    || norm == "planinfo"
                collectJSONTierCandidates(
                    node: value,
                    path: path + [key],
                    insideTierContext: insideTierContext || keyIsTier,
                    depth: depth + 1,
                    into: &candidates
                )
            }
            return
        }

        if let array = node as? [Any] {
            for (index, item) in array.prefix(12).enumerated() {
                collectJSONTierCandidates(
                    node: item,
                    path: path + ["[\(index)]"],
                    insideTierContext: insideTierContext,
                    depth: depth + 1,
                    into: &candidates
                )
            }
            return
        }

        if let str = node as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 80, !trimmed.contains("@") else { return }
            if let plan = matchJSONTierString(trimmed, insideTierContext: insideTierContext) {
                candidates.append((plan: plan, path: path.joined(separator: ".")))
            }
        }
    }

    private static func matchJSONTierString(_ value: String, insideTierContext: Bool) -> SubscriptionPlanPreset? {
        let lower = value.lowercased()
        if upsellDOMPhrases.contains(where: { lower.contains($0) }) {
            return nil
        }

        let compact = normalizeKey(value)
        if compact == "googleaiultra" || compact == "googleoneaiultra" || compact == "aiultra"
            || compact == "g1ultra" || compact == "tierultra" {
            return .googleAIUltra
        }
        if compact == "googleaipro" || compact == "googleoneaipro" || compact == "googleoneaipremium"
            || compact == "aipro" || compact == "aipremium" || compact == "g1pro" || compact == "tierpro" {
            return .googleAIPro
        }
        if compact == "googleaifree" || compact == "freeplan" || compact == "freetier"
            || compact == "tierfree" || compact == "nosubscription" {
            return .freeOrPromo
        }

        guard insideTierContext else {
            return nil
        }

        if compact == "ultra" || compact.hasSuffix("aiultra") || compact.hasSuffix("tierultra") {
            return .googleAIUltra
        }
        if compact == "pro" || compact.hasSuffix("aipro") || compact.hasSuffix("tierpro") || compact.hasSuffix("aipremium") {
            return .googleAIPro
        }
        if compact == "free" || compact == "none" || compact == "standard" || compact == "basic" || compact.hasSuffix("tierfree") {
            return .freeOrPromo
        }
        return nil
    }

    private static func matchExplicitBinaryTierToken(_ token: String) -> SubscriptionPlanPreset? {
        let compact = normalizeKey(token)
        if compact == "googleaiultra" || compact == "googleoneaiultra" || compact == "aiultra"
            || compact == "g1ultra" || compact == "tierultra" {
            return .googleAIUltra
        }
        if compact == "googleaipro" || compact == "googleoneaipro" || compact == "googleoneaipremium"
            || compact == "aipro" || compact == "g1pro" || compact == "tierpro" {
            return .googleAIPro
        }
        if compact == "googleaifree" || compact == "freeplan" || compact == "freetier"
            || compact == "tierfree" || compact == "nosubscription" {
            return .freeOrPromo
        }
        return nil
    }

    private static func matchesFreeDOMBadge(_ lower: String) -> Bool {
        if lower == "free" || lower == "免費" || lower == "免费" {
            return true
        }
        if lower.contains("free plan")
            || lower.contains("free tier")
            || lower.contains("google ai free")
            || lower.contains("plan: free")
            || lower.contains("tier: free")
            || lower.contains("免費方案")
            || lower.contains("免费方案") {
            return true
        }
        return false
    }

    private static func pickHighestConfidenceCandidate(
        from candidates: [(plan: SubscriptionPlanPreset, path: String)]
    ) -> (plan: SubscriptionPlanPreset, path: String)? {
        for target in [SubscriptionPlanPreset.googleAIUltra, .googleAIPro, .freeOrPromo] {
            if let match = candidates.first(where: { $0.plan == target }) {
                return match
            }
        }
        return nil
    }

    private static func pickHighestPriorityPlan(_ plans: [SubscriptionPlanPreset]) -> SubscriptionPlanPreset? {
        for target in [SubscriptionPlanPreset.googleAIUltra, .googleAIPro, .freeOrPromo] {
            if plans.contains(target) {
                return target
            }
        }
        return nil
    }

    private static func extractPrintableASCIIRuns(from data: Data, minLength: Int, maxLength: Int) -> [String] {
        var runs: [String] = []
        var buffer: [UInt8] = []
        buffer.reserveCapacity(maxLength)

        func flush() {
            if buffer.count >= minLength,
               let str = String(bytes: buffer, encoding: .ascii) {
                runs.append(str)
            }
            buffer.removeAll(keepingCapacity: true)
        }

        for byte in data {
            let isPrintable = (byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x20 || byte == 0x5F || byte == 0x2D
            if isPrintable {
                if buffer.count < maxLength {
                    buffer.append(byte)
                }
            } else {
                flush()
            }
        }
        flush()
        return runs
    }

    private static func matchesRegex(in input: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return false
        }
        let range = NSRange(input.startIndex..., in: input)
        return regex.firstMatch(in: input, options: [], range: range) != nil
    }
}
