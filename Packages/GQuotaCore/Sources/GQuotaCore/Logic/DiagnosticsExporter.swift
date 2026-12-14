import Foundation

/// Exports strictly redacted diagnostic bundles and anonymized usage statistics (JSON / CSV).
/// Never includes cookies, auth tokens, emails, prompt transcripts, or real user home directory paths.
public enum DiagnosticsExporter {
    public struct DiagnosticsContext: Sendable {
        public let appVersion: String
        public let appBuild: String
        public let macOSVersion: String
        public let architecture: String
        public let bundle: QuotaSnapshotBundle
        public let syncStatus: LocalArchiveSyncStatus
        public let recentResetEvents: [QuotaResetEvent]
        public let geminiInterceptSummary: String
        public let geminiRedactedStructure: String
        public let agyInterceptSummary: String
        public let agyHTTPStatus: String
        public let agyRedactedStructure: String
        public let connectRPCSummary: String
        public let tierRedactedStructure: String
        public let localArchivePresent: Bool
        public let homeDirectoryPath: String

        public init(
            appVersion: String,
            appBuild: String,
            macOSVersion: String = ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: String = DiagnosticsExporter.currentArchitecture,
            bundle: QuotaSnapshotBundle,
            syncStatus: LocalArchiveSyncStatus,
            recentResetEvents: [QuotaResetEvent] = [],
            geminiInterceptSummary: String = "<none>",
            geminiRedactedStructure: String = "<none>",
            agyInterceptSummary: String = "<none>",
            agyHTTPStatus: String = "<none>",
            agyRedactedStructure: String = "<none>",
            connectRPCSummary: String = "<none>",
            tierRedactedStructure: String = "<none>",
            localArchivePresent: Bool = false,
            homeDirectoryPath: String = NSHomeDirectory()
        ) {
            self.appVersion = appVersion
            self.appBuild = appBuild
            self.macOSVersion = macOSVersion
            self.architecture = architecture
            self.bundle = bundle
            self.syncStatus = syncStatus
            self.recentResetEvents = recentResetEvents
            self.geminiInterceptSummary = geminiInterceptSummary
            self.geminiRedactedStructure = geminiRedactedStructure
            self.agyInterceptSummary = agyInterceptSummary
            self.agyHTTPStatus = agyHTTPStatus
            self.agyRedactedStructure = agyRedactedStructure
            self.connectRPCSummary = connectRPCSummary
            self.tierRedactedStructure = tierRedactedStructure
            self.localArchivePresent = localArchivePresent
            self.homeDirectoryPath = homeDirectoryPath
        }
    }

    public static var currentArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public struct RedactedDiagnosticsBundle: Codable, Sendable {
        public let schemaVersion: Int
        public let generatedAt: Date
        public let appVersion: String
        public let appBuild: String
        public let macOSVersion: String
        public let architecture: String
        public let pricingTableVersion: String
        public let googleWebSessionSignedIn: Bool
        public let subscriptionPlan: String
        public let subscriptionPlanSource: String
        public let detectedSubscriptionPlan: String?
        public let tierRedactedStructure: String
        public let connectRPCSummary: String
        public let gemini: PoolDiagnosticState
        public let antigravity: PoolDiagnosticState
        public let localParsingStats: LocalArchiveSyncStatus
        public let localArchivePresent: Bool
        public let recentResetEvents: [QuotaResetEvent]

        public struct PoolDiagnosticState: Codable, Sendable {
            public let signedIn: Bool
            public let dataSource: String
            public let fiveHourRemainingRatio: Double
            public let weeklyRemainingRatio: Double
            public let syncedAt: Date
            public let errorDetail: String?
            public let interceptSummary: String
            public let httpStatus: String?
            public let redactedStructure: String
        }
    }

    /// Builds a JSON diagnostics payload with all sensitive identifiers, credentials, emails, and paths stripped.
    public static func buildRedactedDiagnosticsJSON(
        context: DiagnosticsContext,
        generatedAt: Date = Date()
    ) throws -> Data {
        let payload = RedactedDiagnosticsBundle(
            schemaVersion: QuotaSnapshot.currentSchemaVersion,
            generatedAt: generatedAt,
            appVersion: context.appVersion,
            appBuild: context.appBuild,
            macOSVersion: context.macOSVersion,
            architecture: context.architecture,
            pricingTableVersion: TokenCostEstimator.pricingVersionDate,
            googleWebSessionSignedIn: context.bundle.isSignedIn,
            subscriptionPlan: context.bundle.preferences.subscriptionPlan.rawValue,
            subscriptionPlanSource: context.bundle.preferences.subscriptionPlanSource.rawValue,
            detectedSubscriptionPlan: context.bundle.preferences.detectedSubscriptionPlan?.rawValue,
            tierRedactedStructure: redact(context.tierRedactedStructure, homeDirectoryPath: context.homeDirectoryPath),
            connectRPCSummary: redact(context.connectRPCSummary, homeDirectoryPath: context.homeDirectoryPath),
            gemini: RedactedDiagnosticsBundle.PoolDiagnosticState(
                signedIn: context.bundle.isGeminiSignedIn,
                dataSource: context.bundle.gemini.dataSource.rawValue,
                fiveHourRemainingRatio: context.bundle.gemini.fiveHour.remainingRatio,
                weeklyRemainingRatio: context.bundle.gemini.weekly.remainingRatio,
                syncedAt: context.bundle.gemini.syncedAt,
                errorDetail: context.bundle.geminiErrorDetail.map { redact($0, homeDirectoryPath: context.homeDirectoryPath) },
                interceptSummary: redact(context.geminiInterceptSummary, homeDirectoryPath: context.homeDirectoryPath),
                httpStatus: nil,
                redactedStructure: redact(context.geminiRedactedStructure, homeDirectoryPath: context.homeDirectoryPath)
            ),
            antigravity: RedactedDiagnosticsBundle.PoolDiagnosticState(
                signedIn: context.bundle.isAntigravitySignedIn,
                dataSource: context.bundle.antigravity.dataSource.rawValue,
                fiveHourRemainingRatio: context.bundle.antigravity.fiveHour.remainingRatio,
                weeklyRemainingRatio: context.bundle.antigravity.weekly.remainingRatio,
                syncedAt: context.bundle.antigravity.syncedAt,
                errorDetail: context.bundle.antigravityErrorDetail.map { redact($0, homeDirectoryPath: context.homeDirectoryPath) },
                interceptSummary: redact(context.agyInterceptSummary, homeDirectoryPath: context.homeDirectoryPath),
                httpStatus: context.agyHTTPStatus,
                redactedStructure: redact(context.agyRedactedStructure, homeDirectoryPath: context.homeDirectoryPath)
            ),
            localParsingStats: context.syncStatus,
            localArchivePresent: context.localArchivePresent,
            recentResetEvents: Array(context.recentResetEvents.prefix(20))
        )

        return try QuotaSnapshot.makeJSONEncoder().encode(payload)
    }

    /// Builds a human-readable redacted text report (backward compatible with clipboard copy in Settings).
    public static func buildRedactedDiagnosticsReport(context: DiagnosticsContext) -> String {
        let gemError = context.bundle.geminiErrorDetail.map { redact($0, homeDirectoryPath: context.homeDirectoryPath) } ?? "<none>"
        let agyError = context.bundle.antigravityErrorDetail.map { redact($0, homeDirectoryPath: context.homeDirectoryPath) } ?? "<none>"
        let raw = """
        GQuota Redacted Diagnostics (Schema v\(QuotaSnapshot.currentSchemaVersion))
        - App Version: \(context.appVersion) (\(context.appBuild))
        - macOS: \(context.macOSVersion) [\(context.architecture)]
        - Pricing Reference Version: \(TokenCostEstimator.pricingVersionDate)
        - Google Web Session SignedIn: \(context.bundle.isSignedIn)
        - Subscription Plan: \(context.bundle.preferences.subscriptionPlan.rawValue) (source=\(context.bundle.preferences.subscriptionPlanSource.rawValue), detected=\(context.bundle.preferences.detectedSubscriptionPlan?.rawValue ?? "<none>"))
        - Tier Redacted Structure:
        \(redact(context.tierRedactedStructure, homeDirectoryPath: context.homeDirectoryPath))
        - Gemini SignedIn: \(context.bundle.isGeminiSignedIn)
        - Gemini DataSource: \(context.bundle.gemini.dataSource.rawValue)
        - Gemini Error: \(gemError)
        - Gemini GraphQL Intercept: \(redact(context.geminiInterceptSummary, homeDirectoryPath: context.homeDirectoryPath))
        - Gemini Redacted Structure:
        \(redact(context.geminiRedactedStructure, homeDirectoryPath: context.homeDirectoryPath))
        - Antigravity SignedIn: \(context.bundle.isAntigravitySignedIn)
        - Antigravity DataSource: \(context.bundle.antigravity.dataSource.rawValue)
        - Antigravity Connect-RPC: \(redact(context.connectRPCSummary, homeDirectoryPath: context.homeDirectoryPath))
        - Antigravity HTTP Status: \(context.agyHTTPStatus)
        - Antigravity Error: \(agyError)
        - Antigravity Web Intercept: \(redact(context.agyInterceptSummary, homeDirectoryPath: context.homeDirectoryPath))
        - Antigravity Redacted Structure:
        \(redact(context.agyRedactedStructure, homeDirectoryPath: context.homeDirectoryPath))
        - Local Token Archive Present (Tokens Only): \(context.localArchivePresent)
        - Local Synced Days: \(context.syncStatus.syncedDaysCount), Cached Files: \(context.syncStatus.cachedFilesCount), Sessions: \(context.syncStatus.parsedSessionsCount)
        - Recorded Reset Events: \(context.recentResetEvents.count)
        """
        return redact(raw, homeDirectoryPath: context.homeDirectoryPath)
    }

    /// Scrubs real home directory paths, email addresses, cookies, API keys, and query tokens.
    public static func redact(_ input: String, homeDirectoryPath: String = NSHomeDirectory()) -> String {
        var result = input

        // 1. Replace explicit home directory path and generic `/Users/<name>` paths with `~`
        let trimmedHome = homeDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedHome.isEmpty && trimmedHome != "/" {
            result = result.replacingOccurrences(of: trimmedHome, with: "~")
        }
        result = replacingRegex(in: result, pattern: #"/Users/[^/\s\"']+"#, template: "~")

        // 2. Redact email addresses
        result = replacingRegex(in: result, pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, template: "<redacted-email>")

        // 3. Redact common bearer / API keys / OAuth / Google cookies
        result = replacingRegex(in: result, pattern: #"(?i)(Bearer\s+)[A-Za-z0-9\-._~+/]+=*"#, template: "$1<redacted-token>")
        result = replacingRegex(in: result, pattern: #"AIza[0-9A-Za-z\-_]{16,}"#, template: "<redacted-key>")
        result = replacingRegex(in: result, pattern: #"ya29\.[0-9A-Za-z\-_.]+"#, template: "<redacted-token>")
        result = replacingRegex(in: result, pattern: #"sk-[A-Za-z0-9\-_]{16,}"#, template: "<redacted-key>")
        result = replacingRegex(in: result, pattern: #"1//[0-9A-Za-z\-_]+"#, template: "<redacted-token>")
        result = replacingRegex(
            in: result,
            pattern: #"(?i)((?:__Secure-1PSID|__Secure-3PSID|SAPISID|APISID|HSID|SSID|SID|csrfToken|session_?key|access_?token|refresh_?token|cookie|secret|password)\s*[=:]\s*\"?)[^\s\"';,&}]+"#,
            template: "$1<redacted>"
        )

        return result
    }

    // MARK: - Usage Export (JSON / CSV)

    public struct UsageExportPayload: Codable, Sendable {
        public let exportedAt: Date
        public let range: UsageDateRangeFilter
        public let pricingVersionDate: String
        public let note: String
        public let efficiency: DashboardEfficiencyMetrics
        public let daily: [DailyUsageBucket]
        public let models: [ModelUsageSummary]
        public let projects: [ProjectUsageSummary]
        public let sessions: [SessionTokenRecord]
    }

    public static func exportUsageJSON(
        range: UsageDateRangeFilter,
        efficiency: DashboardEfficiencyMetrics,
        daily: [DailyUsageBucket],
        models: [ModelUsageSummary],
        projects: [ProjectUsageSummary],
        sessions: [SessionTokenRecord],
        exportedAt: Date = Date()
    ) throws -> Data {
        let sanitizedProjects = projects.map { p in
            ProjectUsageSummary(
                projectName: redact(p.projectName),
                sessionCount: p.sessionCount,
                callCount: p.callCount,
                totalTokens: p.totalTokens,
                inputTokens: p.inputTokens,
                outputTokens: p.outputTokens,
                cacheReadTokens: p.cacheReadTokens,
                estimatedCostUSD: p.estimatedCostUSD,
                unpricedTokens: p.unpricedTokens,
                lastActiveAt: p.lastActiveAt,
                costShareRatio: p.costShareRatio
            )
        }
        let sanitizedSessions = sessions.map { s in
            SessionTokenRecord(
                sessionId: s.sessionId,
                startedAt: s.startedAt,
                endedAt: s.endedAt,
                projectName: redact(s.projectName),
                modelName: s.modelName,
                source: s.source,
                clientSource: s.clientSource,
                callCount: s.callCount,
                inputTokens: s.inputTokens,
                outputTokens: s.outputTokens,
                thinkingTokens: s.thinkingTokens,
                cacheReadTokens: s.cacheReadTokens,
                cacheWriteTokens: s.cacheWriteTokens,
                totalTokens: s.totalTokens,
                estimatedCostUSD: s.estimatedCostUSD,
                isPriced: s.isPriced,
                unpricedTokens: s.unpricedTokens,
                calls: s.calls,
                sessionTitle: nil,
                sessionSummary: nil,
                contentHighlights: []
            )
        }
        let payload = UsageExportPayload(
            exportedAt: exportedAt,
            range: range,
            pricingVersionDate: TokenCostEstimator.pricingVersionDate,
            note: "Estimated using published public API reference rates; does not represent actual subscription billing.",
            efficiency: efficiency,
            daily: daily,
            models: models,
            projects: sanitizedProjects,
            sessions: sanitizedSessions
        )
        return try QuotaSnapshot.makeJSONEncoder().encode(payload)
    }

    public static func exportUsageCSV(daily: [DailyUsageBucket]) -> String {
        var lines: [String] = [
            "date,sessions,calls,input_tokens,output_tokens,thinking_tokens,cache_read_tokens,cache_write_tokens,total_tokens,unpriced_tokens,estimated_cost_usd"
        ]
        for day in daily {
            let row = [
                day.dateKey,
                String(day.sessionCount),
                String(day.callCount),
                String(day.inputTokens),
                String(day.outputTokens),
                String(day.thinkingTokens),
                String(day.cacheReadTokens),
                String(day.cacheWriteTokens),
                String(day.totalTokens),
                String(day.unpricedTokens),
                String(format: "%.6f", day.estimatedCostUSD)
            ].joined(separator: ",")
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }

    private static func replacingRegex(in input: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return input
        }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }
}
