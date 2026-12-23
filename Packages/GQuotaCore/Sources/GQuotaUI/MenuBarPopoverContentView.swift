import SwiftUI
import GQuotaCore

/// Compact local-usage metrics rendered in the Menu Bar popover when the user is in Local-Only mode.
public struct LocalUsagePopoverSummary: Equatable, Sendable {
    public let todayTokens: Int
    public let weekTokens: Int
    public let thirtyDayCostUSD: Double
    public let cacheHitRate: Double

    public init(
        todayTokens: Int = 0,
        weekTokens: Int = 0,
        thirtyDayCostUSD: Double = 0,
        cacheHitRate: Double = 0
    ) {
        self.todayTokens = max(0, todayTokens)
        self.weekTokens = max(0, weekTokens)
        self.thirtyDayCostUSD = max(0, thirtyDayCostUSD)
        self.cacheHitRate = QuotaWindow.clamp(cacheHitRate)
    }
}

/// Menu Bar Popover content (read-only quota viewer with header Dashboard, refresh, & settings actions):
/// - Top header with login state, Dashboard launcher (`⌘D`), manual refresh cooldown, and Settings gear button (`⌘,`)
/// - Style B uses embedded Antigravity Local Tokens on its card; Style A uses aligned concentric dual rings
public struct MenuBarPopoverContentView: View {
    public let bundle: QuotaSnapshotBundle
    public let isRefreshing: Bool
    public let isRefreshingGemini: Bool
    public let isRefreshingAntigravity: Bool
    public let cooldownRemaining: TimeInterval
    public let statusMessage: String?
    public let needsDirectoryAuth: Bool
    public let referenceDate: Date
    public let useLiveRelativeText: Bool
    public let isLocalOnlyMode: Bool
    public let localSummary: LocalUsagePopoverSummary?

    public var onRefresh: () -> Void
    public var onSignIn: () -> Void
    public var onSignOut: () -> Void
    public var onAuthorizeDirectory: (() -> Void)?
    public var onOpenSettings: () -> Void
    public var onOpenDashboard: (() -> Void)?
    public var onEnterLocalOnlyMode: (() -> Void)?

    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    public enum PopoverDisplayMode: Equatable, Sendable {
        case localSummary
        case signedInOfflineEmpty
        case quotaCards
    }

    public static func displayMode(
        for bundle: QuotaSnapshotBundle,
        isRefreshingGemini: Bool = false,
        isRefreshingAntigravity: Bool = false
    ) -> PopoverDisplayMode {
        if !bundle.preferences.syncCloudQuotas {
            return .localSummary
        }
        let isFullyUnauthenticated = !bundle.isSignedIn
            && !bundle.isGeminiSignedIn
            && !bundle.isAntigravitySignedIn
            && bundle.gemini.dataSource == .authRequired
            && bundle.antigravity.dataSource == .authRequired
        if isFullyUnauthenticated {
            return .localSummary
        }
        let isInitialUpdating = bundle.isSignedIn
            && ((isRefreshingGemini && bundle.gemini.dataSource == .authRequired)
                || (isRefreshingAntigravity && bundle.antigravity.dataSource == .authRequired))
        if bundle.isSignedIn
            && !isInitialUpdating
            && !bundle.gemini.hasUsableQuota
            && !bundle.antigravity.hasUsableQuota {
            return .signedInOfflineEmpty
        }
        return .quotaCards
    }

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    public init(
        bundle: QuotaSnapshotBundle,
        isRefreshing: Bool = false,
        isRefreshingGemini: Bool = false,
        isRefreshingAntigravity: Bool = false,
        cooldownRemaining: TimeInterval = 0,
        statusMessage: String? = nil,
        needsDirectoryAuth: Bool = false,
        referenceDate: Date = Date(),
        useLiveRelativeText: Bool = false,
        isLocalOnlyMode: Bool = false,
        localSummary: LocalUsagePopoverSummary? = nil,
        onRefresh: @escaping () -> Void = {},
        onSignIn: @escaping () -> Void = {},
        onSignOut: @escaping () -> Void = {},
        onAuthorizeDirectory: (() -> Void)? = nil,
        onOpenSettings: @escaping () -> Void = {},
        onOpenDashboard: (() -> Void)? = nil,
        onEnterLocalOnlyMode: (() -> Void)? = nil
    ) {
        self.bundle = bundle
        self.isRefreshing = isRefreshing
        self.isRefreshingGemini = isRefreshingGemini
        self.isRefreshingAntigravity = isRefreshingAntigravity
        self.cooldownRemaining = cooldownRemaining
        self.statusMessage = statusMessage
        self.needsDirectoryAuth = needsDirectoryAuth
        self.referenceDate = referenceDate
        self.useLiveRelativeText = useLiveRelativeText
        self.isLocalOnlyMode = isLocalOnlyMode
        self.localSummary = localSummary
        self.onRefresh = onRefresh
        self.onSignIn = onSignIn
        self.onSignOut = onSignOut
        self.onAuthorizeDirectory = onAuthorizeDirectory
        self.onOpenSettings = onOpenSettings
        self.onOpenDashboard = onOpenDashboard
        self.onEnterLocalOnlyMode = onEnterLocalOnlyMode
    }

    public var body: some View {
        let scheme = AuroraPalette.resolvedScheme(preference: bundle.preferences.theme, system: systemScheme)
        let displayMode = Self.displayMode(
            for: bundle,
            isRefreshingGemini: isRefreshingGemini,
            isRefreshingAntigravity: isRefreshingAntigravity
        )
        let isEffectiveLocalMode = (displayMode == .localSummary)
        let ringRatio = PaceCalculator.sparkRingRatio(
            snapshots: bundle.allSnapshots,
            focus: bundle.preferences.menuBarFocus,
            mode: bundle.preferences.displayMode
        )

        VStack(spacing: 10) {
            // Top Header
            HStack(spacing: 8) {
                if isEffectiveLocalMode {
                    FourPointSparkleShape()
                        .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: scheme))
                        .frame(width: 17, height: 17)
                } else {
                    SparkRingView(
                        ratio: ringRatio,
                        size: 18,
                        foregroundColor: AuroraPalette.primaryText(for: scheme),
                        showTrack: true
                    )
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("GQuota")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                        headerStatusPill(scheme: scheme)
                    }
                    if let subtitle = Self.headerSubtitle(for: bundle, displayMode: displayMode, language: lang), !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    if let onOpenDashboard {
                        Button(action: onOpenDashboard) {
                            Image(systemName: "macwindow")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .frame(minHeight: 24)
                                .background(headerIconButtonBackground(scheme: scheme))
                        }
                        .buttonStyle(.plain)
                        .help("\(GQuotaL10n.string(.popoverOpenDashboard, language: lang)) (⌘D)")
                        .accessibilityLabel(GQuotaL10n.string(.popoverOpenDashboard, language: lang))
                    }

                    let effectiveCooldown: TimeInterval = isEffectiveLocalMode ? 0 : cooldownRemaining
                    Button(action: onRefresh) {
                        HStack(spacing: 4) {
                            if isRefreshing {
                                PureLoadingSpinner(size: 12, tint: AuroraPalette.primaryText(for: scheme))
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .semibold))
                                if effectiveCooldown > 0 {
                                    Text(GQuotaL10n.format(.timeSecondsShortFormat, language: lang, Int(ceil(effectiveCooldown))))
                                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                }
                            }
                        }
                        .foregroundStyle(
                            (!isRefreshing && effectiveCooldown > 0)
                                ? AuroraPalette.secondaryText(for: scheme)
                                : AuroraPalette.primaryText(for: scheme)
                        )
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(minHeight: 24)
                        .background(headerIconButtonBackground(scheme: scheme))
                    }
                    .buttonStyle(.plain)
                    .disabled(isRefreshing || effectiveCooldown > 0)
                    .help(GQuotaL10n.string(
                        isEffectiveLocalMode ? .popoverLocalRescanHelp : .popoverManualRefreshHelp,
                        language: lang
                    ))

                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .frame(minHeight: 24)
                            .background(headerIconButtonBackground(scheme: scheme))
                    }
                    .buttonStyle(.plain)
                    .help("\(GQuotaL10n.string(.popoverSettings, language: lang)) (⌘,)")
                    .accessibilityLabel(GQuotaL10n.string(.popoverSettings, language: lang))
                }
            }

            // Only show auth action strip when partially unauthenticated (sign-out lives in Settings)
            if !isEffectiveLocalMode {
                let anySignedIn = bundle.isSignedIn || bundle.isGeminiSignedIn || bundle.isAntigravitySignedIn
                if !anySignedIn {
                    accountAuthChip(
                        pool: .gemini,
                        isSignedIn: false,
                        isBusy: false,
                        title: GQuotaL10n.string(.uiSignInWithGoogle, language: lang),
                        scheme: scheme,
                        action: onSignIn
                    )
                }
            }

            if let statusMessage, !statusMessage.isEmpty {
                let bothStale = bundle.gemini.dataSource == .stale && bundle.antigravity.dataSource == .stale
                let suppressForOfflineCard = displayMode == .signedInOfflineEmpty && !needsDirectoryAuth
                let suppressForStaleNetworkCards = displayMode == .quotaCards && bothStale && !needsDirectoryAuth && QuotaErrorFormatter.isNetworkError(statusMessage)
                if !suppressForOfflineCard && !suppressForStaleNetworkCards {
                    let displayStatus = QuotaErrorFormatter.friendlyMessage(from: statusMessage, language: lang) ?? statusMessage
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 11))
                        Text(displayStatus)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(2)
                        Spacer()
                        if needsDirectoryAuth, let onAuthorizeDirectory {
                            Button(GQuotaL10n.string(.popoverAuthorize, language: lang), action: onAuthorizeDirectory)
                                .font(.system(size: 10.5, weight: .semibold))
                                .buttonStyle(.plain)
                                .foregroundStyle(AuroraPalette.accentColor(for: .antigravity))
                        }
                    }
                    .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(AuroraPalette.cardFill(for: scheme))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                            )
                    )
                }
            }

            // Main Content Area
            switch displayMode {
            case .localSummary:
                localOnlySummaryCard(scheme: scheme)
            case .signedInOfflineEmpty:
                signedInOfflineCard(scheme: scheme)
            case .quotaCards:
                switch bundle.preferences.style {
                case .bars:
                    VStack(spacing: 8) {
                        StyleBPoolCardView(
                            snapshot: bundle.gemini,
                            mode: bundle.preferences.displayMode,
                            showLocalTokens: bundle.preferences.showLocalTokens,
                            scheme: scheme,
                            referenceDate: referenceDate,
                            useLiveRelativeText: useLiveRelativeText,
                            compactLayout: true,
                            isLoading: isRefreshingGemini,
                            errorDetail: bundle.geminiErrorDetail,
                            onSignIn: onSignIn
                        )
                        StyleBPoolCardView(
                            snapshot: bundle.antigravity,
                            mode: bundle.preferences.displayMode,
                            showLocalTokens: bundle.preferences.showLocalTokens,
                            scheme: scheme,
                            referenceDate: referenceDate,
                            useLiveRelativeText: useLiveRelativeText,
                            compactLayout: true,
                            isLoading: isRefreshingAntigravity,
                            errorDetail: bundle.antigravityErrorDetail,
                            onSignIn: onSignIn
                        )
                    }
                case .rings:
                    VStack(spacing: 8) {
                        HStack(spacing: 10) {
                            compactPopoverRingCard(bundle.gemini, isLoading: isRefreshingGemini, scheme: scheme)
                            compactPopoverRingCard(bundle.antigravity, isLoading: isRefreshingAntigravity, scheme: scheme)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        if bundle.preferences.showLocalTokens {
                            Text(GQuotaL10n.format(
                                .uiLocalTokensCompactAgyFormat,
                                language: lang,
                                TokenFormatter.formatCompactCount(bundle.antigravity.localTokens.todayTokens),
                                TokenFormatter.formatCompactCount(bundle.antigravity.localTokens.weekTokens)
                            ))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, 4)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(AuroraPalette.containerBackground(for: scheme))
        .environment(\.colorScheme, scheme)
    }

    public static func headerSubtitle(
        for bundle: QuotaSnapshotBundle,
        displayMode: PopoverDisplayMode,
        language: AppLanguage
    ) -> String? {
        if displayMode == .localSummary {
            return nil
        }
        if displayMode == .quotaCards, bundle.allSnapshots.contains(where: { $0.dataSource == .stale }) {
            return GQuotaL10n.string(.popoverSubtitleUsingCachedData, language: language)
        }
        return bundle.accountDisplayLabel
    }

    @ViewBuilder
    private func headerStatusPill(scheme: ColorScheme) -> some View {
        let displayMode = Self.displayMode(
            for: bundle,
            isRefreshingGemini: isRefreshingGemini,
            isRefreshingAntigravity: isRefreshingAntigravity
        )
        let isInitialUpdating = bundle.isSignedIn
            && ((isRefreshingGemini && bundle.gemini.dataSource == .authRequired)
                || (isRefreshingAntigravity && bundle.antigravity.dataSource == .authRequired))
        let hasExpired = bundle.allSnapshots.contains { $0.dataSource == .authRequired }
        let hasParseErr = bundle.allSnapshots.contains { $0.dataSource == .parseError }
        let hasNetworkErr = QuotaErrorFormatter.isNetworkError(bundle.geminiErrorDetail)
            || QuotaErrorFormatter.isNetworkError(bundle.antigravityErrorDetail)

        let badge: (String, Color)? = {
            if isInitialUpdating {
                return (GQuotaL10n.string(.popoverStatusUpdating, language: lang), AuroraPalette.accentColor(for: .gemini))
            }
            if displayMode == .localSummary {
                if isLocalOnlyMode || (bundle.isSignedIn && !bundle.preferences.syncCloudQuotas) {
                    return (GQuotaL10n.string(.popoverStatusLocalOnly, language: lang), DashboardPalette.antigravityTeal)
                }
                return (GQuotaL10n.string(.settingsNotSignedInTitle, language: lang), AuroraPalette.secondaryText(for: scheme))
            }
            if !bundle.isSignedIn && hasExpired {
                return (GQuotaL10n.string(.popoverStatusSignInNeeded, language: lang), AuroraPalette.statusTint(for: .authRequired))
            }
            if displayMode == .signedInOfflineEmpty {
                if hasNetworkErr {
                    return (GQuotaL10n.string(.popoverStatusOffline, language: lang), AuroraPalette.statusTint(for: .stale))
                }
                return (SnapshotDataSource.parseError.badgeText(for: lang), AuroraPalette.statusTint(for: .parseError))
            }
            if hasExpired {
                return (GQuotaL10n.string(.popoverStatusSessionExpired, language: lang), AuroraPalette.statusTint(for: .authRequired))
            }
            if hasParseErr {
                return (SnapshotDataSource.parseError.badgeText(for: lang), AuroraPalette.statusTint(for: .parseError))
            }
            return nil
        }()

        if let (text, tint) = badge {
            HStack(spacing: 4) {
                Circle().fill(tint).frame(width: 5.5, height: 5.5)
                Text(text)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.13)))
        }
    }

    private func accountAuthChip(
        pool: PoolKind,
        isSignedIn: Bool,
        isBusy: Bool,
        title: String,
        scheme: ColorScheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isBusy {
                    PureLoadingSpinner(size: 10, lineWidth: 1.5, tint: AuroraPalette.secondaryText(for: scheme))
                } else {
                    Circle()
                        .fill(isSignedIn
                            ? AuroraPalette.statusTint(for: .accountSession)
                            : AuroraPalette.statusTint(for: .authRequired))
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSignedIn
                        ? AuroraPalette.cardFill(for: scheme)
                        : AuroraPalette.accentColor(for: pool).opacity(0.14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isSignedIn
                                ? AuroraPalette.cardBorder(for: scheme)
                                : AuroraPalette.accentColor(for: pool).opacity(0.45), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private func unauthenticatedCard(scheme: ColorScheme) -> some View {
        VStack(spacing: 10) {
            FourPointSparkleShape()
                .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: scheme))
                .frame(width: 28, height: 28)

            Text(GQuotaL10n.string(.popoverUnauthTitle, language: lang))
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(AuroraPalette.primaryText(for: scheme))

            Text(GQuotaL10n.string(.popoverUnauthBody, language: lang))
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))

            Button(action: onSignIn) {
                Text(GQuotaL10n.string(.uiSignInWithGoogle, language: lang))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(AuroraPalette.primaryGradient(for: .gemini, scheme: scheme))
                    )
            }
            .buttonStyle(.plain)

            if let onEnterLocalOnlyMode {
                Button(action: onEnterLocalOnlyMode) {
                    Text(GQuotaL10n.string(.dashboardSignInGateSkip, language: lang))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.76))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(AuroraPalette.cardFill(for: scheme).opacity(scheme == .dark ? 0.45 : 0.72))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    scheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.12),
                                    lineWidth: 1
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }

    private func signedInOfflineCard(scheme: ColorScheme) -> some View {
        let combinedError = QuotaErrorFormatter.combinedFriendlyError(
            geminiDetail: bundle.geminiErrorDetail,
            antigravityDetail: bundle.antigravityErrorDetail,
            language: lang
        )
        let isNetwork = QuotaErrorFormatter.isNetworkError(bundle.geminiErrorDetail)
            || QuotaErrorFormatter.isNetworkError(bundle.antigravityErrorDetail)
        let summary = localSummary ?? LocalUsagePopoverSummary(
            todayTokens: bundle.antigravity.localTokens.todayTokens,
            weekTokens: bundle.antigravity.localTokens.weekTokens,
            thirtyDayCostUSD: 0,
            cacheHitRate: 0
        )
        let hasLocalTokens = summary.todayTokens > 0 || summary.weekTokens > 0

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AuroraPalette.statusTint(for: .stale).opacity(scheme == .dark ? 0.18 : 0.12))
                        .frame(width: 30, height: 30)
                    Image(systemName: isNetwork ? "wifi.slash" : "exclamationmark.icloud")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AuroraPalette.statusTint(for: .stale))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(GQuotaL10n.string(.uiOfflineBannerTitle, language: lang))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    Text(combinedError ?? GQuotaL10n.string(.uiOfflineBannerDefaultBody, language: lang))
                        .font(.system(size: 11))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(action: onRefresh) {
                HStack(spacing: 5) {
                    if isRefreshing {
                        PureLoadingSpinner(size: 11, tint: AuroraPalette.primaryText(for: scheme))
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    Text(cooldownRemaining > 0 && !isRefreshing
                        ? GQuotaL10n.format(.timeSecondsShortFormat, language: lang, Int(ceil(cooldownRemaining)))
                        : GQuotaL10n.string(.uiRetry, language: lang))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(
                    (!isRefreshing && cooldownRemaining > 0)
                        ? AuroraPalette.secondaryText(for: scheme)
                        : AuroraPalette.primaryText(for: scheme)
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AuroraPalette.trackFill(for: scheme))
                )
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing || cooldownRemaining > 0)

            if bundle.preferences.showLocalTokens && hasLocalTokens {
                Divider()
                    .overlay(AuroraPalette.dividerColor(for: scheme).opacity(0.65))

                HStack(spacing: 8) {
                    localMetricTile(
                        label: GQuotaL10n.string(.popoverLocalToday, language: lang),
                        value: TokenFormatter.formatCompactCount(summary.todayTokens),
                        scheme: scheme
                    )
                    localMetricTile(
                        label: GQuotaL10n.string(.popoverLocalWeek, language: lang),
                        value: TokenFormatter.formatCompactCount(summary.weekTokens),
                        scheme: scheme
                    )
                }
            }

            if let onOpenDashboard {
                Button(action: onOpenDashboard) {
                    Text(GQuotaL10n.string(.popoverOpenFullDashboard, language: lang))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.76))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(AuroraPalette.cardFill(for: scheme).opacity(scheme == .dark ? 0.45 : 0.72))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    scheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.12),
                                    lineWidth: 1
                                )
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }

    private func localOnlySummaryCard(scheme: ColorScheme) -> some View {
        let summary = localSummary ?? LocalUsagePopoverSummary(
            todayTokens: bundle.antigravity.localTokens.todayTokens,
            weekTokens: bundle.antigravity.localTokens.weekTokens,
            thirtyDayCostUSD: 0,
            cacheHitRate: 0
        )

        return VStack(spacing: 10) {
            if needsDirectoryAuth {
                VStack(spacing: 8) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(DashboardPalette.antigravityTeal)

                    Text(GQuotaL10n.string(.dashboardAuthGuideTitle, language: lang))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                        .multilineTextAlignment(.center)

                    Text(GQuotaL10n.string(.dashboardAuthGuideBody, language: lang))
                        .font(.system(size: 11))
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                        .multilineTextAlignment(.center)

                    Button {
                        if let onAuthorizeDirectory {
                            onAuthorizeDirectory()
                        } else {
                            onOpenDashboard?()
                        }
                    } label: {
                        Text(GQuotaL10n.string(.dashboardAuthGuideCTA, language: lang))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(DashboardPalette.antigravityTeal)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DashboardPalette.antigravityTeal)
                    Text(GQuotaL10n.string(.popoverLocalSummaryTitle, language: lang))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                    Spacer()
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    localMetricTile(
                        label: GQuotaL10n.string(.popoverLocalToday, language: lang),
                        value: TokenFormatter.formatCompactCount(summary.todayTokens),
                        scheme: scheme
                    )
                    localMetricTile(
                        label: GQuotaL10n.string(.popoverLocalWeek, language: lang),
                        value: TokenFormatter.formatCompactCount(summary.weekTokens),
                        scheme: scheme
                    )
                    localMetricTile(
                        label: GQuotaL10n.string(.popoverLocal30DCost, language: lang),
                        value: TokenCostEstimator.formatUSD(summary.thirtyDayCostUSD),
                        scheme: scheme
                    )
                    localMetricTile(
                        label: GQuotaL10n.string(.popoverLocalCacheHit, language: lang),
                        value: TokenFormatter.formatPercent(summary.cacheHitRate),
                        scheme: scheme
                    )
                }

                if let onOpenDashboard {
                    Button(action: onOpenDashboard) {
                        Text(GQuotaL10n.string(.popoverOpenFullDashboard, language: lang))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(DashboardPalette.antigravityTeal)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Button(action: (bundle.isSignedIn && !bundle.preferences.syncCloudQuotas) ? onOpenSettings : onSignIn) {
                Text(GQuotaL10n.string(
                    (bundle.isSignedIn && !bundle.preferences.syncCloudQuotas) ? .popoverResumeCloudInSettings : .popoverSignInForCloud,
                    language: lang
                ))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AuroraPalette.primaryText(for: scheme).opacity(0.76))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(AuroraPalette.cardFill(for: scheme).opacity(scheme == .dark ? 0.45 : 0.72))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                scheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.12),
                                lineWidth: 1
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }

    private func localMetricTile(label: String, value: String, scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AuroraPalette.trackFill(for: scheme).opacity(scheme == .dark ? 0.55 : 0.45))
        )
    }

    private func headerIconButtonBackground(scheme: ColorScheme) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(AuroraPalette.cardFill(for: scheme))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
            )
    }

    private func compactPopoverRingCard(_ snapshot: QuotaSnapshot, isLoading: Bool = false, scheme: ColorScheme) -> some View {
        let errorDetail = snapshot.service == .gemini ? bundle.geminiErrorDetail : bundle.antigravityErrorDetail
        let isInitialLoading = isLoading && snapshot.dataSource == .authRequired
        let usesAlignedRingContent = !isInitialLoading && snapshot.dataSource != .authRequired && snapshot.dataSource != .parseError

        return VStack(spacing: 8) {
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

            if isInitialLoading {
                Spacer(minLength: 6)
                VStack(spacing: 8) {
                    PureLoadingSpinner(size: 14, tint: AuroraPalette.secondaryText(for: scheme))
                    Text(GQuotaL10n.string(.uiUpdatingData, language: lang))
                        .font(.system(size: 10.5, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                }
                Spacer(minLength: 6)
            } else if snapshot.dataSource == .authRequired {
                Spacer(minLength: 6)
                VStack(spacing: 6) {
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
                    Button(action: onSignIn) {
                        Text(GQuotaL10n.string(.popoverSignIn, language: lang))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(AuroraPalette.primaryGradient(for: snapshot.service, scheme: scheme))
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 6)
            } else if snapshot.dataSource == .parseError {
                let friendlyError = QuotaErrorFormatter.friendlyMessage(from: errorDetail, language: lang)
                Spacer(minLength: 4)
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(AuroraPalette.statusTint(for: .parseError))
                    Text(friendlyError ?? GQuotaL10n.string(.uiQuotaUnavailableShort, language: lang))
                        .font(.system(size: 10, weight: .medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                }
                Spacer(minLength: 4)
            } else {
                DualConcentricRingMeter(
                    snapshot: snapshot,
                    mode: bundle.preferences.displayMode,
                    scheme: scheme,
                    referenceDate: referenceDate,
                    useLiveRelativeText: useLiveRelativeText,
                    ringDiameter: 96,
                    includesHeader: true,
                    headerFontSize: 12,
                    logoSize: 13,
                    verticalSpacing: 10,
                    isLoading: isLoading
                )
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topTrailing) {
            if !isInitialLoading && !snapshot.dataSource.isHealthy {
                StatusDotPill(source: snapshot.dataSource, compact: true)
                    .padding(.top, 11)
                    .padding(.trailing, 10)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AuroraPalette.cardFill(for: scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AuroraPalette.cardBorder(for: scheme), lineWidth: 1)
                )
        )
    }
}
