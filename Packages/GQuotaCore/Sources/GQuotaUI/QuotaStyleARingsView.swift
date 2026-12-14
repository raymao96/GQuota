import SwiftUI
import GQuotaCore

/// Shared countdown text supporting WidgetKit's live `.relative` timer or deterministic static formatting for previews.
public struct QuotaCountdownLabel: View {
    public let resetAt: Date
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    public let prefix: String
    public let isLoading: Bool

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        resetAt: Date,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false,
        prefix: String = "",
        isLoading: Bool = false
    ) {
        self.resetAt = resetAt
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
        self.prefix = prefix
        self.isLoading = isLoading
    }

    nonisolated public static func resolvedText(
        resetAt: Date,
        referenceDate: Date,
        prefix: String = "",
        isLoading: Bool = false,
        language: AppLanguage = AppLanguage.current
    ) -> String {
        let remainingSeconds = resetAt.timeIntervalSince(referenceDate)
        if remainingSeconds <= 0 {
            if isLoading {
                return GQuotaL10n.string(.uiUpdatingData, language: language)
            }
            return GQuotaL10n.string(.timeResetting, language: language)
        }
        let formatted = TokenFormatter.formatCountdown(
            remainingSeconds: remainingSeconds,
            language: language
        )
        return prefix.isEmpty ? formatted : "\(prefix)\(formatted)"
    }

    public var body: some View {
        let remainingSeconds = resetAt.timeIntervalSince(referenceDate)
        if useLiveRelativeText && remainingSeconds > 0 {
            if prefix.isEmpty {
                Text(resetAt, style: .relative)
            } else {
                Text("\(prefix)\(Text(resetAt, style: .relative))")
            }
        } else {
            Text(Self.resolvedText(
                resetAt: resetAt,
                referenceDate: referenceDate,
                prefix: prefix,
                isLoading: isLoading,
                language: lang
            ))
        }
    }
}

/// Concentric dual-ring meter (Outer: 5H thick gradient, Inner: WEEK pastel thin gradient).
public struct DualConcentricRingMeter: View {
    public let snapshot: QuotaSnapshot
    public let mode: QuotaDisplayMode
    public let scheme: ColorScheme
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    public var ringDiameter: CGFloat = 96
    public var includesHeader: Bool = false
    public var headerFontSize: CGFloat = 12
    public var logoSize: CGFloat = 13
    public var verticalSpacing: CGFloat = 10
    public var isLoading: Bool = false

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        snapshot: QuotaSnapshot,
        mode: QuotaDisplayMode,
        scheme: ColorScheme,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false,
        ringDiameter: CGFloat = 96,
        includesHeader: Bool = false,
        headerFontSize: CGFloat = 12,
        logoSize: CGFloat = 13,
        verticalSpacing: CGFloat = 10,
        isLoading: Bool = false
    ) {
        self.snapshot = snapshot
        self.mode = mode
        self.scheme = scheme
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
        self.ringDiameter = ringDiameter
        self.includesHeader = includesHeader
        self.headerFontSize = headerFontSize
        self.logoSize = logoSize
        self.verticalSpacing = verticalSpacing
        self.isLoading = isLoading
    }

    public var body: some View {
        let fhRatio = PaceCalculator.displayRatio(remainingRatio: snapshot.fiveHour.remainingRatio, mode: mode)
        let wkRatio = PaceCalculator.displayRatio(remainingRatio: snapshot.weekly.remainingRatio, mode: mode)
        let outerWidth: CGFloat = ringDiameter * 0.078
        let innerWidth: CGFloat = ringDiameter * 0.050
        let innerDiameter: CGFloat = ringDiameter - (outerWidth * 2) - 7

        let countdownWindow = PaceCalculator.preferredCountdownWindow(
            fiveHour: snapshot.fiveHour,
            weekly: snapshot.weekly,
            at: referenceDate
        )

        VStack(alignment: .leading, spacing: verticalSpacing) {
            if includesHeader {
                HStack(spacing: 6) {
                    PoolLogoBadge(pool: snapshot.service, size: logoSize)
                        .frame(width: 14, alignment: .center)
                    Text(snapshot.service.displayName)
                        .font(.system(size: headerFontSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                }
            }

            ZStack {
                // Outer 5H Track + Active Ring
                Circle()
                    .stroke(AuroraPalette.trackFill(for: scheme), lineWidth: outerWidth)
                    .frame(width: ringDiameter, height: ringDiameter)

                Circle()
                    .trim(from: 0, to: max(0.015, fhRatio))
                    .stroke(
                        AuroraPalette.primaryGradient(for: snapshot.service, scheme: scheme),
                        style: StrokeStyle(lineWidth: outerWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)

                // Inner WEEK Track + Pastel Ring
                Circle()
                    .stroke(AuroraPalette.trackFill(for: scheme).opacity(0.8), lineWidth: innerWidth)
                    .frame(width: innerDiameter, height: innerDiameter)

                Circle()
                    .trim(from: 0, to: max(0.015, wkRatio))
                    .stroke(
                        AuroraPalette.weeklyPastelGradient(for: snapshot.service, scheme: scheme),
                        style: StrokeStyle(lineWidth: innerWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: innerDiameter, height: innerDiameter)

                // Center Readouts (Two-Row Aligned Columns)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 2.5, verticalSpacing: 2.5) {
                    GridRow {
                        Text(TokenFormatter.formatPercent(fhRatio))
                            .font(.system(size: ringDiameter * 0.142, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                            .gridColumnAlignment(.trailing)
                        Text(GQuotaL10n.string(.label5H, language: lang))
                            .font(.system(size: ringDiameter * 0.088, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                            .gridColumnAlignment(.leading)
                    }

                    GridRow {
                        Text(TokenFormatter.formatPercent(wkRatio))
                            .font(.system(size: ringDiameter * 0.122, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.9))
                        Text(GQuotaL10n.string(.labelWeek, language: lang))
                            .font(.system(size: ringDiameter * 0.084, weight: .medium, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    }
                }
                .frame(maxWidth: innerDiameter - innerWidth - 4)
            }
            .frame(width: ringDiameter, height: ringDiameter)
            .frame(maxWidth: .infinity, alignment: .center)

            // Single reset countdown + optional secondary pool beneath ring
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 14, alignment: .center)
                    QuotaCountdownLabel(
                        resetAt: countdownWindow.resetAt,
                        referenceDate: referenceDate,
                        useLiveRelativeText: useLiveRelativeText,
                        prefix: GQuotaL10n.string(.labelResetPrefix, language: lang),
                        isLoading: isLoading
                    )
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                }
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                .help(tooltipText)

                if let secondary = snapshot.secondaryPool {
                    let secFH = PaceCalculator.displayRatio(remainingRatio: secondary.fiveHour.remainingRatio, mode: mode)
                    let secWK = PaceCalculator.displayRatio(remainingRatio: secondary.weekly.remainingRatio, mode: mode)
                    Text("\(secondary.displayName) \(TokenFormatter.formatPercent(secFH)) · \(TokenFormatter.formatPercent(secWK))")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme).opacity(0.85))
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var tooltipText: String {
        let fh = QuotaCountdownLabel.resolvedText(resetAt: snapshot.fiveHour.resetAt, referenceDate: referenceDate, isLoading: isLoading, language: lang)
        let wk = QuotaCountdownLabel.resolvedText(resetAt: snapshot.weekly.resetAt, referenceDate: referenceDate, isLoading: isLoading, language: lang)
        return GQuotaL10n.format(.ringTooltipFormat, language: lang, snapshot.service.displayName, fh, wk)
    }
}

/// Style A · Compact Medium (2x4) Widget View.
public struct StyleACompactMediumView: View {
    public let bundle: QuotaSnapshotBundle
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        bundle: QuotaSnapshotBundle,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false
    ) {
        self.bundle = bundle
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
    }

    public var body: some View {
        let scheme = AuroraPalette.resolvedScheme(preference: bundle.preferences.theme, system: systemScheme)
        ZStack {
            AuroraPalette.containerBackground(for: scheme)

            if !bundle.isSignedIn
                && bundle.gemini.dataSource == .authRequired
                && bundle.antigravity.dataSource == .authRequired {
                UnauthenticatedWidgetPlaceholder(scheme: scheme)
                    .padding(14)
            } else {
                HStack(spacing: 12) {
                    poolRingCard(bundle.gemini, scheme: scheme)
                    poolRingCard(bundle.antigravity, scheme: scheme)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .environment(\.colorScheme, scheme)
    }

    private func poolRingCard(_ snapshot: QuotaSnapshot, scheme: ColorScheme) -> some View {
        let usesAlignedRingContent = snapshot.dataSource != .authRequired && snapshot.dataSource != .parseError

        return VStack(spacing: 6) {
            if !usesAlignedRingContent {
                HStack(spacing: 6) {
                    PoolLogoBadge(pool: snapshot.service, size: 13)
                        .frame(width: 14, alignment: .center)
                    Text(snapshot.service.displayName)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    Spacer()
                }
                .frame(minHeight: 16)
            }

            if snapshot.dataSource == .authRequired {
                Spacer()
                VStack(spacing: 4) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.system(size: 20))
                        .foregroundStyle(AuroraPalette.statusTint(for: .authRequired))
                    Text(GQuotaL10n.string(
                        snapshot.service == .gemini ? .uiSignInGeminiRequired : .uiSignInAntigravityRequired,
                        language: lang
                    ))
                        .font(.system(size: 10.5, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                }
                Spacer()
            } else if snapshot.dataSource == .parseError {
                Spacer()
                VStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AuroraPalette.statusTint(for: .parseError))
                    Text(GQuotaL10n.string(.uiQuotaUnavailableShort, language: lang))
                        .font(.system(size: 10, weight: .medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    Text(GQuotaL10n.string(.uiQuotaUnavailableDetail, language: lang))
                        .font(.system(size: 9.5, weight: .regular))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme).opacity(0.85))
                }
                Spacer()
            } else {
                DualConcentricRingMeter(
                    snapshot: snapshot,
                    mode: bundle.preferences.displayMode,
                    scheme: scheme,
                    referenceDate: referenceDate,
                    useLiveRelativeText: useLiveRelativeText,
                    ringDiameter: 92,
                    includesHeader: true,
                    headerFontSize: 12,
                    logoSize: 13,
                    verticalSpacing: 7
                )
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topTrailing) {
            if !snapshot.dataSource.isHealthy {
                StatusDotPill(source: snapshot.dataSource, compact: true)
                    .padding(.top, 8)
                    .padding(.trailing, 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }
}

/// Style A · Detailed Large (4x4) Widget View including `LOCAL TOKENS` cards and status capsule.
public struct StyleADetailedLargeView: View {
    public let bundle: QuotaSnapshotBundle
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        bundle: QuotaSnapshotBundle,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false
    ) {
        self.bundle = bundle
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
    }

    public var body: some View {
        let scheme = AuroraPalette.resolvedScheme(preference: bundle.preferences.theme, system: systemScheme)
        ZStack {
            AuroraPalette.containerBackground(for: scheme)

            if !bundle.isSignedIn
                && bundle.gemini.dataSource == .authRequired
                && bundle.antigravity.dataSource == .authRequired {
                UnauthenticatedWidgetPlaceholder(scheme: scheme)
                    .padding(18)
            } else {
                VStack(spacing: 14) {
                    HStack(spacing: 18) {
                        largeRingColumn(bundle.gemini, scheme: scheme)
                        largeRingColumn(bundle.antigravity, scheme: scheme)
                    }
                    .padding(.top, 4)

                    if bundle.preferences.showLocalTokens {
                        Divider()
                            .overlay(AuroraPalette.dividerColor(for: scheme))

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(GQuotaL10n.string(.uiLocalTokensHeading, language: lang))
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .tracking(0.6)
                                    .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                                Spacer()
                                StatusBadgeCapsule(
                                    label: overallStatusLabel,
                                    tint: overallStatusTint
                                )
                            }

                            localTokenCard(bundle.antigravity, scheme: scheme)
                        }
                    }
                }
                .padding(16)
            }
        }
        .environment(\.colorScheme, scheme)
    }

    private func largeRingColumn(_ snapshot: QuotaSnapshot, scheme: ColorScheme) -> some View {
        let usesAlignedRingContent = snapshot.dataSource != .authRequired && snapshot.dataSource != .parseError

        return VStack(spacing: 8) {
            if !usesAlignedRingContent {
                HStack(spacing: 6) {
                    PoolLogoBadge(pool: snapshot.service, size: 13)
                        .frame(width: 14, alignment: .center)
                    Text(snapshot.service.displayName)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    Spacer()
                }
                .frame(minHeight: 18)
            }

            if snapshot.dataSource == .authRequired {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.system(size: 26))
                        .foregroundStyle(AuroraPalette.statusTint(for: .authRequired))
                    Text(GQuotaL10n.string(
                        snapshot.service == .gemini ? .uiSignInGeminiRequired : .uiSignInAntigravityRequired,
                        language: lang
                    ))
                        .font(.system(size: 11.5, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                }
                Spacer()
            } else if snapshot.dataSource == .parseError {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(AuroraPalette.statusTint(for: .parseError))
                    Text(GQuotaL10n.string(.uiQuotaUnavailableShort, language: lang))
                        .font(.system(size: 11, weight: .medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    Text(GQuotaL10n.string(.uiQuotaUnavailableDetail, language: lang))
                        .font(.system(size: 10, weight: .regular))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme).opacity(0.85))
                }
                Spacer()
            } else {
                DualConcentricRingMeter(
                    snapshot: snapshot,
                    mode: bundle.preferences.displayMode,
                    scheme: scheme,
                    referenceDate: referenceDate,
                    useLiveRelativeText: useLiveRelativeText,
                    ringDiameter: 116,
                    includesHeader: true,
                    headerFontSize: 13.5,
                    logoSize: 13,
                    verticalSpacing: 10
                )
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topTrailing) {
            if !snapshot.dataSource.isHealthy {
                StatusDotPill(source: snapshot.dataSource, compact: true)
            }
        }
    }

    private func localTokenCard(_ snapshot: QuotaSnapshot, scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                PoolLogoBadge(pool: snapshot.service, size: 12)
                Text(snapshot.service.displayName)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: scheme))
            }

            Text(GQuotaL10n.format(
                .uiLocalTokensTodayWeekFormat,
                language: lang,
                TokenFormatter.formatCompactCount(snapshot.localTokens.todayTokens),
                TokenFormatter.formatCompactCount(snapshot.localTokens.weekTokens)
            ))
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }

    private var overallStatusLabel: String {
        if !bundle.gemini.dataSource.isHealthy {
            return bundle.gemini.dataSource.badgeText(for: lang)
        }
        if !bundle.antigravity.dataSource.isHealthy {
            return bundle.antigravity.dataSource.badgeText(for: lang)
        }
        return SnapshotDataSource.localCache.badgeText(for: lang)
    }

    private var overallStatusTint: Color {
        if !bundle.gemini.dataSource.isHealthy {
            return AuroraPalette.statusTint(for: bundle.gemini.dataSource)
        }
        if !bundle.antigravity.dataSource.isHealthy {
            return AuroraPalette.statusTint(for: bundle.antigravity.dataSource)
        }
        return AuroraPalette.statusTint(for: .localCache)
    }
}

// MARK: - Shared Status Badges

public struct StatusBadgeCapsule: View {
    public let label: String
    public let tint: Color
    public var isSubtle: Bool = false

    public init(label: String, tint: Color, isSubtle: Bool = false) {
        self.label = label
        self.tint = tint
        self.isSubtle = isSubtle
    }

    public var body: some View {
        Text(label)
            .font(.system(size: 10, weight: isSubtle ? .medium : .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(tint.opacity(isSubtle ? 0.92 : 1.0))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(tint.opacity(isSubtle ? 0.05 : 0.12))
                    .overlay(
                        Capsule()
                            .stroke(tint.opacity(isSubtle ? 0.32 : 0.45), lineWidth: isSubtle ? 0.75 : 0.8)
                    )
            )
    }
}

public struct StatusDotPill: View {
    public let source: SnapshotDataSource
    public var compact: Bool = false

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(source: SnapshotDataSource, compact: Bool = false) {
        self.source = source
        self.compact = compact
    }

    public var body: some View {
        let tint = AuroraPalette.statusTint(for: source)
        HStack(spacing: 4) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            if !compact {
                Text(source.badgeText(for: lang))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(tint)
            }
        }
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.14)))
    }
}

public struct UnauthenticatedWidgetPlaceholder: View {
    public let scheme: ColorScheme

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(scheme: ColorScheme) {
        self.scheme = scheme
    }

    public var body: some View {
        VStack(spacing: 10) {
            FourPointSparkleShape()
                .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: scheme))
                .frame(width: 28, height: 28)

            Text(GQuotaL10n.string(.uiSignInWithGoogle, language: lang))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(AuroraPalette.primaryText(for: scheme))

            Text(GQuotaL10n.string(.uiWidgetPlaceholderSubtitle, language: lang))
                .font(.system(size: 11, weight: .regular))
                .multilineTextAlignment(.center)
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                .frame(maxWidth: 260)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }
}
