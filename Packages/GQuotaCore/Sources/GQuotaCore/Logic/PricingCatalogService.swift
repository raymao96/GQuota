import Foundation

/// Single effective-date and prompt-length tier for a canonical model pricing entry.
/// Rates are expressed in USD per 1,000,000 tokens.
public struct PricingTierRule: Codable, Equatable, Sendable {
    public let effectiveFrom: String?
    public let effectiveTo: String?
    public let minPromptTokens: Int?
    public let maxPromptTokens: Int?
    public let inputPerMillionUSD: Double
    public let outputPerMillionUSD: Double
    public let cacheReadPerMillionUSD: Double
    public let cacheWritePerMillionUSD: Double?

    public init(
        effectiveFrom: String? = nil,
        effectiveTo: String? = nil,
        minPromptTokens: Int? = nil,
        maxPromptTokens: Int? = nil,
        inputPerMillionUSD: Double,
        outputPerMillionUSD: Double,
        cacheReadPerMillionUSD: Double,
        cacheWritePerMillionUSD: Double? = nil
    ) {
        self.effectiveFrom = effectiveFrom
        self.effectiveTo = effectiveTo
        self.minPromptTokens = minPromptTokens
        self.maxPromptTokens = maxPromptTokens
        self.inputPerMillionUSD = inputPerMillionUSD
        self.outputPerMillionUSD = outputPerMillionUSD
        self.cacheReadPerMillionUSD = cacheReadPerMillionUSD
        self.cacheWritePerMillionUSD = cacheWritePerMillionUSD
    }

    private enum CodingKeys: String, CodingKey {
        case effectiveFrom
        case effectiveTo
        case minPromptTokens
        case maxPromptTokens
        case inputPerMillionUSD
        case inputPerMillion
        case outputPerMillionUSD
        case outputPerMillion
        case cacheReadPerMillionUSD
        case cacheReadPerMillion
        case cacheWritePerMillionUSD
        case cacheWritePerMillion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.effectiveFrom = try container.decodeIfPresent(String.self, forKey: .effectiveFrom)
        self.effectiveTo = try container.decodeIfPresent(String.self, forKey: .effectiveTo)
        self.minPromptTokens = try container.decodeIfPresent(Int.self, forKey: .minPromptTokens)
        self.maxPromptTokens = try container.decodeIfPresent(Int.self, forKey: .maxPromptTokens)

        if let val = try container.decodeIfPresent(Double.self, forKey: .inputPerMillionUSD) {
            self.inputPerMillionUSD = val
        } else {
            self.inputPerMillionUSD = try container.decode(Double.self, forKey: .inputPerMillion)
        }

        if let val = try container.decodeIfPresent(Double.self, forKey: .outputPerMillionUSD) {
            self.outputPerMillionUSD = val
        } else {
            self.outputPerMillionUSD = try container.decode(Double.self, forKey: .outputPerMillion)
        }

        if let val = try container.decodeIfPresent(Double.self, forKey: .cacheReadPerMillionUSD) {
            self.cacheReadPerMillionUSD = val
        } else {
            self.cacheReadPerMillionUSD = try container.decode(Double.self, forKey: .cacheReadPerMillion)
        }

        if let val = try container.decodeIfPresent(Double.self, forKey: .cacheWritePerMillionUSD) {
            self.cacheWritePerMillionUSD = val
        } else {
            self.cacheWritePerMillionUSD = try container.decodeIfPresent(Double.self, forKey: .cacheWritePerMillion)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(effectiveFrom, forKey: .effectiveFrom)
        try container.encodeIfPresent(effectiveTo, forKey: .effectiveTo)
        try container.encodeIfPresent(minPromptTokens, forKey: .minPromptTokens)
        try container.encodeIfPresent(maxPromptTokens, forKey: .maxPromptTokens)
        try container.encode(inputPerMillionUSD, forKey: .inputPerMillionUSD)
        try container.encode(outputPerMillionUSD, forKey: .outputPerMillionUSD)
        try container.encode(cacheReadPerMillionUSD, forKey: .cacheReadPerMillionUSD)
        try container.encodeIfPresent(cacheWritePerMillionUSD, forKey: .cacheWritePerMillionUSD)
    }

    public func matches(dateString: String, promptTokens: Int) -> Bool {
        if let effectiveTo, !effectiveTo.isEmpty, dateString > effectiveTo {
            return false
        }
        if let effectiveFrom, !effectiveFrom.isEmpty, dateString < effectiveFrom {
            return false
        }
        if let maxPromptTokens, promptTokens > maxPromptTokens {
            return false
        }
        if let minPromptTokens, promptTokens < minPromptTokens {
            return false
        }
        return true
    }

    var isValid: Bool {
        inputPerMillionUSD.isFinite && inputPerMillionUSD >= 0
            && outputPerMillionUSD.isFinite && outputPerMillionUSD >= 0
            && cacheReadPerMillionUSD.isFinite && cacheReadPerMillionUSD >= 0
            && (cacheWritePerMillionUSD == nil || (cacheWritePerMillionUSD!.isFinite && cacheWritePerMillionUSD! >= 0))
    }
}

/// Complete pricing catalog payload supporting built-in defaults and remote JSON hot-updates.
public struct PricingCatalogPayload: Codable, Equatable, Sendable {
    public let version: String
    public let updatedAt: Date?
    public let models: [String: [PricingTierRule]]
    public let aliases: [String: String]?

    public init(
        version: String,
        updatedAt: Date? = nil,
        models: [String: [PricingTierRule]],
        aliases: [String: String]? = nil
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.models = models
        self.aliases = aliases
    }

    var isValid: Bool {
        !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !models.isEmpty
            && models.values.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isValid) }
    }
}

public enum PricingCatalogSource: String, Codable, Equatable, Sendable {
    case builtIn
    case remoteCached
}

public struct PricingCatalogStatus: Equatable, Sendable {
    public let version: String
    public let source: PricingCatalogSource
    public let lastUpdatedAt: Date?
    public let lastCheckedAt: Date?
    public let remoteURLString: String?

    public init(
        version: String,
        source: PricingCatalogSource,
        lastUpdatedAt: Date? = nil,
        lastCheckedAt: Date? = nil,
        remoteURLString: String? = nil
    ) {
        self.version = version
        self.source = source
        self.lastUpdatedAt = lastUpdatedAt
        self.lastCheckedAt = lastCheckedAt
        self.remoteURLString = remoteURLString
    }
}

private struct PricingCatalogPersistedEnvelope: Codable {
    let catalog: PricingCatalogPayload
    let lastUpdatedAt: Date
    let lastCheckedAt: Date
    let remoteURLString: String?
}

public enum PricingCatalogError: Error, Equatable {
    case invalidCatalogPayload
}

/// Pricing catalog manager with built-in official fallback, custom JSON override, and multi-source auto-fetch.
public final class PricingCatalogService: @unchecked Sendable {
    public static let remoteURLUserDefaultsKey = "GQuota.PricingCatalogURL"
    public static let shared = PricingCatalogService()

    public static let defaultLiteLLMURL = URL(string: "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json")!
    public static let defaultOpenRouterURL = URL(string: "https://openrouter.ai/api/v1/models")!
    public static let cacheTTL: TimeInterval = 24 * 60 * 60
    public static let failureRetryCooldown: TimeInterval = 5 * 60
    public static let maxPayloadBytes = 16 * 1024 * 1024
    public static let maxUSDPerMillion: Double = 1000.0

    public static let builtInVersion = "2026-12-19"

    private static let allowedRemoteHosts: Set<String> = [
        "raw.githubusercontent.com",
        "objects.githubusercontent.com",
        "github.com",
        "openrouter.ai"
    ]

    /// Official published Developer API rates aligned with `antigravity-suite/meter-core.js` (USD per 1M tokens).
    public static let builtInCatalog: PricingCatalogPayload = PricingCatalogPayload(
        version: builtInVersion,
        updatedAt: nil,
        models: [
            "gemini-3.8-flash": [
                PricingTierRule(
                    effectiveTo: "2026-12-31",
                    inputPerMillionUSD: 0.75,
                    outputPerMillionUSD: 3.75,
                    cacheReadPerMillionUSD: 0.075
                ),
                PricingTierRule(
                    effectiveFrom: "2027-01-01",
                    inputPerMillionUSD: 1.50,
                    outputPerMillionUSD: 7.50,
                    cacheReadPerMillionUSD: 0.15
                )
            ],
            "gemini-4-hydrogen": [
                PricingTierRule(
                    inputPerMillionUSD: 1.50,
                    outputPerMillionUSD: 7.50,
                    cacheReadPerMillionUSD: 0.075
                )
            ],
            "gemini-helium": [
                PricingTierRule(
                    inputPerMillionUSD: 1.50,
                    outputPerMillionUSD: 7.50,
                    cacheReadPerMillionUSD: 0.075
                )
            ],
            "gemini-4-neon": [
                PricingTierRule(
                    effectiveFrom: "2026-11-18",
                    inputPerMillionUSD: 3.00,
                    outputPerMillionUSD: 15.00,
                    cacheReadPerMillionUSD: 0.15
                )
            ],
            "gemini-4-carbon": [
                PricingTierRule(
                    effectiveTo: "2026-11-30",
                    inputPerMillionUSD: 2.00,
                    outputPerMillionUSD: 10.00,
                    cacheReadPerMillionUSD: 0.10
                ),
                PricingTierRule(
                    effectiveFrom: "2026-12-01",
                    inputPerMillionUSD: 4.00,
                    outputPerMillionUSD: 20.00,
                    cacheReadPerMillionUSD: 0.20
                )
            ],
            "gemini-4-argon": [
                PricingTierRule(
                    effectiveTo: "2026-11-30",
                    inputPerMillionUSD: 2.00,
                    outputPerMillionUSD: 10.00,
                    cacheReadPerMillionUSD: 0.10
                ),
                PricingTierRule(
                    effectiveFrom: "2026-12-01",
                    inputPerMillionUSD: 4.00,
                    outputPerMillionUSD: 20.00,
                    cacheReadPerMillionUSD: 0.20
                )
            ],
            "gemini-3.1-pro-preview": [
                PricingTierRule(
                    maxPromptTokens: 200_000,
                    inputPerMillionUSD: 2.00,
                    outputPerMillionUSD: 12.00,
                    cacheReadPerMillionUSD: 0.20
                ),
                PricingTierRule(
                    minPromptTokens: 200_001,
                    inputPerMillionUSD: 4.00,
                    outputPerMillionUSD: 18.00,
                    cacheReadPerMillionUSD: 0.40
                )
            ],
            "gemini-3.5-flash-lite": [
                PricingTierRule(
                    inputPerMillionUSD: 0.30,
                    outputPerMillionUSD: 2.50,
                    cacheReadPerMillionUSD: 0.03
                )
            ],
            "gemini-2.5-pro": [
                PricingTierRule(
                    maxPromptTokens: 200_000,
                    inputPerMillionUSD: 1.25,
                    outputPerMillionUSD: 10.00,
                    cacheReadPerMillionUSD: 0.125
                ),
                PricingTierRule(
                    minPromptTokens: 200_001,
                    inputPerMillionUSD: 2.50,
                    outputPerMillionUSD: 15.00,
                    cacheReadPerMillionUSD: 0.25
                )
            ],
            "claude-opus-5-5": [
                PricingTierRule(
                    inputPerMillionUSD: 4.00,
                    outputPerMillionUSD: 20.00,
                    cacheReadPerMillionUSD: 0.20
                )
            ],
            "claude-sonnet-5-5": [
                PricingTierRule(
                    inputPerMillionUSD: 2.00,
                    outputPerMillionUSD: 10.00,
                    cacheReadPerMillionUSD: 0.10
                )
            ],
            // Backward-compatible legacy model tiers
            "gemini-2.5-flash": [
                PricingTierRule(
                    inputPerMillionUSD: 0.30,
                    outputPerMillionUSD: 2.50,
                    cacheReadPerMillionUSD: 0.075
                )
            ],
            "gemini-3-flash": [
                PricingTierRule(
                    inputPerMillionUSD: 0.50,
                    outputPerMillionUSD: 3.00,
                    cacheReadPerMillionUSD: 0.05
                )
            ],
            "gemini-3-pro": [
                PricingTierRule(
                    inputPerMillionUSD: 2.00,
                    outputPerMillionUSD: 12.00,
                    cacheReadPerMillionUSD: 0.20
                )
            ],
            "claude-sonnet-4": [
                PricingTierRule(
                    inputPerMillionUSD: 3.00,
                    outputPerMillionUSD: 15.00,
                    cacheReadPerMillionUSD: 0.30,
                    cacheWritePerMillionUSD: 3.75
                )
            ],
            "claude-opus-4": [
                PricingTierRule(
                    inputPerMillionUSD: 15.00,
                    outputPerMillionUSD: 75.00,
                    cacheReadPerMillionUSD: 1.50,
                    cacheWritePerMillionUSD: 18.75
                )
            ],
            "claude-haiku": [
                PricingTierRule(
                    inputPerMillionUSD: 0.80,
                    outputPerMillionUSD: 4.00,
                    cacheReadPerMillionUSD: 0.08,
                    cacheWritePerMillionUSD: 1.00
                )
            ],
            "gpt-4o": [
                PricingTierRule(
                    inputPerMillionUSD: 2.50,
                    outputPerMillionUSD: 10.00,
                    cacheReadPerMillionUSD: 1.25,
                    cacheWritePerMillionUSD: 2.50
                )
            ]
        ],
        aliases: nil
    )

    private let lock = NSLock()
    private let cacheFileURL: URL?
    private let remoteURLProvider: @Sendable () -> URL?
    private let liteLLMURL: URL?
    private let openRouterURL: URL?
    private let urlSession: URLSession

    private var activeCatalog: PricingCatalogPayload
    private var activeStatus: PricingCatalogStatus
    private var lastFailureAt: Date?

    public init(
        cacheFileURL: URL? = nil,
        remoteURLProvider: (@Sendable () -> URL?)? = nil,
        liteLLMURL: URL? = PricingCatalogService.defaultLiteLLMURL,
        openRouterURL: URL? = PricingCatalogService.defaultOpenRouterURL,
        urlSession: URLSession = .shared
    ) {
        if let cacheFileURL {
            self.cacheFileURL = cacheFileURL
        } else {
            self.cacheFileURL = try? AppGroupSnapshotStore().storageDirectoryURL()
                .appendingPathComponent("pricing_catalog_cache.json", isDirectory: false)
        }
        self.remoteURLProvider = remoteURLProvider ?? {
            Self.defaultRemoteURL()
        }
        self.liteLLMURL = liteLLMURL
        self.openRouterURL = openRouterURL
        self.urlSession = urlSession
        self.activeCatalog = Self.builtInCatalog
        self.activeStatus = PricingCatalogStatus(
            version: Self.builtInCatalog.version,
            source: .builtIn,
            lastUpdatedAt: nil,
            lastCheckedAt: nil,
            remoteURLString: nil
        )

        loadPersistedCacheIfValid()
    }

    public var currentCatalog: PricingCatalogPayload {
        lock.withLock { activeCatalog }
    }

    public var status: PricingCatalogStatus {
        lock.withLock { activeStatus }
    }

    /// Applies and persists a remote JSON pricing catalog payload, validating schema and rates first.
    @discardableResult
    public func applyCatalogData(
        _ data: Data,
        remoteURLString: String? = nil,
        now: Date = Date()
    ) throws -> PricingCatalogStatus {
        guard !data.isEmpty else {
            throw PricingCatalogError.invalidCatalogPayload
        }
        let decoder = QuotaSnapshot.makeJSONDecoder()
        let decoded = try decoder.decode(PricingCatalogPayload.self, from: data)
        guard decoded.isValid else {
            throw PricingCatalogError.invalidCatalogPayload
        }

        let mergedModels = Self.builtInCatalog.models.merging(decoded.models) { _, remote in remote }
        let mergedAliases: [String: String]? = {
            if let existing = Self.builtInCatalog.aliases, let remote = decoded.aliases {
                return existing.merging(remote) { _, r in r }
            }
            return decoded.aliases ?? Self.builtInCatalog.aliases
        }()

        let effectiveCatalog = PricingCatalogPayload(
            version: decoded.version,
            updatedAt: decoded.updatedAt ?? now,
            models: mergedModels,
            aliases: mergedAliases
        )
        return try persistAndActivate(
            catalog: effectiveCatalog,
            lastUpdatedAt: decoded.updatedAt ?? now,
            checkedAt: now,
            remoteURLString: remoteURLString
        )
    }

    /// Refreshes pricing rates from a custom configured URL when set, otherwise fetches public LiteLLM + OpenRouter
    /// feeds concurrently (honoring 24h cache TTL and 5m failure retry cooldown). Silently falls back to cached or built-in rates.
    @discardableResult
    public func refreshFromRemoteIfConfigured(now: Date = Date(), force: Bool = false) async -> PricingCatalogStatus {
        if let customURL = remoteURLProvider() {
            do {
                let data = try await fetchJSONData(from: customURL, allowNonDefaultHost: true)
                return try applyCatalogData(data, remoteURLString: customURL.absoluteString, now: now)
            } catch {
                recordCheckTimestamp(now, failed: true)
                return status
            }
        }

        if !force {
            let snapshot = lock.withLock { (activeStatus, lastFailureAt) }
            if snapshot.0.source == .remoteCached,
               let updatedAt = snapshot.0.lastUpdatedAt,
               now.timeIntervalSince(updatedAt) < Self.cacheTTL {
                return snapshot.0
            }
            if let failedAt = snapshot.1,
               now.timeIntervalSince(failedAt) < Self.failureRetryCooldown {
                return snapshot.0
            }
        }

        guard liteLLMURL != nil || openRouterURL != nil else {
            return status
        }

        async let litellmTask: [String: [PricingTierRule]]? = {
            guard let url = self.liteLLMURL else { return nil }
            guard let data = try? await self.fetchJSONData(from: url, allowNonDefaultHost: false) else { return nil }
            return try? Self.parseLiteLLMPrices(data)
        }()
        async let openRouterTask: [String: [PricingTierRule]]? = {
            guard let url = self.openRouterURL else { return nil }
            guard let data = try? await self.fetchJSONData(from: url, allowNonDefaultHost: false) else { return nil }
            return try? Self.parseOpenRouterModels(data)
        }()

        let litellmModels = await litellmTask ?? [:]
        let openRouterModels = await openRouterTask ?? [:]

        guard !litellmModels.isEmpty || !openRouterModels.isEmpty else {
            recordCheckTimestamp(now, failed: true)
            return status
        }

        let mergedRemote = Self.mergeRemotePricingModels(litellm: litellmModels, openRouter: openRouterModels)
        let mergedModels = Self.mergeRemoteWithBuiltIn(remoteModels: mergedRemote)

        var sourceLabels: [String] = []
        if !litellmModels.isEmpty { sourceLabels.append("LiteLLM") }
        if !openRouterModels.isEmpty { sourceLabels.append("OpenRouter") }

        let versionDate = Self.versionDateString(from: now)
        let catalog = PricingCatalogPayload(
            version: "\(versionDate) (\(sourceLabels.joined(separator: "+")))",
            updatedAt: now,
            models: mergedModels,
            aliases: Self.builtInCatalog.aliases
        )
        guard catalog.isValid else {
            recordCheckTimestamp(now, failed: true)
            return status
        }

        do {
            return try persistAndActivate(
                catalog: catalog,
                lastUpdatedAt: now,
                checkedAt: now,
                remoteURLString: sourceLabels.joined(separator: ", ")
            )
        } catch {
            recordCheckTimestamp(now, failed: true)
            return status
        }
    }

    public func resetToBuiltIn() {
        if let cacheFileURL, FileManager.default.fileExists(atPath: cacheFileURL.path) {
            try? FileManager.default.removeItem(at: cacheFileURL)
        }
        lock.withLock {
            activeCatalog = Self.builtInCatalog
            lastFailureAt = nil
            activeStatus = PricingCatalogStatus(
                version: Self.builtInCatalog.version,
                source: .builtIn,
                lastUpdatedAt: nil,
                lastCheckedAt: nil,
                remoteURLString: nil
            )
        }
    }

    // MARK: - Remote Feed Parsing & Merging

    /// Parses LiteLLM `model_prices_and_context_window.json` into USD-per-1M-token pricing rules.
    public static func parseLiteLLMPrices(_ data: Data) throws -> [String: [PricingTierRule]] {
        guard !data.isEmpty,
              let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PricingCatalogError.invalidCatalogPayload
        }

        var bestBySlug: [String: (priority: Int, rules: [PricingTierRule])] = [:]
        func register(_ slug: String, rules: [PricingTierRule], priority: Int) {
            guard !slug.isEmpty, !rules.isEmpty else { return }
            if let existing = bestBySlug[slug], existing.priority >= priority {
                return
            }
            bestBySlug[slug] = (priority, rules)
        }

        for (rawKey, rawValue) in jsonObject {
            guard let entry = rawValue as? [String: Any] else { continue }
            if shouldSkipPricingKey(rawKey, entry: entry) { continue }

            guard let inputPerMillion = toValidPerMillionFromPerToken(entry["input_cost_per_token"]),
                  let outputPerMillion = toValidPerMillionFromPerToken(entry["output_cost_per_token"]),
                  inputPerMillion > 0 || outputPerMillion > 0 else {
                continue
            }

            let explicitCacheRead = toValidPerMillionFromPerToken(
                entry["cache_read_input_token_cost"] ?? entry["cache_read_cost_per_token"]
            )
            let cacheReadPerMillion: Double = {
                if let explicitCacheRead { return explicitCacheRead }
                if supportsPromptCachingHeuristic(rawKey, entry: entry, source: "litellm") {
                    return roundToSixDecimals(inputPerMillion * 0.1)
                }
                return 0
            }()

            let explicitCacheWrite = toValidPerMillionFromPerToken(
                entry["cache_creation_input_token_cost"] ?? entry["cache_write_cost_per_token"]
            )

            var rules: [PricingTierRule] = []
            let aboveInput = toValidPerMillionFromPerToken(entry["input_cost_per_token_above_200k_tokens"])
            let aboveOutput = toValidPerMillionFromPerToken(entry["output_cost_per_token_above_200k_tokens"])
            if let aboveInput, let aboveOutput, (aboveInput > 0 || aboveOutput > 0) {
                let aboveCache = toValidPerMillionFromPerToken(entry["cache_read_input_token_cost_above_200k_tokens"])
                    ?? (supportsPromptCachingHeuristic(rawKey, entry: entry, source: "litellm") ? roundToSixDecimals(aboveInput * 0.1) : 0)
                let aboveWrite = toValidPerMillionFromPerToken(entry["cache_creation_input_token_cost_above_200k_tokens"])
                rules.append(PricingTierRule(
                    maxPromptTokens: 200_000,
                    inputPerMillionUSD: inputPerMillion,
                    outputPerMillionUSD: outputPerMillion,
                    cacheReadPerMillionUSD: cacheReadPerMillion,
                    cacheWritePerMillionUSD: explicitCacheWrite
                ))
                rules.append(PricingTierRule(
                    minPromptTokens: 200_001,
                    inputPerMillionUSD: aboveInput,
                    outputPerMillionUSD: aboveOutput,
                    cacheReadPerMillionUSD: aboveCache,
                    cacheWritePerMillionUSD: aboveWrite
                ))
            } else {
                rules.append(PricingTierRule(
                    inputPerMillionUSD: inputPerMillion,
                    outputPerMillionUSD: outputPerMillion,
                    cacheReadPerMillionUSD: cacheReadPerMillion,
                    cacheWritePerMillionUSD: explicitCacheWrite
                ))
            }

            guard let slug = canonicalizeRemoteSlug(rawKey) else { continue }
            let priority = liteLLMKeyPriority(rawKey)
            register(slug, rules: rules, priority: priority)

            if let undated = replacingRegex(slug, pattern: #"-(?:20\d{6}|v\d+)$"#, with: ""),
               !undated.isEmpty, undated != slug {
                register(undated, rules: rules, priority: max(0, priority - 2))
            }
        }

        return bestBySlug.mapValues(\.rules)
    }

    /// Parses OpenRouter `/api/v1/models` payload into USD-per-1M-token pricing rules.
    public static func parseOpenRouterModels(_ data: Data) throws -> [String: [PricingTierRule]] {
        guard !data.isEmpty,
              let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = jsonObject["data"] as? [[String: Any]] else {
            throw PricingCatalogError.invalidCatalogPayload
        }

        var result: [String: [PricingTierRule]] = [:]
        for item in items {
            guard let rawId = item["id"] as? String else { continue }
            let trimmedId = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedId.isEmpty, !shouldSkipPricingKey(trimmedId, entry: item) else { continue }
            guard let pricing = item["pricing"] as? [String: Any] else { continue }

            guard let inputPerMillion = toValidPerMillionFromPerToken(pricing["prompt"]),
                  let outputPerMillion = toValidPerMillionFromPerToken(pricing["completion"]),
                  inputPerMillion > 0 || outputPerMillion > 0 else {
                continue
            }

            let explicitCacheRead = toValidPerMillionFromPerToken(
                pricing["input_cache_read"] ?? pricing["cache_read"]
            )
            let cacheReadPerMillion: Double = {
                if let explicitCacheRead { return explicitCacheRead }
                if supportsPromptCachingHeuristic(trimmedId, entry: item, source: "openrouter") {
                    return roundToSixDecimals(inputPerMillion * 0.1)
                }
                return 0
            }()
            let explicitCacheWrite = toValidPerMillionFromPerToken(
                pricing["input_cache_write"] ?? pricing["cache_write"]
            )

            guard let slug = canonicalizeRemoteSlug(trimmedId), result[slug] == nil else { continue }
            result[slug] = [
                PricingTierRule(
                    inputPerMillionUSD: inputPerMillion,
                    outputPerMillionUSD: outputPerMillion,
                    cacheReadPerMillionUSD: cacheReadPerMillion,
                    cacheWritePerMillionUSD: explicitCacheWrite
                )
            ]
        }

        return result
    }

    /// Merges LiteLLM (primary) and OpenRouter (secondary fallback for missing models).
    public static func mergeRemotePricingModels(
        litellm: [String: [PricingTierRule]],
        openRouter: [String: [PricingTierRule]]
    ) -> [String: [PricingTierRule]] {
        var merged: [String: [PricingTierRule]] = [:]
        var existingCandidates: Set<String> = []

        for (key, rules) in litellm where !rules.isEmpty && rules.allSatisfy(\.isValid) {
            merged[key] = rules
            for candidate in TokenCostEstimator.buildModelPricingKeyCandidates(key) {
                existingCandidates.insert(candidate)
            }
        }

        for (key, rules) in openRouter where !rules.isEmpty && rules.allSatisfy(\.isValid) {
            let candidates = TokenCostEstimator.buildModelPricingKeyCandidates(key)
            if candidates.contains(where: { existingCandidates.contains($0) }) {
                continue
            }
            merged[key] = rules
            for candidate in candidates {
                existingCandidates.insert(candidate)
            }
        }

        return merged
    }

    /// Merges remote flat rules with built-in catalog, keeping built-in historical `effectiveTo` rules and missing fallback models.
    private static func mergeRemoteWithBuiltIn(
        remoteModels: [String: [PricingTierRule]]
    ) -> [String: [PricingTierRule]] {
        var merged = builtInCatalog.models
        for (key, remoteRules) in remoteModels where !remoteRules.isEmpty && remoteRules.allSatisfy(\.isValid) {
            if let builtInRules = builtInCatalog.models[key] {
                let historicalRules = builtInRules.filter { ($0.effectiveTo?.isEmpty == false) }
                if !historicalRules.isEmpty {
                    let effectiveFrom = maxEffectiveFrom(after: historicalRules)
                    let adjustedRemote = remoteRules.map { rule in
                        PricingTierRule(
                            effectiveFrom: rule.effectiveFrom ?? effectiveFrom,
                            effectiveTo: rule.effectiveTo,
                            minPromptTokens: rule.minPromptTokens,
                            maxPromptTokens: rule.maxPromptTokens,
                            inputPerMillionUSD: rule.inputPerMillionUSD,
                            outputPerMillionUSD: rule.outputPerMillionUSD,
                            cacheReadPerMillionUSD: rule.cacheReadPerMillionUSD,
                            cacheWritePerMillionUSD: rule.cacheWritePerMillionUSD
                        )
                    }
                    merged[key] = historicalRules + adjustedRemote
                } else {
                    merged[key] = remoteRules
                }
            } else {
                merged[key] = remoteRules
            }
        }
        return merged
    }

    private static func maxEffectiveFrom(after historicalRules: [PricingTierRule]) -> String? {
        guard let latestTo = historicalRules.compactMap(\.effectiveTo).max() else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let toDate = formatter.date(from: latestTo),
              let nextDay = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: toDate) else {
            return nil
        }
        return formatter.string(from: nextDay)
    }

    private static func canonicalizeRemoteSlug(_ rawKey: String) -> String? {
        guard let slug = TokenCostEstimator.normalizeModelSlug(rawKey) else { return nil }
        if let staticKey = TokenCostEstimator.normalizeModelKey(slug) {
            return staticKey
        }
        return slug
    }

    private static func shouldSkipPricingKey(_ rawKey: String, entry: [String: Any]) -> Bool {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.isEmpty || key == "sample_spec" { return true }
        if matchesRegex(key, pattern: #"^(?:ft:|batch/)"#) { return true }
        if matchesRegex(key, pattern: #"(?:^|[:/])(?:free|extended|beta)$"#) { return true }
        if matchesRegex(key, pattern: #"(?:dall-e|whisper|tts-|embedding|moderation|rerank|imagen|veo)"#) { return true }
        if let mode = (entry["mode"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !mode.isEmpty,
           !["chat", "responses", "completion"].contains(mode) {
            return true
        }
        return false
    }

    private static func liteLLMKeyPriority(_ rawKey: String) -> Int {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return 0 }
        let isDated = matchesRegex(key, pattern: #"(?:-\d{8}|-v\d+:\d+)$"#)
        guard let slashIndex = key.firstIndex(of: "/") else {
            return isDated ? 3 : 4
        }
        let prefix = String(key[..<slashIndex])
        if ["gemini", "google", "anthropic", "openai", "xai", "deepseek"].contains(prefix) {
            return isDated ? 3 : 4
        }
        if prefix == "vertex_ai" || prefix == "vertex_ai_beta" {
            return 2
        }
        return 1
    }

    private static func supportsPromptCachingHeuristic(_ rawKey: String, entry: [String: Any], source: String) -> Bool {
        if let flag = entry["supports_prompt_caching"] as? Bool {
            return flag
        }
        if source == "openrouter", let params = entry["supported_parameters"] as? [String] {
            if params.contains(where: { $0.localizedCaseInsensitiveContains("cache") }) {
                return true
            }
        }
        let lower = rawKey.lowercased()
        return matchesRegex(lower, pattern: #"(?:gemini|claude|anthropic|gpt-4|gpt-5|o1|o3|o4|deepseek|grok|qwen)"#)
    }

    private static func toValidPerMillionFromPerToken(_ rawValue: Any?) -> Double? {
        let numeric: Double?
        if let num = rawValue as? Double {
            numeric = num
        } else if let num = rawValue as? Int {
            numeric = Double(num)
        } else if let num = rawValue as? NSNumber {
            numeric = num.doubleValue
        } else if let str = rawValue as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            numeric = trimmed.isEmpty ? nil : Double(trimmed)
        } else {
            numeric = nil
        }
        guard let value = numeric, value.isFinite, value >= 0 else { return nil }
        let perMillion = roundToSixDecimals(value * 1_000_000.0)
        return (perMillion.isFinite && perMillion >= 0 && perMillion <= maxUSDPerMillion) ? perMillion : nil
    }

    private static func roundToSixDecimals(_ value: Double) -> Double {
        (value * 1_000_000.0).rounded() / 1_000_000.0
    }

    private static func versionDateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func matchesRegex(_ input: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.firstMatch(in: input, options: [], range: range) != nil
    }

    private static func replacingRegex(_ input: String, pattern: String, with template: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }

    // MARK: - Persistence & Networking

    private func persistAndActivate(
        catalog: PricingCatalogPayload,
        lastUpdatedAt: Date,
        checkedAt: Date,
        remoteURLString: String?
    ) throws -> PricingCatalogStatus {
        let envelope = PricingCatalogPersistedEnvelope(
            catalog: catalog,
            lastUpdatedAt: lastUpdatedAt,
            lastCheckedAt: checkedAt,
            remoteURLString: remoteURLString
        )

        if let cacheFileURL {
            let parent = cacheFileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            let encoded = try QuotaSnapshot.makeJSONEncoder().encode(envelope)
            try encoded.write(to: cacheFileURL, options: .atomic)
        }

        let nextStatus = PricingCatalogStatus(
            version: catalog.version,
            source: .remoteCached,
            lastUpdatedAt: lastUpdatedAt,
            lastCheckedAt: checkedAt,
            remoteURLString: remoteURLString
        )
        lock.withLock {
            activeCatalog = catalog
            activeStatus = nextStatus
            lastFailureAt = nil
        }
        return nextStatus
    }

    private func fetchJSONData(from url: URL, allowNonDefaultHost: Bool) async throws -> Data {
        if !allowNonDefaultHost {
            guard url.scheme?.lowercased() == "https",
                  let host = url.host?.lowercased(),
                  Self.allowedRemoteHosts.contains(host) else {
                throw PricingCatalogError.invalidCatalogPayload
            }
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GQuota/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              data.count <= Self.maxPayloadBytes else {
            throw PricingCatalogError.invalidCatalogPayload
        }
        return data
    }

    private func recordCheckTimestamp(_ now: Date, failed: Bool = false) {
        lock.withLock {
            if failed { lastFailureAt = now }
            activeStatus = PricingCatalogStatus(
                version: activeStatus.version,
                source: activeStatus.source,
                lastUpdatedAt: activeStatus.lastUpdatedAt,
                lastCheckedAt: now,
                remoteURLString: activeStatus.remoteURLString
            )
        }
    }

    private func loadPersistedCacheIfValid() {
        guard let cacheFileURL,
              FileManager.default.fileExists(atPath: cacheFileURL.path),
              let data = try? Data(contentsOf: cacheFileURL),
              !data.isEmpty,
              let envelope = try? QuotaSnapshot.makeJSONDecoder().decode(PricingCatalogPersistedEnvelope.self, from: data),
              envelope.catalog.isValid else {
            return
        }

        let mergedModels = Self.builtInCatalog.models.merging(envelope.catalog.models) { _, cached in cached }
        let mergedAliases: [String: String]? = {
            if let existing = Self.builtInCatalog.aliases, let cached = envelope.catalog.aliases {
                return existing.merging(cached) { _, c in c }
            }
            return envelope.catalog.aliases ?? Self.builtInCatalog.aliases
        }()
        let effectiveCatalog = PricingCatalogPayload(
            version: envelope.catalog.version,
            updatedAt: envelope.catalog.updatedAt ?? envelope.lastUpdatedAt,
            models: mergedModels,
            aliases: mergedAliases
        )

        lock.withLock {
            activeCatalog = effectiveCatalog
            activeStatus = PricingCatalogStatus(
                version: effectiveCatalog.version,
                source: .remoteCached,
                lastUpdatedAt: envelope.lastUpdatedAt,
                lastCheckedAt: envelope.lastCheckedAt,
                remoteURLString: envelope.remoteURLString
            )
        }
    }

    private static func defaultRemoteURL() -> URL? {
        if let raw = UserDefaults.standard.string(forKey: remoteURLUserDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let url = URL(string: raw),
           let scheme = url.scheme?.lowercased(),
           scheme == "https" || scheme == "http" {
            return url
        }
        if let raw = Bundle.main.object(forInfoDictionaryKey: "GQuotaPricingCatalogURL") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme?.lowercased() == "https" {
                return url
            }
        }
        return nil
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}
