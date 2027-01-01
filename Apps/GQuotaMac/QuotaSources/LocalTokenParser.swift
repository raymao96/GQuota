import Foundation
import CoreServices
import GQuotaCore

/// Read-only watcher (`FSEvents`) and parser for local official token usage archives (`~/.gemini/antigravity/`).
/// Extracts token statistics and local session titles/summaries strictly for local UI display.
public final class LocalTokenParser: @unchecked Sendable {
    public static let bookmarkDefaultsKey = "GQuota.AntigravityDirectoryBookmark"

    private var eventStream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "io.github.gquota.fsevents", qos: .utility)
    private var debounceWorkItem: DispatchWorkItem?
    private let lock = NSLock()
    private var securityScopedURL: URL?
    private var didStartSecurityScope = false
    private let incrementalScanner = LocalArchiveIncrementalScanner()

    public init() {}

    deinit {
        stopWatching()
        lock.withLock {
            if didStartSecurityScope {
                securityScopedURL?.stopAccessingSecurityScopedResource()
            }
            securityScopedURL = nil
            didStartSecurityScope = false
        }
    }

    private static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    /// Returns the user's real home directory path (via POSIX `getpwuid`) rather than the App Sandbox container.
    public static var realUserHomeDirectoryURL: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// True when the user has already saved a Security-Scoped Bookmark for `~/.gemini/antigravity`.
    public var hasAuthorizedBookmark: Bool {
        UserDefaults.standard.data(forKey: Self.bookmarkDefaultsKey) != nil
    }

    /// Resolves only the user-authorized Security-Scoped Bookmark directory (returns `nil` when not authorized,
    /// avoiding unprompted disk probes outside the App Sandbox container on startup).
    public func resolveAuthorizedDirectoryURL() -> URL? {
        guard let bookmarkData = UserDefaults.standard.data(forKey: Self.bookmarkDefaultsKey) else {
            return nil
        }
        if let existing = lock.withLock({ securityScopedURL }) {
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
                securityScopedURL?.stopAccessingSecurityScopedResource()
            }
            securityScopedURL = url
            didStartSecurityScope = startedScope
        }
        return url
    }

    /// Resolves the authorized directory URL (Security-Scoped Bookmark first, falling back to `~/.gemini/antigravity`).
    public func resolveDirectoryURL() -> URL {
        if let authorized = resolveAuthorizedDirectoryURL() {
            return authorized
        }
        return Self.realUserHomeDirectoryURL
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("antigravity", isDirectory: true)
    }

    /// Persists a user-selected bookmark for `~/.gemini/antigravity` (using security scope when sandboxed).
    public func saveAuthorizedDirectoryBookmark(for url: URL) throws {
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
        UserDefaults.standard.set(data, forKey: Self.bookmarkDefaultsKey)
        lock.withLock {
            if didStartSecurityScope {
                securityScopedURL?.stopAccessingSecurityScopedResource()
            }
            securityScopedURL = nil
            didStartSecurityScope = false
        }
    }

    /// Reads local token totals (`todayTokens` and `weekTokens`) strictly read-only.
    public func readBreakdown(from directoryURL: URL? = nil, referenceDate: Date = Date()) -> LocalTokenArchiveParser.SourceBreakdown? {
        let dir = directoryURL ?? resolveDirectoryURL()
        let v2URL = dir.appendingPathComponent("token_usage_archive_v2.json")
        let v1URL = dir.appendingPathComponent("token_usage_archive_v1.json")

        for candidate in [v2URL, v1URL] {
            if let data = try? Data(contentsOf: candidate),
               let parsed = LocalTokenArchiveParser.parse(data: data, referenceDate: referenceDate) {
                return parsed
            }
        }
        return nil
    }

    /// Incrementally scans `pricing_ledger_v1.json`, `token_usage_archive_v2.json`, and session archives
    /// strictly read-only, using modification-time caching unless `forceRescan` is true.
    public func scanArchive(
        from directoryURL: URL? = nil,
        referenceDate: Date = Date(),
        forceRescan: Bool = false
    ) -> LocalTokenArchiveParser.ScanResult {
        let dir = directoryURL ?? resolveDirectoryURL()
        return incrementalScanner.scan(
            directoryURL: dir,
            referenceDate: referenceDate,
            forceRescan: forceRescan
        )
    }

    public var currentSyncStatus: LocalArchiveSyncStatus {
        incrementalScanner.currentSyncStatus()
    }

    public func clearCache() {
        incrementalScanner.clearCache()
    }

    /// Starts an `FSEvents` stream monitoring the local directory with 1.5s debounce.
    public func startWatching(directoryURL: URL? = nil, onChange: @escaping @Sendable () -> Void) {
        stopWatching()
        let dir = directoryURL ?? resolveDirectoryURL()
        guard FileManager.default.fileExists(atPath: dir.path) else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        self.onChangeHandler = onChange

        let paths = [dir.path] as CFArray
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, info, _, _, _, _ in
                guard let info else { return }
                let parser = Unmanaged<LocalTokenParser>.fromOpaque(info).takeUnretainedValue()
                parser.scheduleDebouncedCallback()
            },
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.0,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.eventStream = stream
    }

    public func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        if let stream = eventStream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            eventStream = nil
        }
    }

    private var onChangeHandler: (@Sendable () -> Void)?

    private func scheduleDebouncedCallback() {
        debounceWorkItem?.cancel()
        let handler = onChangeHandler
        let work = DispatchWorkItem {
            handler?()
        }
        debounceWorkItem = work
        queue.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}
