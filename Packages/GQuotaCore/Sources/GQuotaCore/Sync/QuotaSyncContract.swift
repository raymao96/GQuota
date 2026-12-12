import Foundation

/// Versioned sync payload contract shared across App Group, LAN export, and future CloudKit (M2).
/// Strictly carries numeric quota values only — never cookies, tokens, or prompts.
public struct QuotaSyncPayload: Codable, Equatable, Sendable {
    public static let contractVersion = 1

    public let contractVersion: Int
    public let exportedAt: Date
    public let sourceDevice: String
    public let snapshots: [QuotaSnapshot]

    public init(
        contractVersion: Int = QuotaSyncPayload.contractVersion,
        exportedAt: Date = Date(),
        sourceDevice: String,
        snapshots: [QuotaSnapshot]
    ) {
        self.contractVersion = contractVersion
        self.exportedAt = exportedAt
        self.sourceDevice = sourceDevice
        self.snapshots = snapshots
    }

    public func encodeJSON() throws -> Data {
        try QuotaSnapshot.makeJSONEncoder().encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> QuotaSyncPayload {
        try QuotaSnapshot.makeJSONDecoder().decode(QuotaSyncPayload.self, from: data)
    }
}
