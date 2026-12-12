import WidgetKit
import SwiftUI
import GQuotaCore
import GQuotaUI

struct GQuotaTimelineEntry: TimelineEntry {
    let date: Date
    let bundle: QuotaSnapshotBundle
}

/// Strictly read-only TimelineProvider: reads App Group `snapshot.json` only.
/// Zero network access and zero external disk reads inside WidgetKit Extension.
struct GQuotaTimelineProvider: TimelineProvider {
    private let store = AppGroupSnapshotStore()

    func placeholder(in context: Context) -> GQuotaTimelineEntry {
        GQuotaTimelineEntry(date: Date(), bundle: Self.sampleBundle(now: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (GQuotaTimelineEntry) -> Void) {
        let now = Date()
        if context.isPreview {
            completion(GQuotaTimelineEntry(date: now, bundle: Self.sampleBundle(now: now)))
            return
        }
        completion(GQuotaTimelineEntry(date: now, bundle: loadStoredOrUnauthenticated(now: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GQuotaTimelineEntry>) -> Void) {
        let now = Date()
        let bundle = loadStoredOrUnauthenticated(now: now)
        let entry = GQuotaTimelineEntry(date: now, bundle: bundle)
        let nextRefresh = now.addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadStoredOrUnauthenticated(now: Date) -> QuotaSnapshotBundle {
        if let saved = try? store.load() {
            return QuotaSnapshotBundle(
                gemini: StaleEvaluator.applyingStaleIfNeeded(saved.gemini, at: now),
                antigravity: StaleEvaluator.applyingStaleIfNeeded(saved.antigravity, at: now),
                preferences: saved.preferences,
                isSignedIn: saved.isSignedIn,
                accountDisplayLabel: saved.accountDisplayLabel,
                updatedAt: saved.updatedAt
            )
        }
        return QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: now, device: "Mac"),
            antigravity: .unauthenticated(service: .antigravity, now: now, device: "Mac"),
            preferences: WidgetPreferences(),
            isSignedIn: false
        )
    }

    private static func sampleBundle(now: Date) -> QuotaSnapshotBundle {
        let gemini = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.82, resetAt: now.addingTimeInterval(2 * 3600 + 5 * 60), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.58, resetAt: now.addingTimeInterval(4 * 86400 + 11 * 3600), windowDuration: QuotaWindow.weeklyDuration),
            trendPoints: [0.96, 0.92, 0.88, 0.85, 0.82],
            localTokens: LocalTokens(todayTokens: 142_000, weekTokens: 1_800_000),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        let agy = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.35, resetAt: now.addingTimeInterval(2 * 3600 + 5 * 60), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.74, resetAt: now.addingTimeInterval(4 * 86400 + 11 * 3600), windowDuration: QuotaWindow.weeklyDuration),
            trendPoints: [0.68, 0.56, 0.45, 0.39, 0.35],
            localTokens: LocalTokens(todayTokens: 286_000, weekTokens: 3_100_000),
            dataSource: .localCache,
            syncedAt: now,
            sourceDevice: "Mac"
        )
        return QuotaSnapshotBundle(
            gemini: gemini,
            antigravity: agy,
            preferences: WidgetPreferences(style: .bars, theme: .system, displayMode: .remaining, showLocalTokens: true),
            isSignedIn: true,
            updatedAt: now
        )
    }
}

struct GQuotaMacWidgetEntryView: View {
    let entry: GQuotaTimelineEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let scheme = AuroraPalette.resolvedScheme(preference: entry.bundle.preferences.theme, system: systemScheme)
        Group {
            switch (family, entry.bundle.preferences.style) {
            case (.systemMedium, .rings):
                StyleACompactMediumView(bundle: entry.bundle, referenceDate: entry.date, useLiveRelativeText: true)
            case (.systemLarge, .rings):
                StyleADetailedLargeView(bundle: entry.bundle, referenceDate: entry.date, useLiveRelativeText: true)
            default:
                StyleBWidgetView(bundle: entry.bundle, referenceDate: entry.date, useLiveRelativeText: true)
            }
        }
        .widgetAccentable()
        .containerBackground(for: .widget) {
            if renderingMode == .accented {
                Color.clear
            } else {
                AuroraPalette.containerBackground(for: scheme)
            }
        }
    }
}

struct GQuotaMacWidget: Widget {
    let kind: String = "io.github.gquota.mac.widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GQuotaTimelineProvider()) { entry in
            GQuotaMacWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(GQuotaL10n.string(.widgetDisplayName))
        .description(GQuotaL10n.string(.widgetDescription))
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
