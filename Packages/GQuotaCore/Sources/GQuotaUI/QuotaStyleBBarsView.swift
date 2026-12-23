import SwiftUI
import GQuotaCore

/// Horizontal progress bar with vertical high-contrast Pace Marker tick.
public struct QuotaPaceBarRow: View {
    public let label: String
    public let pool: PoolKind
    public let window: QuotaWindow
    public let mode: QuotaDisplayMode
    public let scheme: ColorScheme
    public let isPrimary: Bool
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    public var compactLayout: Bool = false
    public var isLoading: Bool = false

    public init(
        label: String,
        pool: PoolKind,
        window: QuotaWindow,
        mode: QuotaDisplayMode,
        scheme: ColorScheme,
        isPrimary: Bool,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false,
        compactLayout: Bool = false,
        isLoading: Bool = false
    ) {
        self.label = label
        self.pool = pool
        self.window = window
        self.mode = mode
        self.scheme = scheme
        self.isPrimary = isPrimary
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
        self.compactLayout = compactLayout
        self.isLoading = isLoading
    }

    public var body: some View {
        let ratio = PaceCalculator.displayRatio(remainingRatio: window.remainingRatio, mode: mode)
        let paceMarker = PaceCalculator.paceMarkerRatio(for: window, mode: mode, at: referenceDate)
        let barHeight: CGFloat = isPrimary ? (compactLayout ? 11 : 14) : (compactLayout ? 7 : 8.5)
        let gradient = isPrimary
            ? AuroraPalette.primaryGradient(for: pool, scheme: scheme)
            : AuroraPalette.weeklyPastelGradient(for: pool, scheme: scheme)

        HStack(spacing: compactLayout ? 8 : 10) {
            Text(label)
                .font(.system(size: compactLayout ? 10.5 : 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: compactLayout ? 36 : 40, alignment: .leading)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = max(ratio > 0 ? barHeight : 0, width * ratio)
                let markerX = min(max(2, width * paceMarker), width - 2)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AuroraPalette.trackFill(for: scheme))
                        .frame(height: barHeight)

                    Capsule()
                        .fill(gradient)
                        .frame(width: fillWidth, height: barHeight)

                    // Vertical Pace Marker line
                    RoundedRectangle(cornerRadius: 1)
                        .fill(scheme == .dark ? Color.white.opacity(0.95) : Color(red: 0.16, green: 0.20, blue: 0.28).opacity(0.92))
                        .frame(width: isPrimary ? 2.0 : 1.5, height: barHeight + 4)
                        .shadow(color: scheme == .dark ? Color.black.opacity(0.45) : Color.white.opacity(0.7), radius: 1, x: 0, y: 0)
                        .offset(x: markerX - 1)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: barHeight + 6)

            QuotaCountdownLabel(
                resetAt: window.resetAt,
                referenceDate: referenceDate,
                useLiveRelativeText: useLiveRelativeText,
                isLoading: isLoading
            )
            .font(.system(size: compactLayout ? 10.5 : 11.5, weight: .medium, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
            .frame(width: compactLayout ? 48 : 54, alignment: .trailing)

            Text(TokenFormatter.formatPercent(ratio))
                .font(.system(size: isPrimary ? (compactLayout ? 13 : 16) : (compactLayout ? 11 : 12.5), weight: isPrimary ? .bold : .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(isPrimary ? AuroraPalette.primaryText(for: scheme) : AuroraPalette.secondaryText(for: scheme))
                .frame(width: compactLayout ? 42 : 50, alignment: .trailing)
        }
    }
}

/// Single pool frosted card for Style B (embedded `Local Tokens` line per Spec Ruling #2).
public struct StyleBPoolCardView: View {
    public let snapshot: QuotaSnapshot
    public let mode: QuotaDisplayMode
    public let showLocalTokens: Bool
    public let scheme: ColorScheme
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    public var compactLayout: Bool = false
    public var isLoading: Bool = false
    public var errorDetail: String? = nil
    public var onSignIn: (() -> Void)? = nil

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        snapshot: QuotaSnapshot,
        mode: QuotaDisplayMode,
        showLocalTokens: Bool,
        scheme: ColorScheme,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false,
        compactLayout: Bool = false,
        isLoading: Bool = false,
        errorDetail: String? = nil,
        onSignIn: (() -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.mode = mode
        self.showLocalTokens = showLocalTokens
        self.scheme = scheme
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
        self.compactLayout = compactLayout
        self.isLoading = isLoading
        self.errorDetail = errorDetail
        self.onSignIn = onSignIn
    }

    public var body: some View {
        let isInitialLoading = isLoading && snapshot.dataSource == .authRequired
        VStack(alignment: .leading, spacing: compactLayout ? 7 : 9) {
            HStack(spacing: 7) {
                PoolLogoBadge(pool: snapshot.service, size: compactLayout ? 14 : 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(snapshot.service.displayName)
                        .font(.system(size: compactLayout ? 12.5 : 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    if !compactLayout {
                        Text(GQuotaL10n.string(.uiQuotaSubtitle, language: lang))
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    }
                }
                Spacer()
                if !isInitialLoading && snapshot.dataSource == .stale {
                    let syncText = QuotaErrorFormatter.formatSyncTimestamp(
                        snapshot.syncedAt,
                        relativeTo: referenceDate
                    )
                    let label = GQuotaL10n.format(
                        QuotaErrorFormatter.isNetworkError(errorDetail) ? .uiOfflineLastSyncedFormat : .uiLastSyncedFormat,
                        language: lang,
                        syncText
                    )
                    StatusBadgeCapsule(
                        label: label,
                        tint: AuroraPalette.statusTint(for: .stale),
                        isSubtle: true
                    )
                } else if !isInitialLoading && !snapshot.dataSource.isHealthy {
                    StatusDotPill(source: snapshot.dataSource, compact: false)
                }
            }

            if isInitialLoading {
                HStack(spacing: 8) {
                    PureLoadingSpinner(size: 13, tint: AuroraPalette.secondaryText(for: scheme))
                    Text(GQuotaL10n.string(.uiUpdatingData, language: lang))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 6)
            } else if snapshot.dataSource == .authRequired {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .foregroundStyle(AuroraPalette.statusTint(for: .authRequired))
                    Text(GQuotaL10n.string(
                        snapshot.service == .gemini ? .uiSignInGeminiRequired : .uiSignInAntigravityRequired,
                        language: lang
                    ))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    Spacer(minLength: 4)
                    if let onSignIn {
                        Button(action: onSignIn) {
                            Text(GQuotaL10n.string(.popoverSignIn, language: lang))
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(AuroraPalette.primaryGradient(for: snapshot.service, scheme: scheme))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            } else if snapshot.dataSource == .parseError {
                let friendlyError = QuotaErrorFormatter.friendlyMessage(from: errorDetail, language: lang)
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: compactLayout ? 12 : 14))
                        .foregroundStyle(AuroraPalette.statusTint(for: .parseError))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(friendlyError ?? GQuotaL10n.string(.uiQuotaUnavailableDetail, language: lang))
                            .font(.system(size: compactLayout ? 10.5 : 11, weight: .medium))
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.vertical, compactLayout ? 4 : 6)
            } else {
                VStack(spacing: compactLayout ? 5 : 7) {
                    QuotaPaceBarRow(
                        label: GQuotaL10n.string(.label5H, language: lang),
                        pool: snapshot.service,
                        window: snapshot.fiveHour,
                        mode: mode,
                        scheme: scheme,
                        isPrimary: true,
                        referenceDate: referenceDate,
                        useLiveRelativeText: useLiveRelativeText,
                        compactLayout: compactLayout,
                        isLoading: isLoading
                    )
                    QuotaPaceBarRow(
                        label: GQuotaL10n.string(.labelWeek, language: lang),
                        pool: snapshot.service,
                        window: snapshot.weekly,
                        mode: mode,
                        scheme: scheme,
                        isPrimary: false,
                        referenceDate: referenceDate,
                        useLiveRelativeText: useLiveRelativeText,
                        compactLayout: compactLayout,
                        isLoading: isLoading
                    )

                    if let secondary = snapshot.secondaryPool {
                        let secFH = PaceCalculator.displayRatio(remainingRatio: secondary.fiveHour.remainingRatio, mode: mode)
                        let secWK = PaceCalculator.displayRatio(remainingRatio: secondary.weekly.remainingRatio, mode: mode)
                        let secReset = PaceCalculator.preferredCountdownWindow(
                            fiveHour: secondary.fiveHour,
                            weekly: secondary.weekly,
                            at: referenceDate
                        )

                        Divider()
                            .overlay(AuroraPalette.dividerColor(for: scheme).opacity(0.65))
                            .padding(.vertical, 1)

                        HStack(spacing: 6) {
                            Text(secondary.displayName)
                                .font(.system(size: compactLayout ? 9.5 : 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text("\(GQuotaL10n.string(.label5H, language: lang)) \(TokenFormatter.formatPercent(secFH))")
                                .font(.system(size: compactLayout ? 9.5 : 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.82))

                            Text("·")
                                .font(.system(size: compactLayout ? 9.5 : 10.5))
                                .foregroundStyle(AuroraPalette.secondaryText(for: scheme).opacity(0.6))

                            Text("\(GQuotaL10n.string(.labelWeek, language: lang)) \(TokenFormatter.formatPercent(secWK))")
                                .font(.system(size: compactLayout ? 9.5 : 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.82))

                            if secReset.remainingRatio < 0.999 {
                                HStack(spacing: 0) {
                                    Text("(")
                                    QuotaCountdownLabel(
                                        resetAt: secReset.resetAt,
                                        referenceDate: referenceDate,
                                        useLiveRelativeText: useLiveRelativeText,
                                        isLoading: isLoading
                                    )
                                    Text(")")
                                }
                                .font(.system(size: compactLayout ? 9 : 10, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AuroraPalette.secondaryText(for: scheme).opacity(0.85))
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    }
                }
            }

            if showLocalTokens && snapshot.service == .antigravity {
                Text(GQuotaL10n.format(
                    .uiLocalTokensCardLineFormat,
                    language: lang,
                    TokenFormatter.formatCompactCount(snapshot.localTokens.todayTokens),
                    TokenFormatter.formatCompactCount(snapshot.localTokens.weekTokens)
                ))
                    .font(.system(size: compactLayout ? 10 : 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    .padding(.top, 1)
            }
        }
        .padding(.horizontal, compactLayout ? 11 : 14)
        .padding(.vertical, compactLayout ? 9 : 12)
        .background(
            RoundedRectangle(cornerRadius: compactLayout ? 12 : 14, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: compactLayout ? 12 : 14, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }
}

/// Style B · Stacked Bars Desktop Widget View (Light & Dark).
public struct StyleBWidgetView: View {
    public let bundle: QuotaSnapshotBundle
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    @Environment(\.colorScheme) private var systemScheme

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
                VStack(spacing: 10) {
                    StyleBPoolCardView(
                        snapshot: bundle.gemini,
                        mode: bundle.preferences.displayMode,
                        showLocalTokens: bundle.preferences.showLocalTokens,
                        scheme: scheme,
                        referenceDate: referenceDate,
                        useLiveRelativeText: useLiveRelativeText,
                        errorDetail: bundle.geminiErrorDetail
                    )
                    StyleBPoolCardView(
                        snapshot: bundle.antigravity,
                        mode: bundle.preferences.displayMode,
                        showLocalTokens: bundle.preferences.showLocalTokens,
                        scheme: scheme,
                        referenceDate: referenceDate,
                        useLiveRelativeText: useLiveRelativeText,
                        errorDetail: bundle.antigravityErrorDetail
                    )
                }
                .padding(12)
            }
        }
        .environment(\.colorScheme, scheme)
    }
}
