import Foundation
import CoreServices
import GQuotaCore

/// Read-only watcher (`FSEvents`) and parser for local official token usage archives (`~/.gemini/antigravity/`).
/// Extracts numeric token totals and dates only — strictly never reads or stores prompt content.
public final class LocalTokenParser: @unchecked Sendable {
    public static let bookmarkDefaultsKey = "GQuota.AntigravityDirectoryBookmark"

    private var eventStream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "io.github.gquota.fsevents", qos: .utility)
    private var debounceWorkItem: DispatchWorkItem?
    private var securityScopedURL: URL?

    public init() {}

    deinit {
        stopWatching()
        securityScopedURL?.stopAccessingSecurityScopedResource()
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

    /// Resolves the authorized directory URL (Security-Scoped Bookmark first, falling back to `~/.gemini/antigravity`).
    public func resolveDirectoryURL() -> URL {
        if let bookmarkData = UserDefaults.standard.data(forKey: Self.bookmarkDefaultsKey) {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                if url.startAccessingSecurityScopedResource() {
                    securityScopedURL?.stopAccessingSecurityScopedResource()
                    securityScopedURL = url
                    return url
                }
            }
        }
        return Self.realUserHomeDirectoryURL
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("antigravity", isDirectory: true)
    }

    /// Persists a user-selected Security-Scoped Bookmark for `~/.gemini/antigravity` under App Sandbox.
    public func saveAuthorizedDirectoryBookmark(for url: URL) throws {
        let data = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(data, forKey: Self.bookmarkDefaultsKey)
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
