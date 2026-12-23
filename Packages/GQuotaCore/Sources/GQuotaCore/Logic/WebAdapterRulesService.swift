import Foundation

private struct WebAdapterRulesPersistedEnvelope: Codable {
    let rules: WebAdapterRules
    let lastUpdatedAt: Date
    let lastCheckedAt: Date
    let remoteURLString: String?
    let etag: String?
}

/// Manages pure-data web adapter rules with built-in defaults, remote JSON hot-updates
/// (TTL cache + ETag + timeout), strict HTTPS/host allowlisting, and last-known-good route caching.
public final class WebAdapterRulesService: @unchecked Sendable {
    public static let remoteURLUserDefaultsKey = "GQuota.WebAdapterRulesURL"
    public static let cachedRouteKeyPrefix = "GQuota.WebAdapterCachedRoute."
    public static let shared = WebAdapterRulesService()

    public static let cacheTTL: TimeInterval = 6 * 60 * 60
    public static let failureRetryCooldown: TimeInterval = 5 * 60
    public static let maxPayloadBytes = 256 * 1024

    private let lock = NSLock()
    private let cacheFileURL: URL?
    private let userDefaults: UserDefaults
    private let remoteURLProvider: @Sendable () -> URL?
    private let urlSession: URLSession

    private var activeRules: WebAdapterRules
    private var activeStatus: WebAdapterRulesStatus
    private var lastFailureAt: Date?

    public init(
        cacheFileURL: URL? = nil,
        userDefaults: UserDefaults = .standard,
        remoteURLProvider: (@Sendable () -> URL?)? = nil,
        urlSession: URLSession = .shared
    ) {
        if let cacheFileURL {
            self.cacheFileURL = cacheFileURL
        } else {
            self.cacheFileURL = try? AppGroupSnapshotStore().storageDirectoryURL()
                .appendingPathComponent("web_adapter_rules_cache.json", isDirectory: false)
        }
        self.userDefaults = userDefaults
        self.remoteURLProvider = remoteURLProvider ?? { Self.defaultRemoteURL() }
        self.urlSession = urlSession

        let fallback = WebAdapterRules.builtInDefault
        self.activeRules = fallback
        self.activeStatus = WebAdapterRulesStatus(
            schemaVersion: fallback.schemaVersion,
            version: fallback.versionLabel,
            source: .builtIn,
            lastUpdatedAt: nil,
            lastCheckedAt: nil,
            remoteURLString: nil,
            etag: nil
        )

        loadPersistedCacheIfValid()
    }

    public var currentRules: WebAdapterRules {
        lock.withLock { activeRules }
    }

    public var status: WebAdapterRulesStatus {
        lock.withLock { activeStatus }
    }

    /// Validates, activates, and persists a remote `adapter_rules_v1.json` payload.
    @discardableResult
    public func applyRulesData(
        _ data: Data,
        remoteURLString: String? = nil,
        etag: String? = nil,
        now: Date = Date()
    ) throws -> WebAdapterRulesStatus {
        guard !data.isEmpty else {
            throw WebAdapterRulesError.invalidRulesPayload
        }
        guard data.count <= Self.maxPayloadBytes else {
            throw WebAdapterRulesError.payloadTooLarge
        }

        let decoder = QuotaSnapshot.makeJSONDecoder()
        let decoded = try decoder.decode(WebAdapterRules.self, from: data)

        // Distinguish host allowlist violations explicitly for clearer diagnostics and tests.
        let geminiHostsOK = decoded.gemini.candidateURLs.allSatisfy {
            WebServiceAdapterRule.isAllowedCandidateURL($0, allowedHosts: WebAdapterServiceKind.gemini.allowedHosts)
        }
        let agyHostsOK = decoded.antigravity.candidateURLs.allSatisfy {
            WebServiceAdapterRule.isAllowedCandidateURL($0, allowedHosts: WebAdapterServiceKind.antigravity.allowedHosts)
        }
        guard geminiHostsOK && agyHostsOK else {
            throw WebAdapterRulesError.disallowedCandidateHost
        }

        guard decoded.isValid else {
            throw WebAdapterRulesError.invalidRulesPayload
        }

        return try persistAndActivate(
            rules: decoded,
            lastUpdatedAt: now,
            checkedAt: now,
            remoteURLString: remoteURLString,
            etag: etag
        )
    }

    /// Fetches updated rules from the configured remote HTTPS endpoint if TTL expired (or `force == true`).
    /// Uses ETag (`If-None-Match`) when available and silently retains cached or built-in rules on failure.
    @discardableResult
    public func refreshFromRemoteIfNeeded(now: Date = Date(), force: Bool = false) async -> WebAdapterRulesStatus {
        guard let remoteURL = remoteURLProvider(),
              remoteURL.scheme?.lowercased() == "https" else {
            return status
        }

        let snapshot = lock.withLock { (activeStatus, lastFailureAt) }
        if !force {
            if let checkedAt = snapshot.0.lastCheckedAt,
               now.timeIntervalSince(checkedAt) < Self.cacheTTL,
               snapshot.0.source == .remoteCached {
                return snapshot.0
            }
            if let failedAt = snapshot.1,
               now.timeIntervalSince(failedAt) < Self.failureRetryCooldown {
                return snapshot.0
            }
        }

        do {
            var request = URLRequest(url: remoteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("GQuota/1.0", forHTTPHeaderField: "User-Agent")
            if let etag = snapshot.0.etag, !etag.isEmpty, snapshot.0.remoteURLString == remoteURL.absoluteString {
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            }

            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                recordCheckTimestamp(now, failed: true)
                return status
            }

            if http.statusCode == 304 {
                recordCheckTimestamp(now, failed: false)
                return status
            }

            guard (200...299).contains(http.statusCode) else {
                recordCheckTimestamp(now, failed: true)
                return status
            }

            let responseETag = http.value(forHTTPHeaderField: "ETag")
            return try applyRulesData(
                data,
                remoteURLString: remoteURL.absoluteString,
                etag: responseETag,
                now: now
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
        let fallback = WebAdapterRules.builtInDefault
        lock.withLock {
            activeRules = fallback
            lastFailureAt = nil
            activeStatus = WebAdapterRulesStatus(
                schemaVersion: fallback.schemaVersion,
                version: fallback.versionLabel,
                source: .builtIn,
                lastUpdatedAt: nil,
                lastCheckedAt: nil,
                remoteURLString: nil,
                etag: nil
            )
        }
    }

    // MARK: - Last-Known-Good Route Caching

    public func cachedRoute(for service: WebAdapterServiceKind) -> WebAdapterCachedRoute? {
        let key = Self.cachedRouteKeyPrefix + service.rawValue
        guard let data = userDefaults.data(forKey: key),
              let route = try? QuotaSnapshot.makeJSONDecoder().decode(WebAdapterCachedRoute.self, from: data) else {
            return nil
        }
        if let url = route.url,
           !WebServiceAdapterRule.isAllowedCandidateURL(url, allowedHosts: service.allowedHosts) {
            return WebAdapterCachedRoute(url: nil, tabKeyword: route.tabKeyword, updatedAt: route.updatedAt)
        }
        return route
    }

    /// Persists the last successful URL (if allowlisted HTTPS) and/or sidebar tab keyword for a service.
    public func recordSuccessfulRoute(
        for service: WebAdapterServiceKind,
        url: URL? = nil,
        tabKeyword: String? = nil,
        now: Date = Date()
    ) {
        let sanitizedURL: String? = {
            guard let raw = url?.absoluteString,
                  WebServiceAdapterRule.isAllowedCandidateURL(raw, allowedHosts: service.allowedHosts) else {
                return cachedRoute(for: service)?.url
            }
            return raw
        }()

        let sanitizedTab: String? = {
            guard let raw = tabKeyword?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !raw.isEmpty,
                  raw.count <= WebAdapterRules.maxKeywordLength else {
                return nil
            }
            return raw
        }()

        guard sanitizedURL != nil || sanitizedTab != nil else { return }
        let route = WebAdapterCachedRoute(
            url: sanitizedURL,
            tabKeyword: sanitizedTab ?? cachedRoute(for: service)?.tabKeyword,
            updatedAt: now
        )
        if let encoded = try? QuotaSnapshot.makeJSONEncoder().encode(route) {
            userDefaults.set(encoded, forKey: Self.cachedRouteKeyPrefix + service.rawValue)
        }
    }

    public func clearCachedRoute(for service: WebAdapterServiceKind) {
        userDefaults.removeObject(forKey: Self.cachedRouteKeyPrefix + service.rawValue)
    }

    /// Returns candidate URLs with the cached last-known-good URL promoted to the front.
    public func prioritizedCandidateURLs(for service: WebAdapterServiceKind) -> [URL] {
        let defaults = currentRules.rule(for: service).validatedCandidateURLs(for: service)
        var ordered: [URL] = []
        if let cachedURLString = cachedRoute(for: service)?.url,
           WebServiceAdapterRule.isAllowedCandidateURL(cachedURLString, allowedHosts: service.allowedHosts),
           let cachedURL = URL(string: cachedURLString) {
            ordered.append(cachedURL)
        }
        for url in defaults where !ordered.contains(url) {
            ordered.append(url)
        }
        return ordered
    }

    /// Returns sidebar tab keywords with the cached successful tab promoted to the front.
    public func prioritizedNavigationTabKeywords(for service: WebAdapterServiceKind) -> [String] {
        let ruleKeywords = currentRules.rule(for: service).navigationTabKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        var ordered: [String] = []
        if let cachedTab = cachedRoute(for: service)?.tabKeyword?.lowercased(), !cachedTab.isEmpty {
            ordered.append(cachedTab)
        }
        for kw in ruleKeywords where !ordered.contains(kw) {
            ordered.append(kw)
        }
        return ordered
    }

    // MARK: - Persistence

    private func persistAndActivate(
        rules: WebAdapterRules,
        lastUpdatedAt: Date,
        checkedAt: Date,
        remoteURLString: String?,
        etag: String?
    ) throws -> WebAdapterRulesStatus {
        let envelope = WebAdapterRulesPersistedEnvelope(
            rules: rules,
            lastUpdatedAt: lastUpdatedAt,
            lastCheckedAt: checkedAt,
            remoteURLString: remoteURLString,
            etag: etag
        )
        if let cacheFileURL {
            let parent = cacheFileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            let encoded = try QuotaSnapshot.makeJSONEncoder().encode(envelope)
            try encoded.write(to: cacheFileURL, options: .atomic)
        }

        let nextStatus = WebAdapterRulesStatus(
            schemaVersion: rules.schemaVersion,
            version: rules.versionLabel,
            source: .remoteCached,
            lastUpdatedAt: lastUpdatedAt,
            lastCheckedAt: checkedAt,
            remoteURLString: remoteURLString,
            etag: etag
        )
        lock.withLock {
            activeRules = rules
            activeStatus = nextStatus
            lastFailureAt = nil
        }
        return nextStatus
    }

    private func recordCheckTimestamp(_ now: Date, failed: Bool) {
        lock.withLock {
            if failed { lastFailureAt = now }
            activeStatus = WebAdapterRulesStatus(
                schemaVersion: activeStatus.schemaVersion,
                version: activeStatus.version,
                source: activeStatus.source,
                lastUpdatedAt: activeStatus.lastUpdatedAt,
                lastCheckedAt: now,
                remoteURLString: activeStatus.remoteURLString,
                etag: activeStatus.etag
            )
        }
    }

    private func loadPersistedCacheIfValid() {
        guard let cacheFileURL,
              FileManager.default.fileExists(atPath: cacheFileURL.path),
              let data = try? Data(contentsOf: cacheFileURL),
              !data.isEmpty,
              data.count <= Self.maxPayloadBytes,
              let envelope = try? QuotaSnapshot.makeJSONDecoder().decode(WebAdapterRulesPersistedEnvelope.self, from: data),
              envelope.rules.isValid else {
            return
        }
        lock.withLock {
            activeRules = envelope.rules
            activeStatus = WebAdapterRulesStatus(
                schemaVersion: envelope.rules.schemaVersion,
                version: envelope.rules.versionLabel,
                source: .remoteCached,
                lastUpdatedAt: envelope.lastUpdatedAt,
                lastCheckedAt: envelope.lastCheckedAt,
                remoteURLString: envelope.remoteURLString,
                etag: envelope.etag
            )
        }
    }

    private static func defaultRemoteURL() -> URL? {
        if let raw = UserDefaults.standard.string(forKey: remoteURLUserDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let url = URL(string: raw),
           url.scheme?.lowercased() == "https" {
            return url
        }
        if let raw = Bundle.main.object(forInfoDictionaryKey: "GQuotaWebAdapterRulesURL") as? String {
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
