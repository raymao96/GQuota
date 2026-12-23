import Foundation

/// Origin and health status of a `QuotaSnapshot`.
public enum SnapshotDataSource: String, Codable, Equatable, Sendable {
    case accountSession
    case localCache
    case authRequired
    case parseError
    case stale

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "manual" {
            self = .authRequired
        } else if let known = SnapshotDataSource(rawValue: raw) {
            self = known
        } else {
            self = .parseError
        }
    }

    public var isHealthy: Bool {
        switch self {
        case .accountSession, .localCache:
            return true
        case .authRequired, .parseError, .stale:
            return false
        }
    }

    public var badgeText: String {
        badgeText(for: .current)
    }

    public func badgeText(for language: AppLanguage) -> String {
        switch self {
        case .accountSession:
            return GQuotaL10n.string(.sourceAccountSession, language: language)
        case .localCache:
            return GQuotaL10n.string(.sourceLocalCache, language: language)
        case .authRequired:
            return GQuotaL10n.string(.sourceAuthRequired, language: language)
        case .parseError:
            return GQuotaL10n.string(.sourceParseError, language: language)
        case .stale:
            return GQuotaL10n.string(.sourceStale, language: language)
        }
    }
}

/// Read-only token count aggregates extracted from local official CLI/IDE archives (no prompt content).
public struct LocalTokens: Codable, Equatable, Sendable {
    public let todayTokens: Int
    public let weekTokens: Int

    public init(todayTokens: Int, weekTokens: Int) {
        self.todayTokens = max(0, todayTokens)
        self.weekTokens = max(0, weekTokens)
    }

    public static let zero = LocalTokens(todayTokens: 0, weekTokens: 0)
}

/// Secondary model quota pool carried alongside a primary `QuotaSnapshot`
/// (e.g., Antigravity's `Claude and GPT models` pool paired under primary `Gemini Models`).
public struct SecondaryPoolQuota: Codable, Equatable, Sendable {
    public let displayName: String
    public let fiveHour: QuotaWindow
    public let weekly: QuotaWindow

    public init(displayName: String, fiveHour: QuotaWindow, weekly: QuotaWindow) {
        self.displayName = displayName
        self.fiveHour = fiveHour
        self.weekly = weekly
    }
}

/// Unified Schema v1 quota snapshot shared between macOS, WidgetKit, and future iOS sync.
public struct QuotaSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let service: PoolKind
    public let fiveHour: QuotaWindow
    public let weekly: QuotaWindow
    public let secondaryPool: SecondaryPoolQuota?
    public let trendPoints: [Double]
    public let localTokens: LocalTokens
    public let dataSource: SnapshotDataSource
    public let syncedAt: Date
    public let sourceDevice: String

    public init(
        schemaVersion: Int = QuotaSnapshot.currentSchemaVersion,
        service: PoolKind,
        fiveHour: QuotaWindow,
        weekly: QuotaWindow,
        secondaryPool: SecondaryPoolQuota? = nil,
        trendPoints: [Double] = [],
        localTokens: LocalTokens = .zero,
        dataSource: SnapshotDataSource,
        syncedAt: Date,
        sourceDevice: String
    ) {
        self.schemaVersion = schemaVersion
        self.service = service
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.secondaryPool = secondaryPool
        self.trendPoints = trendPoints.map(QuotaWindow.clamp)
        self.localTokens = localTokens
        self.dataSource = dataSource
        self.syncedAt = syncedAt
        self.sourceDevice = sourceDevice
    }

    /// True when the snapshot carries real quota ratios (live or stale cached),
    /// as opposed to `.authRequired` or `.parseError` placeholders.
    public var hasUsableQuota: Bool {
        dataSource.isHealthy || dataSource == .stale
    }

    /// Returns a copy preserving existing quota values while updating `dataSource` (e.g. `.stale` / `.authRequired`).
    public func withDataSource(_ newSource: SnapshotDataSource) -> QuotaSnapshot {
        QuotaSnapshot(
            schemaVersion: schemaVersion,
            service: service,
            fiveHour: fiveHour,
            weekly: weekly,
            secondaryPool: secondaryPool,
            trendPoints: trendPoints,
            localTokens: localTokens,
            dataSource: newSource,
            syncedAt: syncedAt,
            sourceDevice: sourceDevice
        )
    }

    /// Returns a copy with updated `localTokens`.
    public func withLocalTokens(_ tokens: LocalTokens) -> QuotaSnapshot {
        QuotaSnapshot(
            schemaVersion: schemaVersion,
            service: service,
            fiveHour: fiveHour,
            weekly: weekly,
            secondaryPool: secondaryPool,
            trendPoints: trendPoints,
            localTokens: tokens,
            dataSource: dataSource,
            syncedAt: syncedAt,
            sourceDevice: sourceDevice
        )
    }

    /// Creates an empty placeholder snapshot representing an unauthenticated state (UI renders Sign-In CTA instead of fake percentages).
    public static func unauthenticated(service: PoolKind, now: Date = Date(), device: String = "Mac") -> QuotaSnapshot {
        QuotaSnapshot(
            service: service,
            fiveHour: QuotaWindow(
                remainingRatio: 0,
                resetAt: now.addingTimeInterval(QuotaWindow.fiveHourDuration),
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0,
                resetAt: now.addingTimeInterval(QuotaWindow.weeklyDuration),
                windowDuration: QuotaWindow.weeklyDuration
            ),
            trendPoints: [],
            localTokens: .zero,
            dataSource: .authRequired,
            syncedAt: now,
            sourceDevice: device
        )
    }

    /// Creates a degraded `.parseError` snapshot carrying only real local token counts without fake quota percentages.
    public static func parseError(
        service: PoolKind,
        localTokens: LocalTokens = .zero,
        now: Date = Date(),
        device: String = "Mac"
    ) -> QuotaSnapshot {
        QuotaSnapshot(
            service: service,
            fiveHour: QuotaWindow(
                remainingRatio: 0,
                resetAt: now,
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0,
                resetAt: now,
                windowDuration: QuotaWindow.weeklyDuration
            ),
            trendPoints: [],
            localTokens: localTokens,
            dataSource: .parseError,
            syncedAt: now,
            sourceDevice: device
        )
    }

    public static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    public static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Atomic bundle persisted in App Group storage for WidgetKit and Menu Bar synchronization.
public struct QuotaSnapshotBundle: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let gemini: QuotaSnapshot
    public let antigravity: QuotaSnapshot
    public let preferences: WidgetPreferences
    public let isSignedIn: Bool
    public let isGeminiSignedIn: Bool
    public let isAntigravitySignedIn: Bool
    public let geminiErrorDetail: String?
    public let antigravityErrorDetail: String?
    public let accountDisplayLabel: String?
    public let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case gemini
        case antigravity
        case preferences
        case isSignedIn
        case isGeminiSignedIn
        case isAntigravitySignedIn
        case geminiErrorDetail
        case antigravityErrorDetail
        case accountDisplayLabel
        case updatedAt
    }

    public init(
        schemaVersion: Int = QuotaSnapshot.currentSchemaVersion,
        gemini: QuotaSnapshot,
        antigravity: QuotaSnapshot,
        preferences: WidgetPreferences = WidgetPreferences(),
        isSignedIn: Bool? = nil,
        isGeminiSignedIn: Bool? = nil,
        isAntigravitySignedIn: Bool? = nil,
        geminiErrorDetail: String? = nil,
        antigravityErrorDetail: String? = nil,
        accountDisplayLabel: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.gemini = gemini
        self.antigravity = antigravity
        self.preferences = preferences
        let resolvedGemini = isGeminiSignedIn ?? ((isSignedIn ?? false) && gemini.dataSource != .authRequired)
        let resolvedAgy = isAntigravitySignedIn ?? ((isSignedIn ?? false) && antigravity.dataSource != .authRequired)
        self.isGeminiSignedIn = resolvedGemini
        self.isAntigravitySignedIn = resolvedAgy
        self.isSignedIn = isSignedIn ?? (resolvedGemini || resolvedAgy)
        self.geminiErrorDetail = geminiErrorDetail
        self.antigravityErrorDetail = antigravityErrorDetail
        self.accountDisplayLabel = accountDisplayLabel
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? QuotaSnapshot.currentSchemaVersion
        let gemini = try container.decode(QuotaSnapshot.self, forKey: .gemini)
        let antigravity = try container.decode(QuotaSnapshot.self, forKey: .antigravity)
        let preferences = try container.decodeIfPresent(WidgetPreferences.self, forKey: .preferences) ?? WidgetPreferences()
        let isSignedIn = try container.decodeIfPresent(Bool.self, forKey: .isSignedIn)
        let isGeminiSignedIn = try container.decodeIfPresent(Bool.self, forKey: .isGeminiSignedIn)
        let isAntigravitySignedIn = try container.decodeIfPresent(Bool.self, forKey: .isAntigravitySignedIn)
        let geminiErrorDetail = try container.decodeIfPresent(String.self, forKey: .geminiErrorDetail)
        let antigravityErrorDetail = try container.decodeIfPresent(String.self, forKey: .antigravityErrorDetail)
        let accountDisplayLabel = try container.decodeIfPresent(String.self, forKey: .accountDisplayLabel)
        let updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()

        self.init(
            schemaVersion: schemaVersion,
            gemini: gemini,
            antigravity: antigravity,
            preferences: preferences,
            isSignedIn: isSignedIn,
            isGeminiSignedIn: isGeminiSignedIn,
            isAntigravitySignedIn: isAntigravitySignedIn,
            geminiErrorDetail: geminiErrorDetail,
            antigravityErrorDetail: antigravityErrorDetail,
            accountDisplayLabel: accountDisplayLabel,
            updatedAt: updatedAt
        )
    }

    public func snapshot(for pool: PoolKind) -> QuotaSnapshot {
        switch pool {
        case .gemini:
            return gemini
        case .antigravity:
            return antigravity
        }
    }

    public var allSnapshots: [QuotaSnapshot] {
        [gemini, antigravity]
    }
}
