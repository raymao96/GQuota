import SwiftUI
import GQuotaCore

/// Menu Bar Popover content (read-only quota viewer with header refresh & settings gear):
/// - Top header with login state, manual refresh cooldown, and Settings gear button (`⌘,`)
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

    public var onRefresh: () -> Void
    public var onSignIn: () -> Void
    public var onSignOut: () -> Void
    public var onAuthorizeDirectory: (() -> Void)?
    public var onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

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
        onRefresh: @escaping () -> Void = {},
        onSignIn: @escaping () -> Void = {},
        onSignOut: @escaping () -> Void = {},
        onAuthorizeDirectory: (() -> Void)? = nil,
        onOpenSettings: @escaping () -> Void = {}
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
        self.onRefresh = onRefresh
        self.onSignIn = onSignIn
        self.onSignOut = onSignOut
        self.onAuthorizeDirectory = onAuthorizeDirectory
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        let scheme = AuroraPalette.resolvedScheme(preference: bundle.preferences.theme, system: systemScheme)
        let ringRatio = PaceCalculator.sparkRingRatio(
            snapshots: bundle.allSnapshots,
            focus: bundle.preferences.menuBarFocus,
            mode: bundle.preferences.displayMode
        )

        VStack(spacing: 10) {
            // Top Header
            HStack(spacing: 8) {
                SparkRingView(
                    ratio: ringRatio,
                    size: 18,
                    foregroundColor: AuroraPalette.primaryText(for: scheme),
                    showTrack: true
                )

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("GQuota")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(AuroraPalette.primaryText(for: scheme))
                        headerStatusPill(scheme: scheme)
                    }
                    if let label = bundle.accountDisplayLabel, !label.isEmpty {
                        Text(label)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(AuroraPalette.secondaryText(for: scheme))
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    Button(action: onRefresh) {
                        HStack(spacing: 4) {
                            if isRefreshing {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .semibold))
                                if cooldownRemaining > 0 {
                                    Text(GQuotaL10n.format(.timeSecondsShortFormat, language: lang, Int(ceil(cooldownRemaining))))
                                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                }
                            }
                        }
                        .foregroundStyle(
                            (!isRefreshing && cooldownRemaining > 0)
                                ? AuroraPalette.secondaryText(for: scheme)
                                : AuroraPalette.primaryText(for: scheme)
                        )
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(minHeight: 24)
                        .background(headerIconButtonBackground(scheme: scheme))
                    }
                    .buttonStyle(.plain)
                    .disabled(isRefreshing || cooldownRemaining > 0)
                    .help(GQuotaL10n.string(.popoverManualRefreshHelp, language: lang))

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

            let isFullyUnauthenticated = !bundle.isSignedIn
                && !bundle.isGeminiSignedIn
                && !bundle.isAntigravitySignedIn
                && bundle.gemini.dataSource == .authRequired
                && bundle.antigravity.dataSource == .authRequired

            // Unified Local Google Web Session Strip (hidden when unauthenticatedCard already shows primary CTA)
            if !isFullyUnauthenticated {
                let anySignedIn = bundle.isSignedIn || bundle.isGeminiSignedIn || bundle.isAntigravitySignedIn
                accountAuthChip(
                    pool: .gemini,
                    isSignedIn: anySignedIn,
                    isBusy: false,
                    title: anySignedIn
                        ? GQuotaL10n.string(.popoverSignOut, language: lang)
                        : GQuotaL10n.string(.uiSignInWithGoogle, language: lang),
                    scheme: scheme,
                    action: anySignedIn ? onSignOut : onSignIn
                )
            }

            if let statusMessage, !statusMessage.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                    Text(statusMessage)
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

            // Main Content Area
            if isFullyUnauthenticated {
                unauthenticatedCard(scheme: scheme)
            } else {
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

    private func headerStatusPill(scheme: ColorScheme) -> some View {
        let isInitialUpdating = bundle.isSignedIn
            && ((isRefreshingGemini && bundle.gemini.dataSource == .authRequired)
                || (isRefreshingAntigravity && bundle.antigravity.dataSource == .authRequired))
        let hasExpired = bundle.allSnapshots.contains { $0.dataSource == .authRequired }
        let hasStale = bundle.allSnapshots.contains { $0.dataSource == .stale }
        let hasParseErr = bundle.allSnapshots.contains { $0.dataSource == .parseError }

        let (text, tint): (String, Color) = {
            if isInitialUpdating {
                return (GQuotaL10n.string(.popoverStatusUpdating, language: lang), AuroraPalette.accentColor(for: .gemini))
            }
            if !bundle.isSignedIn && hasExpired {
                return (GQuotaL10n.string(.popoverStatusSignInNeeded, language: lang), AuroraPalette.statusTint(for: .authRequired))
            }
            if hasExpired {
                return (GQuotaL10n.string(.popoverStatusSessionExpired, language: lang), AuroraPalette.statusTint(for: .authRequired))
            }
            if hasParseErr {
                return (SnapshotDataSource.parseError.badgeText(for: lang), AuroraPalette.statusTint(for: .parseError))
            }
            if hasStale {
                return (SnapshotDataSource.stale.badgeText(for: lang), AuroraPalette.statusTint(for: .stale))
            }
            return (GQuotaL10n.string(.popoverStatusActive, language: lang), AuroraPalette.statusTint(for: .accountSession))
        }()

        return HStack(spacing: 4) {
            Circle().fill(tint).frame(width: 5.5, height: 5.5)
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.13)))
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
                    ProgressView()
                        .controlSize(.mini)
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
                    ProgressView()
                        .controlSize(.small)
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
                Spacer(minLength: 4)
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(AuroraPalette.statusTint(for: .parseError))
                    Text(errorDetail?.isEmpty == false
                        ? errorDetail!
                        : GQuotaL10n.string(.uiQuotaUnavailableShort, language: lang))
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
                    verticalSpacing: 10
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
