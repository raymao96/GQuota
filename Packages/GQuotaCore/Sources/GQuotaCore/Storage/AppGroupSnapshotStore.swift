import Foundation

/// Persists and reads pure numeric `QuotaSnapshotBundle` (`snapshot.json`) in the App Group shared container
/// with automatic fallback to Application Support during unsigned local development or CLI tests.
public final class AppGroupSnapshotStore: Sendable {
    public static let defaultAppGroupID = "group.io.github.gquota.shared"
    public static let snapshotFileName = "snapshot.json"

    public let appGroupID: String
    private let overrideDirectoryURL: URL?

    public init(
        appGroupID: String = AppGroupSnapshotStore.resolvedAppGroupID(),
        overrideDirectoryURL: URL? = nil
    ) {
        self.appGroupID = appGroupID
        self.overrideDirectoryURL = overrideDirectoryURL
    }

    public static func resolvedAppGroupID(bundle: Bundle = .main) -> String {
        if let raw = bundle.object(forInfoDictionaryKey: "GQuotaAppGroupIdentifier") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.contains("$(") {
                return trimmed
            }
        }
        return defaultAppGroupID
    }

    /// Resolves the storage directory (override -> App Group container -> Application Support fallback).
    public func storageDirectoryURL() throws -> URL {
        if let overrideDirectoryURL {
            return overrideDirectoryURL
        }

        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return containerURL
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("GQuota", isDirectory: true)
    }

    public func snapshotFileURL() throws -> URL {
        try storageDirectoryURL().appendingPathComponent(Self.snapshotFileName, isDirectory: false)
    }

    public func save(_ bundle: QuotaSnapshotBundle) throws {
        let dir = try storageDirectoryURL()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent(Self.snapshotFileName, isDirectory: false)
        let data = try QuotaSnapshot.makeJSONEncoder().encode(bundle)
        try data.write(to: fileURL, options: .atomic)
    }

    public func load() throws -> QuotaSnapshotBundle? {
        let fileURL = try snapshotFileURL()
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: fileURL)
        return try QuotaSnapshot.makeJSONDecoder().decode(QuotaSnapshotBundle.self, from: data)
    }

    public func clear() throws {
        let fileURL = try snapshotFileURL()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
