import Foundation

/// Schema versioned cloud sync archive written to `gquota-sync.json` inside a user-selected folder
/// (e.g., iCloud Drive, Google Drive, Dropbox, OneDrive). Contains numeric usage/quota statistics only—
/// never credentials, cookies, emails, conversation content, or absolute `/Users/...` paths.
public struct CloudSyncPayload: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let updatedAt: Date
    public let resetEvents: [QuotaResetEvent]
    public let quotaSamples: [QuotaHistorySample]
    public let sessions: [SessionTokenRecord]
    public let archiveDailyFallback: [DailyUsageBucket]

    public init(
        schemaVersion: Int = CloudSyncPayload.currentSchemaVersion,
        updatedAt: Date = Date(),
        resetEvents: [QuotaResetEvent] = [],
        quotaSamples: [QuotaHistorySample] = [],
        sessions: [SessionTokenRecord] = [],
        archiveDailyFallback: [DailyUsageBucket] = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.resetEvents = resetEvents
        self.quotaSamples = quotaSamples
        self.sessions = sessions
        self.archiveDailyFallback = archiveDailyFallback
    }
}

/// Manages optional bidirectional synchronization of usage & reset history through a user-selected
/// local folder (such as iCloud Drive or Google Drive) using Security-Scoped Bookmarks and `NSFileCoordinator`.
public final class CloudFolderSyncManager: @unchecked Sendable {
    public enum CloudSyncProvider: String, CaseIterable, Sendable {
        case iCloudDrive
        case googleDrive
        case custom
    }

    public static let syncFileName = "gquota-sync.json"
    public static let bookmarkDefaultsKey = "GQuota.CloudSyncFolderBookmark"
    public static let lastSyncDateDefaultsKey = "GQuota.CloudSyncLastSyncedAt"
    public static let minimumAutoSyncInterval: TimeInterval = 60

    private let userDefaults: UserDefaults
    private let lock = NSLock()
    private var activeSecurityScopedURL: URL?
    private var didStartSecurityScope = false
    private var lastAutoSyncAt: Date?

    private static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    deinit {
        stopAccessingCurrentFolder()
    }

    // MARK: - Folder Bookmark & Display Helpers

    public var isEnabled: Bool {
        userDefaults.data(forKey: Self.bookmarkDefaultsKey) != nil
    }

    public var lastSyncedAt: Date? {
        userDefaults.object(forKey: Self.lastSyncDateDefaultsKey) as? Date
    }

    /// Saves a bookmark for the user-selected cloud sync folder (using security scope when sandboxed).
    public func saveFolderBookmark(for url: URL) throws {
        let data: Data
        if Self.isSandboxed {
            data = try url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } else {
            data = try url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
        userDefaults.set(data, forKey: Self.bookmarkDefaultsKey)
        lock.withLock {
            if didStartSecurityScope {
                activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
            }
            activeSecurityScopedURL = nil
            didStartSecurityScope = false
            lastAutoSyncAt = nil
        }
    }

    /// Clears the saved folder bookmark and stops security-scoped access without deleting any files.
    public func disableSync() {
        userDefaults.removeObject(forKey: Self.bookmarkDefaultsKey)
        userDefaults.removeObject(forKey: Self.lastSyncDateDefaultsKey)
        lock.withLock {
            if didStartSecurityScope {
                activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
            }
            activeSecurityScopedURL = nil
            didStartSecurityScope = false
            lastAutoSyncAt = nil
        }
    }

    /// Resolves the saved bookmark URL and starts security-scoped access when sandboxed.
    public func resolveAuthorizedFolderURL() -> URL? {
        guard let bookmarkData = userDefaults.data(forKey: Self.bookmarkDefaultsKey) else {
            return nil
        }
        if let existing = lock.withLock({ activeSecurityScopedURL }) {
            return existing
        }
        var isStale = false
        let resolvedURL: URL?
        let startedScope: Bool

        if Self.isSandboxed {
            if let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ), url.startAccessingSecurityScopedResource() {
                resolvedURL = url
                startedScope = true
            } else {
                resolvedURL = nil
                startedScope = false
            }
        } else if let url = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            resolvedURL = url
            startedScope = false
        } else if let url = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            startedScope = url.startAccessingSecurityScopedResource()
            resolvedURL = url
        } else {
            resolvedURL = nil
            startedScope = false
        }

        guard let url = resolvedURL else {
            return nil
        }
        lock.withLock {
            if didStartSecurityScope {
                activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
            }
            activeSecurityScopedURL = url
            didStartSecurityScope = startedScope
        }
        return url
    }

    public var friendlyFolderPath: String? {
        guard let url = resolveAuthorizedFolderURL() else { return nil }
        return Self.formatFriendlyPath(for: url.path)
    }

    /// Returns the preferred initial directory for `NSOpenPanel` and whether the target cloud
    /// storage directory was detected locally.
    public static func defaultPickerDirectoryURL(
        for provider: CloudSyncProvider,
        homeDirectoryURL: URL
    ) -> (url: URL, detected: Bool) {
        let fm = FileManager.default

        func isDirectory(_ url: URL) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }

        func preferGQuotaSubdirectory(in rootURL: URL) -> URL {
            let gquotaURL = rootURL.appendingPathComponent("GQuota", isDirectory: true)
            return isDirectory(gquotaURL) ? gquotaURL : rootURL
        }

        let cloudStorageURL = homeDirectoryURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("CloudStorage", isDirectory: true)

        switch provider {
        case .iCloudDrive:
            let iCloudDocsURL = homeDirectoryURL
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Mobile Documents", isDirectory: true)
                .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
            if isDirectory(iCloudDocsURL) {
                return (preferGQuotaSubdirectory(in: iCloudDocsURL), true)
            }
            return (homeDirectoryURL, false)

        case .googleDrive:
            if isDirectory(cloudStorageURL),
               let entries = try? fm.contentsOfDirectory(
                   at: cloudStorageURL,
                   includingPropertiesForKeys: [.isDirectoryKey],
                   options: [.skipsHiddenFiles]
               ) {
                let matchingDirs = entries
                    .filter { url in
                        let name = url.lastPathComponent
                        return (name == "GoogleDrive" || name.hasPrefix("GoogleDrive-")) && isDirectory(url)
                    }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                if let driveRoot = matchingDirs.first {
                    let myDriveEnglish = driveRoot.appendingPathComponent("My Drive", isDirectory: true)
                    let myDriveChinese = driveRoot.appendingPathComponent("我的雲端硬碟", isDirectory: true)
                    let baseURL: URL
                    if isDirectory(myDriveEnglish) {
                        baseURL = myDriveEnglish
                    } else if isDirectory(myDriveChinese) {
                        baseURL = myDriveChinese
                    } else {
                        baseURL = driveRoot
                    }
                    return (preferGQuotaSubdirectory(in: baseURL), true)
                }
            }

            let legacyGoogleDriveURL = homeDirectoryURL.appendingPathComponent("Google Drive", isDirectory: true)
            if isDirectory(legacyGoogleDriveURL) {
                return (preferGQuotaSubdirectory(in: legacyGoogleDriveURL), true)
            }

            let fallbackURL = isDirectory(cloudStorageURL) ? cloudStorageURL : homeDirectoryURL
            return (fallbackURL, false)

        case .custom:
            let targetURL = isDirectory(cloudStorageURL) ? cloudStorageURL : homeDirectoryURL
            return (targetURL, true)
        }
    }

    /// Returns the preferred initial directory for `NSOpenPanel`: iCloud Drive if available,
    /// otherwise falling back to the provided `homeDirectoryURL`.
    public static func defaultPickerDirectoryURL(homeDirectoryURL: URL) -> URL {
        defaultPickerDirectoryURL(for: .iCloudDrive, homeDirectoryURL: homeDirectoryURL).url
    }

    /// Formats cloud storage paths into friendly labels such as `iCloud Drive / GQuota` or `Google Drive / GQuota`.
    public static func formatFriendlyPath(for rawPath: String) -> String {
        let normalized = rawPath.replacingOccurrences(of: "\\", with: "/")
        let iCloudMarker = "/Mobile Documents/com~apple~CloudDocs"
        if let range = normalized.range(of: iCloudMarker) {
            let tail = normalized[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return tail.isEmpty ? "iCloud Drive" : "iCloud Drive / \(tail)"
        }

        let cloudStorageMarker = "/Library/CloudStorage/"
        if let range = normalized.range(of: cloudStorageMarker) {
            let remainder = String(normalized[range.upperBound...])
            let components = remainder.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            if let root = components.first {
                let tail = components.dropFirst().joined(separator: "/")
                let provider: String
                if root.hasPrefix("GoogleDrive-") || root == "GoogleDrive" {
                    provider = "Google Drive"
                } else if root.hasPrefix("OneDrive-") || root == "OneDrive" {
                    provider = "OneDrive"
                } else if root.hasPrefix("Dropbox") {
                    provider = "Dropbox"
                } else {
                    provider = root
                }
                return tail.isEmpty ? provider : "\(provider) / \(tail)"
            }
        }

        if let range = normalized.range(of: "/Dropbox") {
            let tail = normalized[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return tail.isEmpty ? "Dropbox" : "Dropbox / \(tail)"
        }

        let parts = normalized.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.count >= 2 {
            return parts.suffix(2).joined(separator: " / ")
        }
        return parts.last ?? normalized
    }

    // MARK: - Bidirectional Sync

    /// Respects `minimumAutoSyncInterval` (60s) unless `force == true`.
    public func shouldRunAutoSync(at now: Date = Date(), force: Bool = false) -> Bool {
        guard isEnabled else { return false }
        if force { return true }
        return lock.withLock {
            guard let last = lastAutoSyncAt else { return true }
            return now.timeIntervalSince(last) >= Self.minimumAutoSyncInterval
        }
    }

    /// Performs a coordinated read-merge-write cycle between `historyStore` and `<folder>/gquota-sync.json`.
    @discardableResult
    public func syncNow(
        historyStore: UsageHistoryStore,
        currentBundle: QuotaSnapshotBundle? = nil,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> Date {
        guard let folderURL = resolveAuthorizedFolderURL() else {
            throw NSError(
                domain: "io.github.gquota.cloudsync",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Sync folder is not accessible."]
            )
        }
        return try sync(
            withFolderURL: folderURL,
            historyStore: historyStore,
            currentBundle: currentBundle,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Performs a coordinated read-merge-write cycle against an explicit folder URL (useful for unit tests).
    @discardableResult
    public func sync(
        withFolderURL folderURL: URL,
        historyStore: UsageHistoryStore,
        currentBundle: QuotaSnapshotBundle? = nil,
        retentionDays: Int = UsageHistoryStore.defaultRetentionDays,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> Date {
        let syncFileURL = folderURL.appendingPathComponent(Self.syncFileName, isDirectory: false)
        let remotePayload = try readPayload(from: syncFileURL)
        let localPayload = historyStore.exportSyncPayload(
            currentBundle: currentBundle,
            referenceDate: referenceDate
        )

        let merged = Self.merge(
            local: localPayload,
            remote: remotePayload,
            currentBundle: currentBundle,
            retentionDays: retentionDays,
            referenceDate: referenceDate,
            calendar: calendar
        )

        try historyStore.applyMergedSyncPayload(merged, referenceDate: referenceDate, calendar: calendar)
        try writePayload(merged, to: syncFileURL)

        userDefaults.set(referenceDate, forKey: Self.lastSyncDateDefaultsKey)
        lock.withLock {
            lastAutoSyncAt = referenceDate
        }
        return referenceDate
    }

    // MARK: - Pure Deduplicating Merge

    public static func merge(
        local: CloudSyncPayload,
        remote: CloudSyncPayload?,
        currentBundle: QuotaSnapshotBundle? = nil,
        retentionDays: Int = UsageHistoryStore.defaultRetentionDays,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> CloudSyncPayload {
        let cutoff = calendar.date(byAdding: .day, value: -max(1, retentionDays), to: referenceDate) ?? referenceDate

        let mergedEvents = mergeResetEvents(
            local: local.resetEvents,
            remote: remote?.resetEvents ?? [],
            cutoff: cutoff,
            currentBundle: currentBundle,
            referenceDate: referenceDate
        )

        let mergedSamples = mergeQuotaSamples(
            local: local.quotaSamples,
            remote: remote?.quotaSamples ?? [],
            cutoff: cutoff
        )

        let mergedSessions = mergeSessions(
            local: local.sessions,
            remote: remote?.sessions ?? [],
            cutoff: cutoff
        ).map(sanitizeSessionForSync)

        let mergedFallback = mergeDailyBuckets(
            local: local.archiveDailyFallback,
            remote: remote?.archiveDailyFallback ?? [],
            cutoff: cutoff
        )

        return CloudSyncPayload(
            schemaVersion: CloudSyncPayload.currentSchemaVersion,
            updatedAt: referenceDate,
            resetEvents: mergedEvents,
            quotaSamples: mergedSamples,
            sessions: mergedSessions,
            archiveDailyFallback: mergedFallback
        )
    }

    private static func mergeResetEvents(
        local: [QuotaResetEvent],
        remote: [QuotaResetEvent],
        cutoff: Date,
        currentBundle: QuotaSnapshotBundle?,
        referenceDate: Date
    ) -> [QuotaResetEvent] {
        var combined: [QuotaResetEvent] = []
        for candidate in (local + remote) where candidate.detectedAt >= cutoff {
            if let existingIndex = combined.firstIndex(where: { existing in
                existing.service == candidate.service
                    && existing.window == candidate.window
                    && abs(existing.detectedAt.timeIntervalSince(candidate.detectedAt)) <= 300
            }) {
                // Preserve any non-nil `expectedResetAt` during deduplication and let
                // bidirectional `reconcileHistoricalWeeklyEvents` decide the final `kind`.
                let existing = combined[existingIndex]
                let mergedExpectedResetAt = existing.expectedResetAt ?? candidate.expectedResetAt
                let preferredKind: QuotaResetEventKind =
                    (existing.kind == .unexpected || candidate.kind == .unexpected) ? .unexpected : .scheduled
                if existing.expectedResetAt != mergedExpectedResetAt || existing.kind != preferredKind {
                    combined[existingIndex] = QuotaResetEvent(
                        id: existing.id,
                        service: existing.service,
                        window: existing.window,
                        detectedAt: existing.detectedAt,
                        previousRemainingRatio: existing.previousRemainingRatio,
                        newRemainingRatio: existing.newRemainingRatio,
                        expectedResetAt: mergedExpectedResetAt,
                        kind: preferredKind
                    )
                }
            } else {
                combined.append(candidate)
            }
        }
        return QuotaResetDetector.reconcileHistoricalWeeklyEvents(
            combined,
            currentBundle: currentBundle,
            referenceDate: referenceDate
        )
    }

    private static func mergeQuotaSamples(
        local: [QuotaHistorySample],
        remote: [QuotaHistorySample],
        cutoff: Date
    ) -> [QuotaHistorySample] {
        let sorted = (local + remote)
            .filter { $0.timestamp >= cutoff }
            .sorted { $0.timestamp < $1.timestamp }

        var deduped: [QuotaHistorySample] = []
        for sample in sorted {
            if let last = deduped.last,
               abs(sample.timestamp.timeIntervalSince(last.timestamp)) <= 5 {
                continue
            }
            deduped.append(sample)
        }
        return deduped
    }

    private static func mergeSessions(
        local: [SessionTokenRecord],
        remote: [SessionTokenRecord],
        cutoff: Date
    ) -> [SessionTokenRecord] {
        var byID: [String: SessionTokenRecord] = [:]
        for session in (local + remote) where session.endedAt >= cutoff {
            if let existing = byID[session.sessionId] {
                if session.totalTokens > existing.totalTokens
                    || (session.totalTokens == existing.totalTokens && session.endedAt > existing.endedAt) {
                    byID[session.sessionId] = session
                }
            } else {
                byID[session.sessionId] = session
            }
        }
        return byID.values.sorted { $0.endedAt > $1.endedAt }
    }

    private static func mergeDailyBuckets(
        local: [DailyUsageBucket],
        remote: [DailyUsageBucket],
        cutoff: Date
    ) -> [DailyUsageBucket] {
        var byKey: [String: DailyUsageBucket] = [:]
        for bucket in (local + remote) where bucket.date >= cutoff {
            if let existing = byKey[bucket.dateKey] {
                if bucket.totalTokens >= existing.totalTokens {
                    byKey[bucket.dateKey] = bucket
                }
            } else {
                byKey[bucket.dateKey] = bucket
            }
        }
        return byKey.values.sorted { $0.date < $1.date }
    }

    /// Strips any conversation text or `/Users/...` path segments before writing to the cloud folder.
    public static func sanitizeSessionForSync(_ session: SessionTokenRecord) -> SessionTokenRecord {
        let safeProjectName: String
        if session.projectName.contains("/Users/") || session.projectName.hasPrefix("/") {
            let last = URL(fileURLWithPath: session.projectName).lastPathComponent
            safeProjectName = last.isEmpty ? SessionTokenRecord.outsideOfProjectName : last
        } else {
            safeProjectName = session.projectName
        }

        return SessionTokenRecord(
            sessionId: session.sessionId,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            projectName: safeProjectName,
            modelName: session.modelName,
            source: session.source,
            clientSource: session.clientSource,
            callCount: session.callCount,
            inputTokens: session.inputTokens,
            outputTokens: session.outputTokens,
            thinkingTokens: session.thinkingTokens,
            cacheReadTokens: session.cacheReadTokens,
            cacheWriteTokens: session.cacheWriteTokens,
            totalTokens: session.totalTokens,
            estimatedCostUSD: session.estimatedCostUSD,
            isPriced: session.isPriced,
            unpricedTokens: session.unpricedTokens,
            calls: session.calls,
            sessionTitle: nil,
            sessionSummary: nil,
            contentHighlights: []
        )
    }

    // MARK: - Coordinated File I/O

    private func readPayload(from fileURL: URL) throws -> CloudSyncPayload? {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinatorError: NSError?
        var decoded: CloudSyncPayload?
        var readError: Error?

        coordinator.coordinate(readingItemAt: fileURL, options: [], error: &coordinatorError) { url in
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            do {
                let data = try Data(contentsOf: url)
                guard !data.isEmpty else { return }
                decoded = try QuotaSnapshot.makeJSONDecoder().decode(CloudSyncPayload.self, from: data)
            } catch {
                readError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let readError { throw readError }
        return decoded
    }

    private func writePayload(_ payload: CloudSyncPayload, to fileURL: URL) throws {
        let encoder = QuotaSnapshot.makeJSONEncoder()
        let data = try encoder.encode(payload)

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinatorError: NSError?
        var writeError: Error?

        coordinator.coordinate(writingItemAt: fileURL, options: [.forReplacing], error: &coordinatorError) { url in
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                writeError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let writeError { throw writeError }
    }

    private func stopAccessingCurrentFolder() {
        lock.withLock {
            if didStartSecurityScope {
                activeSecurityScopedURL?.stopAccessingSecurityScopedResource()
            }
            activeSecurityScopedURL = nil
            didStartSecurityScope = false
        }
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
