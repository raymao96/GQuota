import Foundation

/// Transparent, auditable public API reference pricing rate (USD per 1,000,000 tokens).
public struct ModelPricingRate: Equatable, Sendable {
    public let canonicalName: String
    public let inputPerMillionUSD: Double
    public let outputPerMillionUSD: Double
    public let cacheReadPerMillionUSD: Double
    public let cacheWritePerMillionUSD: Double

    public init(
        canonicalName: String,
        inputPerMillionUSD: Double,
        outputPerMillionUSD: Double,
        cacheReadPerMillionUSD: Double,
        cacheWritePerMillionUSD: Double
    ) {
        self.canonicalName = canonicalName
        self.inputPerMillionUSD = inputPerMillionUSD
        self.outputPerMillionUSD = outputPerMillionUSD
        self.cacheReadPerMillionUSD = cacheReadPerMillionUSD
        self.cacheWritePerMillionUSD = cacheWritePerMillionUSD
    }
}

/// Breakdown of estimated API reference cost, safely preserving unpriced tokens when a model is unrecognized.
public struct CostEstimateResult: Equatable, Sendable {
    public let estimatedCostUSD: Double
    public let isPriced: Bool
    public let unpricedTokens: Int
    public let matchedRate: ModelPricingRate?

    public init(
        estimatedCostUSD: Double,
        isPriced: Bool,
        unpricedTokens: Int,
        matchedRate: ModelPricingRate?
    ) {
        self.estimatedCostUSD = estimatedCostUSD
        self.isPriced = isPriced
        self.unpricedTokens = max(0, unpricedTokens)
        self.matchedRate = matchedRate
    }
}

/// Transparent API reference cost estimator based on published Google Gemini, Claude, and Antigravity model pricing.
/// Estimates represent public API equivalents for personal cost awareness and do NOT reflect actual subscription billing.
public enum TokenCostEstimator {
    /// Active reference pricing table version string (built-in or remote hot-updated).
    public static var pricingVersionDate: String {
        PricingCatalogService.shared.status.version
    }

    /// Snapshot of primary reference pricing entries (USD per 1M tokens) from the active catalog.
    public static var referenceRates: [ModelPricingRate] {
        let catalog = PricingCatalogService.shared.currentCatalog
        return catalog.models.keys.sorted().compactMap { key in
            guard let rule = catalog.models[key]?.first else { return nil }
            return ModelPricingRate(
                canonicalName: displayName(forCanonicalKey: key),
                inputPerMillionUSD: rule.inputPerMillionUSD,
                outputPerMillionUSD: rule.outputPerMillionUSD,
                cacheReadPerMillionUSD: rule.cacheReadPerMillionUSD,
                cacheWritePerMillionUSD: rule.cacheWritePerMillionUSD ?? rule.inputPerMillionUSD
            )
        }
    }

    /// Normalizes raw model IDs, display names, and `MODEL_PLACEHOLDER_M*` identifiers into canonical catalog keys.
    /// When `catalogModels` is provided, also matches stripped slugs and dot/hyphen candidates directly against remote catalog keys.
    public static func normalizeModelKey(
        _ modelName: String,
        customAliases: [String: String]? = nil,
        catalogModels: [String: [PricingTierRule]]? = nil
    ) -> String? {
        var cleaned = modelName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !cleaned.isEmpty else { return nil }

        if cleaned.hasPrefix("word/") {
            cleaned = String(cleaned.dropFirst(5))
        }

        if let customAliases, let mapped = customAliases[cleaned] {
            return mapped
        }

        let dashed = cleaned.replacingOccurrences(of: "_", with: "-")

        if matchesAnyPlaceholderCode(cleaned, codes: ["318", "319", "320", "322"])
            || dashed.contains("3.8-flash")
            || dashed.contains("3.8 flash")
            || dashed.contains("3-8-flash")
            || dashed.contains("flash-n") {
            return "gemini-3.8-flash"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["525", "526", "527", "528", "530", "531", "578", "669"])
            || dashed.contains("4-hydrogen")
            || dashed.contains("4 hydrogen")
            || dashed.contains("hydrogen")
            || dashed.contains("gemini-flash-worker-agy") {
            return "gemini-4-hydrogen"
        }

        if matchesRegex(dashed, pattern: #"(?:^|[^a-z0-9])helium(?:$|[^a-z0-9])"#) {
            return "gemini-helium"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["532", "533", "534", "535", "537"])
            || dashed.contains("4-neon")
            || dashed.contains("4 neon")
            || matchesRegex(dashed, pattern: #"(?:^|[^a-z0-9])neon(?:$|[^a-z0-9])"#) {
            return "gemini-4-neon"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["427", "437", "438", "667", "670"])
            || dashed.contains("4-carbon")
            || dashed.contains("4 carbon")
            || matchesRegex(dashed, pattern: #"(?:^|[^a-z0-9])carbon(?:$|[^a-z0-9])"#) {
            return "gemini-4-carbon"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["417", "418", "419", "668", "681"])
            || dashed.contains("4-argon")
            || dashed.contains("4 argon")
            || matchesRegex(dashed, pattern: #"(?:^|[^a-z0-9])argon(?:$|[^a-z0-9])"#)
            || matchesRegex(dashed, pattern: #"(?:^|[^a-z0-9-])gemini-pro-orchestrator(?:-(?:argon|g1(?:-pro)?))?(?![a-z0-9-])"#) {
            return "gemini-4-argon"
        }

        if dashed.contains("3.1-pro") || dashed.contains("3.1 pro") || dashed.contains("3-1-pro") {
            return "gemini-3.1-pro-preview"
        }

        if dashed.contains("2.5-flash-lite") || dashed.contains("2.5 flash-lite") || dashed.contains("2-5-flash-lite") {
            return "gemini-2.5-flash"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["198"])
            || dashed.contains("3.5-flash-lite")
            || dashed.contains("3.5 flash-lite")
            || dashed.contains("3-5-flash-lite")
            || dashed.contains("flash-lite") {
            return "gemini-3.5-flash-lite"
        }

        if dashed.contains("2.5-pro") || dashed.contains("2.5 pro") || dashed.contains("2-5-pro") {
            return "gemini-2.5-pro"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["400", "401", "402"])
            || matchesRegex(cleaned, pattern: #"(?:opus[-_ ]5[._-]5(?![0-9]|\.[0-9])|5[._-]5(?![0-9]|\.[0-9])[-_ ]opus)"#) {
            return "claude-opus-5-5"
        }

        if matchesAnyPlaceholderCode(cleaned, codes: ["403", "404", "405"])
            || matchesRegex(cleaned, pattern: #"(?:sonnet[-_ ]5[._-]5(?![0-9]|\.[0-9])|5[._-]5(?![0-9]|\.[0-9])[-_ ]sonnet)"#) {
            return "claude-sonnet-5-5"
        }

        // Legacy & generic family matches
        if dashed.contains("2.5-flash") || dashed.contains("2.5 flash") || dashed.contains("2-5-flash") {
            return "gemini-2.5-flash"
        }
        if dashed.contains("gemini-3-flash") || dashed.contains("gemini 3 flash") || dashed.contains("gemini-3.0-flash") {
            return "gemini-3-flash"
        }
        if dashed.contains("gemini-3-pro") || dashed.contains("gemini 3 pro") || dashed.contains("gemini-3.0-pro") {
            return "gemini-3-pro"
        }
        if dashed.contains("claude") {
            if dashed.contains("opus") {
                return "claude-opus-4"
            }
            if dashed.contains("haiku") {
                return "claude-haiku"
            }
            if dashed.contains("sonnet") {
                return "claude-sonnet-4"
            }
        }
        if dashed.contains("gpt-4o") || dashed.contains("gpt-4.1") || dashed.contains("gpt-5") {
            return "gpt-4o"
        }

        // Relaxed fallback: match stripped slugs and dot↔hyphen variants against custom aliases or dynamic catalog keys.
        let candidates = buildModelPricingKeyCandidates(modelName)
        if let customAliases {
            for candidate in candidates {
                if let mapped = customAliases[candidate] {
                    return mapped
                }
            }
        }
        if let catalogModels {
            for candidate in candidates {
                if catalogModels[candidate] != nil {
                    return candidate
                }
            }
        }

        return nil
    }

    /// Strips provider prefixes, `Orchestrator (...)` wrappers, and effort/tier suffixes to match remote catalog keys.
    public static func stripAntigravityModelSuffixes(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("word/") {
            value = String(value.dropFirst(5))
        }
        if let slashIndex = value.lastIndex(of: "/") {
            let suffix = value[value.index(after: slashIndex)...]
            if !suffix.isEmpty {
                value = String(suffix)
            }
        }
        if let orchestratorRange = value.range(
            of: #"^orchestrator\s*\(([^)]+)\)$"#,
            options: [.regularExpression, .caseInsensitive]
        ) {
            let matched = String(value[orchestratorRange])
            if let open = matched.firstIndex(of: "("),
               let close = matched.lastIndex(of: ")"),
               open < close {
                value = String(matched[matched.index(after: open)..<close]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let parentheticalPattern = #"\s*\((?:tiered[-_ ]?[^)]*|extra[-_ ]?high|x[-_ ]?high|high|medium|low|extra|minimal|max|orchestrator)\)\s*$"#
        let trailingSuffixPattern = #"[-_ ]+(?:tiered[-_]+(?:extra[-_]?high|x[-_]?high|high|medium|low|minimal|max)|extra[-_]?high|x[-_]?high|high|medium|low|orchestrator)\s*$"#

        var previous = ""
        while value != previous {
            previous = value
            value = replacingRegex(value, pattern: parentheticalPattern, with: "", caseInsensitive: true)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            value = replacingRegex(value, pattern: trailingSuffixPattern, with: "", caseInsensitive: true)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }

    /// Converts a raw model identifier into a normalized lowercase slug.
    public static func normalizeModelSlug(_ raw: String) -> String? {
        var slug = stripAntigravityModelSuffixes(raw).lowercased()
        slug = replacingRegex(slug, pattern: #"[\s_]+"#, with: "-")
        slug = replacingRegex(slug, pattern: #"[^a-z0-9.\-]+"#, with: "-")
        slug = replacingRegex(slug, pattern: #"-+"#, with: "-")
        slug = replacingRegex(slug, pattern: #"^[.\-]+|[.\-]+$"#, with: "")
        return slug.isEmpty ? nil : slug
    }

    /// Returns ordered key candidates (original slug, dot-to-hyphen, and hyphen-to-dot variants) for pricing lookup.
    public static func buildModelPricingKeyCandidates(_ raw: String) -> [String] {
        guard let slug = normalizeModelSlug(raw) else { return [] }
        var candidates: [String] = []
        var seen: Set<String> = []
        let append: (String) -> Void = { item in
            guard !item.isEmpty, seen.insert(item).inserted else { return }
            candidates.append(item)
        }

        append(slug)
        let dotToHyphen = replacingRegex(slug, pattern: #"(\d)\.(\d)"#, with: "$1-$2")
        append(dotToHyphen)
        let hyphenToDot = replacingRegex(slug, pattern: #"(-\d)-(\d)(?=-|$)"#, with: "$1.$2")
        append(hyphenToDot)
        return candidates
    }

    /// Matches a raw model identifier or display label to a known `ModelPricingRate`,
    /// taking effective date and prompt token length tiering into account.
    public static func rate(
        for modelName: String,
        date: Date = Date(),
        dateString: String? = nil,
        promptTokens: Int = 0,
        catalog: PricingCatalogPayload? = nil,
        calendar: Calendar = .current
    ) -> ModelPricingRate? {
        let activeCatalog = catalog ?? PricingCatalogService.shared.currentCatalog
        guard let canonicalKey = normalizeModelKey(
            modelName,
            customAliases: activeCatalog.aliases,
            catalogModels: activeCatalog.models
        ),
              let rules = activeCatalog.models[canonicalKey],
              !rules.isEmpty else {
            return nil
        }

        let effectiveDateKey = normalizedDateKey(dateString: dateString, date: date, calendar: calendar)
        let clampedPrompt = max(0, promptTokens)

        let matchedRule = rules.first { $0.matches(dateString: effectiveDateKey, promptTokens: clampedPrompt) }
            ?? rules.first { rule in
                // Second pass: if date fell outside explicit range, still honor prompt token tier if any
                let minOK = rule.minPromptTokens.map { clampedPrompt >= $0 } ?? true
                let maxOK = rule.maxPromptTokens.map { clampedPrompt <= $0 } ?? true
                return minOK && maxOK
            }
            ?? rules[0]

        return ModelPricingRate(
            canonicalName: displayName(forCanonicalKey: canonicalKey),
            inputPerMillionUSD: matchedRule.inputPerMillionUSD,
            outputPerMillionUSD: matchedRule.outputPerMillionUSD,
            cacheReadPerMillionUSD: matchedRule.cacheReadPerMillionUSD,
            cacheWritePerMillionUSD: matchedRule.cacheWritePerMillionUSD ?? matchedRule.inputPerMillionUSD
        )
    }

    /// Estimates API reference cost in USD for the four token categories.
    /// Note: `outputTokens` and `thinkingTokens` are both billed at the output token rate; callers should ensure
    /// `thinkingTokens` is not already double-counted inside `outputTokens`.
    public static func estimate(
        modelName: String,
        inputTokens: Int,
        outputTokens: Int,
        thinkingTokens: Int = 0,
        cacheReadTokens: Int = 0,
        cacheWriteTokens: Int = 0,
        date: Date = Date(),
        dateString: String? = nil,
        catalog: PricingCatalogPayload? = nil,
        calendar: Calendar = .current
    ) -> CostEstimateResult {
        let clampedInput = max(0, inputTokens)
        let clampedOutput = max(0, outputTokens)
        let clampedThinking = max(0, thinkingTokens)
        let clampedCacheRead = max(0, cacheReadTokens)
        let clampedCacheWrite = max(0, cacheWriteTokens)
        let total = clampedInput + clampedOutput + clampedThinking + clampedCacheRead + clampedCacheWrite
        let promptTokens = clampedInput + clampedCacheRead + clampedCacheWrite

        guard let matched = rate(
            for: modelName,
            date: date,
            dateString: dateString,
            promptTokens: promptTokens,
            catalog: catalog,
            calendar: calendar
        ) else {
            return CostEstimateResult(
                estimatedCostUSD: 0,
                isPriced: false,
                unpricedTokens: total,
                matchedRate: nil
            )
        }

        let perMillion = 1_000_000.0
        let inputCost = (Double(clampedInput) / perMillion) * matched.inputPerMillionUSD
        let outputCost = (Double(clampedOutput + clampedThinking) / perMillion) * matched.outputPerMillionUSD
        let cacheReadCost = (Double(clampedCacheRead) / perMillion) * matched.cacheReadPerMillionUSD
        let cacheWriteCost = (Double(clampedCacheWrite) / perMillion) * matched.cacheWritePerMillionUSD

        let totalCost = inputCost + outputCost + cacheReadCost + cacheWriteCost
        return CostEstimateResult(
            estimatedCostUSD: totalCost.isFinite ? max(0, totalCost) : 0,
            isPriced: true,
            unpricedTokens: 0,
            matchedRate: matched
        )
    }

    /// Formats USD cost compactly (e.g. `$12.48`, `$0.042`, `$0.00`).
    public static func formatUSD(_ value: Double) -> String {
        let safe = value.isFinite ? max(0, value) : 0
        if safe >= 100 {
            return String(format: "$%.1f", safe)
        }
        if safe >= 0.01 || safe == 0 {
            return String(format: "$%.2f", safe)
        }
        return String(format: "$%.3f", safe)
    }

    // MARK: - Helpers

    private static func displayName(forCanonicalKey key: String) -> String {
        switch key {
        case "gemini-3.8-flash": return "Gemini 3.8 Flash"
        case "gemini-4-hydrogen": return "Gemini 4 Hydrogen"
        case "gemini-helium": return "Gemini Helium"
        case "gemini-4-neon": return "Gemini 4 Neon"
        case "gemini-4-carbon": return "Gemini 4 Carbon"
        case "gemini-4-argon": return "Gemini 4 Argon"
        case "gemini-3.1-pro-preview": return "Gemini 3.1 Pro Preview"
        case "gemini-3.5-flash-lite": return "Gemini 3.5 Flash-Lite"
        case "gemini-2.5-pro": return "Gemini 2.5 Pro"
        case "claude-opus-5-5": return "Claude Opus 5.5"
        case "claude-sonnet-5-5": return "Claude Sonnet 5.5"
        case "gemini-2.5-flash": return "Gemini 2.5 Flash"
        case "gemini-3-flash": return "Gemini 3 Flash"
        case "gemini-3-pro": return "Gemini 3 Pro"
        case "claude-sonnet-4": return "Claude Sonnet"
        case "claude-opus-4": return "Claude Opus"
        case "claude-haiku": return "Claude Haiku"
        case "gpt-4o": return "GPT-4o"
        default: return key
        }
    }

    private static func normalizedDateKey(dateString: String?, date: Date, calendar: Calendar) -> String {
        if let dateString {
            let trimmed = dateString.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 10 {
                return String(trimmed.prefix(10))
            }
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func matchesAnyPlaceholderCode(_ input: String, codes: [String]) -> Bool {
        let joined = codes.joined(separator: "|")
        let pattern = "(?:^|[^a-z0-9])(?:(?:model[_-])?placeholder[_-]?)?m(?:\(joined))(?=$|[^a-z0-9])"
        return matchesRegex(input, pattern: pattern)
    }

    private static func matchesRegex(_ input: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return false
        }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.firstMatch(in: input, options: [], range: range) != nil
    }

    private static func replacingRegex(
        _ input: String,
        pattern: String,
        with template: String,
        caseInsensitive: Bool = false
    ) -> String {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return input
        }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }
}
