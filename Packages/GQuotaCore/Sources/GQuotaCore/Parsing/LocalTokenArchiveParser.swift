import Foundation

/// Read-only parser extracting `todayTokens` and `weekTokens` from local Antigravity token archives
/// (`token_usage_archive_v2.json` and `token_usage_archive_v1.json`) without ever touching prompt text.
public enum LocalTokenArchiveParser {
    public struct SourceBreakdown: Equatable, Sendable {
        public let combined: LocalTokens
        public let cliOnly: LocalTokens
        public let desktopOnly: LocalTokens

        public init(combined: LocalTokens, cliOnly: LocalTokens, desktopOnly: LocalTokens) {
            self.combined = combined
            self.cliOnly = cliOnly
            self.desktopOnly = desktopOnly
        }
    }

    private struct DayMetrics: Decodable {
        let total: Int?
        let input: Int?
        let output: Int?
        let cache: Int?
    }

    private struct ArchiveV2: Decodable {
        struct DailyBySource: Decodable {
            let all: [String: DayMetrics]?
            let desktop: [String: DayMetrics]?
            let cli: [String: DayMetrics]?
        }
        let dailyMapBySource: DailyBySource?
    }

    private struct ArchiveV1: Decodable {
        let dailyMap: [String: DayMetrics]?
    }

    public static func parse(
        data: Data,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> SourceBreakdown? {
        if let v2 = try? JSONDecoder().decode(ArchiveV2.self, from: data),
           let bySource = v2.dailyMapBySource {
            let combined = aggregate(bySource.all ?? [:], referenceDate: referenceDate, calendar: calendar)
            let cli = aggregate(bySource.cli ?? [:], referenceDate: referenceDate, calendar: calendar)
            let desktop = aggregate(bySource.desktop ?? [:], referenceDate: referenceDate, calendar: calendar)
            return SourceBreakdown(combined: combined, cliOnly: cli, desktopOnly: desktop)
        }

        if let v1 = try? JSONDecoder().decode(ArchiveV1.self, from: data),
           let dailyMap = v1.dailyMap {
            let combined = aggregate(dailyMap, referenceDate: referenceDate, calendar: calendar)
            return SourceBreakdown(combined: combined, cliOnly: .zero, desktopOnly: combined)
        }

        return nil
    }

    private static func aggregate(
        _ map: [String: DayMetrics],
        referenceDate: Date,
        calendar: Calendar
    ) -> LocalTokens {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        let todayKey = formatter.string(from: referenceDate)
        let todayCount = tokenCount(for: map[todayKey])

        var weekKeys: Set<String> = []
        for offset in 0..<7 {
            if let date = calendar.date(byAdding: .day, value: -offset, to: referenceDate) {
                weekKeys.insert(formatter.string(from: date))
            }
        }

        let weekCount = weekKeys.reduce(0) { sum, key in
            sum + tokenCount(for: map[key])
        }

        return LocalTokens(todayTokens: todayCount, weekTokens: weekCount)
    }

    private static func tokenCount(for metrics: DayMetrics?) -> Int {
        guard let metrics else { return 0 }
        if let total = metrics.total {
            return max(0, total)
        }
        return max(0, (metrics.input ?? 0) + (metrics.output ?? 0) + (metrics.cache ?? 0))
    }
}
