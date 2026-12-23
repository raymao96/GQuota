import Foundation

/// Supported web-based quota services governed by pure-data adapter rules.
public enum WebAdapterServiceKind: String, Codable, CaseIterable, Sendable {
    case gemini
    case antigravity

    /// Strictly allowed HTTPS hostnames for candidate URLs of this service.
    public var allowedHosts: Set<String> {
        switch self {
        case .gemini:
            return ["gemini.google.com"]
        case .antigravity:
            return ["antigravity.google.com"]
        }
    }
}

/// Pure-data rule set for a single web quota adapter.
/// Contains only validated HTTPS candidate URLs and plain-string keywords/anchors—never executable JavaScript.
public struct WebServiceAdapterRule: Codable, Equatable, Sendable {
    public let candidateURLs: [String]
    public let navigationTabKeywords: [String]
    public let settingsButtonKeywords: [String]
    public let domAnchors: [String]
    public let rpcKeywords: [String]

    public init(
        candidateURLs: [String],
        navigationTabKeywords: [String],
        settingsButtonKeywords: [String],
        domAnchors: [String],
        rpcKeywords: [String]
    ) {
        self.candidateURLs = candidateURLs
        self.navigationTabKeywords = navigationTabKeywords
        self.settingsButtonKeywords = settingsButtonKeywords
        self.domAnchors = domAnchors
        self.rpcKeywords = rpcKeywords
    }

    /// Validates that every candidate URL uses `https` on an allowlisted host and keywords stay within safe bounds.
    public func isValid(for service: WebAdapterServiceKind) -> Bool {
        guard !candidateURLs.isEmpty,
              candidateURLs.count <= WebAdapterRules.maxCandidateURLs,
              candidateURLs.allSatisfy({ Self.isAllowedCandidateURL($0, allowedHosts: service.allowedHosts) }) else {
            return false
        }
        guard !domAnchors.isEmpty,
              !rpcKeywords.isEmpty,
              Self.areSafeKeywords(navigationTabKeywords),
              Self.areSafeKeywords(settingsButtonKeywords),
              Self.areSafeKeywords(domAnchors),
              Self.areSafeKeywords(rpcKeywords) else {
            return false
        }
        return true
    }

    /// Returns validated `URL` instances for all `candidateURLs`.
    public func validatedCandidateURLs(for service: WebAdapterServiceKind) -> [URL] {
        candidateURLs.compactMap { raw in
            guard Self.isAllowedCandidateURL(raw, allowedHosts: service.allowedHosts) else { return nil }
            return URL(string: raw)
        }
    }

    public static func isAllowedCandidateURL(_ rawURL: String, allowedHosts: Set<String>) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 512,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host?.lowercased(),
              allowedHosts.contains(host) else {
            return false
        }
        return true
    }

    private static func areSafeKeywords(_ items: [String]) -> Bool {
        guard items.count <= WebAdapterRules.maxKeywordsPerList else { return false }
        return items.allSatisfy { item in
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty
                && trimmed.count <= WebAdapterRules.maxKeywordLength
                && !trimmed.contains("\n")
                && !trimmed.contains("\r")
                && !trimmed.contains("\0")
        }
    }
}

/// Top-level pure-data remote rule payload (`adapter_rules_v1.json`).
public struct WebAdapterRules: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maxCandidateURLs = 12
    public static let maxKeywordsPerList = 48
    public static let maxKeywordLength = 128

    public let schemaVersion: Int
    public let updatedAt: String
    public let gemini: WebServiceAdapterRule
    public let antigravity: WebServiceAdapterRule

    public init(
        schemaVersion: Int = WebAdapterRules.currentSchemaVersion,
        updatedAt: String,
        gemini: WebServiceAdapterRule,
        antigravity: WebServiceAdapterRule
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.gemini = gemini
        self.antigravity = antigravity
    }

    public var isValid: Bool {
        schemaVersion == Self.currentSchemaVersion
            && !updatedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && updatedAt.count <= 64
            && gemini.isValid(for: .gemini)
            && antigravity.isValid(for: .antigravity)
    }

    public var versionLabel: String {
        "v\(schemaVersion)-\(updatedAt)"
    }

    public func rule(for service: WebAdapterServiceKind) -> WebServiceAdapterRule {
        switch service {
        case .gemini: return gemini
        case .antigravity: return antigravity
        }
    }

    /// Compile-time fallback rules used when offline or when remote rules fail validation.
    public static let builtInDefault = WebAdapterRules(
        schemaVersion: currentSchemaVersion,
        updatedAt: "2026-12-23",
        gemini: WebServiceAdapterRule(
            candidateURLs: [
                "https://gemini.google.com/usage",
                "https://gemini.google.com/settings/usage",
                "https://gemini.google.com/app"
            ],
            navigationTabKeywords: [
                "usage",
                "quota",
                "billing",
                "limits",
                "用量",
                "使用量",
                "配額",
                "額度"
            ],
            settingsButtonKeywords: [
                "settings",
                "設定",
                "设置"
            ],
            domAnchors: [
                "five hour",
                "weekly limit",
                "usage limits",
                "getusageinfo",
                "gxu_five_hourly",
                "gxu_weekly"
            ],
            rpcKeywords: [
                "GEMINI_WEB_GRAPHQL/executeQuery",
                "getUsageInfo",
                "GXU_FIVE_HOURLY",
                "GXU_WEEKLY",
                "includeUsageLimits",
                "UsagePageQuery"
            ]
        ),
        antigravity: WebServiceAdapterRule(
            candidateURLs: [
                "https://antigravity.google.com/remote?settingsOpen=true&settingsScreen=Usage",
                "https://antigravity.google.com/remote?settingsOpen=true&settingsScreen=Models",
                "https://antigravity.google.com/remote"
            ],
            navigationTabKeywords: [
                "usage",
                "models & usage",
                "quota",
                "billing",
                "用量",
                "使用量",
                "配額",
                "models",
                "模型"
            ],
            settingsButtonKeywords: [
                "settings",
                "設定",
                "设置"
            ],
            domAnchors: [
                "models & usage",
                "manage your plan, model quota",
                "gemini models",
                "weekly limit remaining",
                "five hour limit remaining"
            ],
            rpcKeywords: [
                "retrieveuserquotasummary",
                "retrieveuserquota",
                "fetchavailablemodels",
                "listavailablemodels",
                "getuserstatus",
                "getquota",
                "getcredits",
                "aicredits",
                "credits",
                "usagelimits",
                "modelquota",
                "baselinequota",
                "getusageinfo",
                "remainingfraction",
                "percentageused",
                "windowrefreshesat",
                "resettime",
                "quota"
            ]
        )
    )
}

/// Locally persisted last-known-good route for a web quota adapter.
public struct WebAdapterCachedRoute: Codable, Equatable, Sendable {
    public let url: String?
    public let tabKeyword: String?
    public let updatedAt: Date

    public init(url: String? = nil, tabKeyword: String? = nil, updatedAt: Date = Date()) {
        self.url = url
        self.tabKeyword = tabKeyword
        self.updatedAt = updatedAt
    }
}

public enum WebAdapterRulesSource: String, Codable, Equatable, Sendable {
    case builtIn
    case remoteCached
}

public struct WebAdapterRulesStatus: Equatable, Sendable {
    public let schemaVersion: Int
    public let version: String
    public let source: WebAdapterRulesSource
    public let lastUpdatedAt: Date?
    public let lastCheckedAt: Date?
    public let remoteURLString: String?
    public let etag: String?

    public init(
        schemaVersion: Int,
        version: String,
        source: WebAdapterRulesSource,
        lastUpdatedAt: Date? = nil,
        lastCheckedAt: Date? = nil,
        remoteURLString: String? = nil,
        etag: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.version = version
        self.source = source
        self.lastUpdatedAt = lastUpdatedAt
        self.lastCheckedAt = lastCheckedAt
        self.remoteURLString = remoteURLString
        self.etag = etag
    }
}

public enum WebAdapterRulesError: Error, Equatable {
    case invalidRulesPayload
    case disallowedCandidateHost
    case payloadTooLarge
}
