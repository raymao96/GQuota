import Foundation

/// Parsed summary of local Antigravity quota state from `~/.gemini/antigravity/token_usage_archive_v2.json`
/// or an explicit Antigravity 5H/Weekly quota JSON snapshot.
public enum AntigravityParseResult: Equatable, Sendable {
    /// Full 5H & Weekly windows with explicit reset timestamps were present in the payload.
    case fullQuota(fiveHour: QuotaWindow, weekly: QuotaWindow, syncedAt: Date, tierLabel: String?)
    case parseError(reason: String)
}

/// Pure V1 parser for local Antigravity archive (`token_usage_archive_v2.json`) and optional explicit quota JSON.
public enum AntigravityArchiveParser {
    public static let creditsOnlyErrorReason =
        "Local Antigravity archive contains monthly credits only without 5H/Weekly quota or reset times."

    private struct ExplicitQuotaPayload: Decodable {
        let fiveHourRemainingRatio: Double?
        let weeklyRemainingRatio: Double?
        let fiveHourResetAt: Date?
        let weeklyResetAt: Date?
        let updatedAt: Date?
        let tierLabel: String?
    }

    private struct LocalArchiveV2: Decodable {
        struct PlanStatus: Decodable {
            struct Credits: Decodable {
                let available: Double?
                let monthly: Double?
            }
            let tierKey: String?
            let planName: String?
            let promptCredits: Credits?
            let flowCredits: Credits?
        }

        let updatedAt: String?
        let planStatus: PlanStatus?
    }

    public static func parse(data: Data, now: Date = Date()) -> AntigravityParseResult {
        guard !data.isEmpty else {
            return .parseError(reason: "Empty Antigravity payload")
        }

        let isoDecoder = QuotaSnapshot.makeJSONDecoder()
        if let explicit = try? isoDecoder.decode(ExplicitQuotaPayload.self, from: data),
           let fh = explicit.fiveHourRemainingRatio,
           let wk = explicit.weeklyRemainingRatio,
           let fhReset = explicit.fiveHourResetAt,
           let wkReset = explicit.weeklyResetAt {
            let syncDate = explicit.updatedAt ?? now
            return .fullQuota(
                fiveHour: QuotaWindow(remainingRatio: fh, resetAt: fhReset, windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: wk, resetAt: wkReset, windowDuration: QuotaWindow.weeklyDuration),
                syncedAt: syncDate,
                tierLabel: explicit.tierLabel
            )
        }

        guard let archive = try? JSONDecoder().decode(LocalArchiveV2.self, from: data),
              let planStatus = archive.planStatus else {
            return .parseError(reason: "Unrecognized Antigravity archive format")
        }

        if planStatus.promptCredits != nil || planStatus.flowCredits != nil {
            return .parseError(reason: creditsOnlyErrorReason)
        }

        return .parseError(reason: "Missing 5H/Weekly quota in Antigravity archive")
    }

    static func parseFlexibleTimestamp(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) { return d }

        let localFormatter = DateFormatter()
        localFormatter.locale = Locale(identifier: "en_US_POSIX")
        localFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return localFormatter.date(from: raw)
    }
}
