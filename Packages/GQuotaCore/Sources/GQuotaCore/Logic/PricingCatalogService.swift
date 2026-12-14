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

/// Lightweight pricing catalog manager with built-in official fallback and optional remote JSON hot-update.
public final class PricingCatalogService: @unchecked Sendable {
    public static let remoteURLUserDefaultsKey = "GQuota.PricingCatalogURL"
    public static let shared = PricingCatalogService()

    public static let builtInVersion = "2026-12-13"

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
    private let urlSession: URLSession

    private var activeCatalog: PricingCatalogPayload
    private var activeStatus: PricingCatalogStatus

    public init(
        cacheFileURL: URL? = nil,
        remoteURLProvider: (@Sendable () -> URL?)? = nil,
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
        let envelope = PricingCatalogPersistedEnvelope(
            catalog: effectiveCatalog,
            lastUpdatedAt: decoded.updatedAt ?? now,
            lastCheckedAt: now,
            remoteURLString: remoteURLString
        )

        if let cacheFileURL {
            let parent = cacheFileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            let encoded = try QuotaSnapshot.makeJSONEncoder().encode(envelope)
            try encoded.write(to: cacheFileURL, options: .atomic)
        }

        let nextStatus = PricingCatalogStatus(
            version: effectiveCatalog.version,
            source: .remoteCached,
            lastUpdatedAt: envelope.lastUpdatedAt,
            lastCheckedAt: now,
            remoteURLString: remoteURLString
        )
        lock.withLock {
            activeCatalog = effectiveCatalog
            activeStatus = nextStatus
        }
        return nextStatus
    }

    /// Checks for a remote JSON pricing catalog update when a remote URL is configured.
    /// Silently falls back to cached or built-in rates if offline, unconfigured, or invalid.
    @discardableResult
    public func refreshFromRemoteIfConfigured(now: Date = Date()) async -> PricingCatalogStatus {
        guard let url = remoteURLProvider() else {
            return status
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                recordCheckTimestamp(now)
                return status
            }
            return try applyCatalogData(data, remoteURLString: url.absoluteString, now: now)
        } catch {
            recordCheckTimestamp(now)
            return status
        }
    }

    public func resetToBuiltIn() {
        if let cacheFileURL, FileManager.default.fileExists(atPath: cacheFileURL.path) {
            try? FileManager.default.removeItem(at: cacheFileURL)
        }
        lock.withLock {
            activeCatalog = Self.builtInCatalog
            activeStatus = PricingCatalogStatus(
                version: Self.builtInCatalog.version,
                source: .builtIn,
                lastUpdatedAt: nil,
                lastCheckedAt: nil,
                remoteURLString: nil
            )
        }
    }

    private func recordCheckTimestamp(_ now: Date) {
        lock.withLock {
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
              envelope.catalog.isValid,
              envelope.catalog.version >= Self.builtInCatalog.version else {
            return
        }

        lock.withLock {
            activeCatalog = envelope.catalog
            activeStatus = PricingCatalogStatus(
                version: envelope.catalog.version,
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
