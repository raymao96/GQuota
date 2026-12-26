import Foundation
import SwiftUI
import AppKit
import UserNotifications
import GQuotaCore
import GQuotaUI

@MainActor
public final class QuotaAppViewModel: ObservableObject {
    @Published public private(set) var bundle: QuotaSnapshotBundle
    @Published public private(set) var isRefreshing: Bool = false
    @Published public private(set) var isRefreshingGemini: Bool = false
    @Published public private(set) var isRefreshingAntigravity: Bool = false
    @Published public private(set) var cooldownRemaining: TimeInterval = 0
    @Published public private(set) var statusMessage: String?
    @Published public private(set) var needsDirectoryAuth: Bool = false
    @Published public private(set) var hasAuthorizedLocalDirectory: Bool = false
    @Published public private(set) var menuBarImage: NSImage?
    @Published public private(set) var menuBarPercentageText: String?
    @Published public var selectedDateRange: UsageDateRangeFilter = .thirtyDays
    @Published public var selectedSourceFilter: UsageSourceFilter = .all
    @Published public private(set) var quotaHistorySamples: [QuotaHistorySample] = []
    @Published public private(set) var resetEvents: [QuotaResetEvent] = []
    @Published public private(set) var sessions: [SessionTokenRecord] = []
    @Published public private(set) var dailyBuckets: [DailyUsageBucket] = []
    @Published public private(set) var currentMonthDailyBuckets: [DailyUsageBucket] = []
    @Published public private(set) var monthlyBuckets: [MonthlyUsageBucket] = []
    @Published public private(set) var modelSummaries: [ModelUsageSummary] = []
    @Published public private(set) var projectSummaries: [ProjectUsageSummary] = []
    @Published public private(set) var efficiencyMetrics: DashboardEfficiencyMetrics = .empty
    @Published public private(set) var localSyncStatus: LocalArchiveSyncStatus = .empty
    @Published public private(set) var pricingCatalogStatus: PricingCatalogStatus = PricingCatalogService.shared.status
    @Published public private(set) var webAdapterRulesStatus: WebAdapterRulesStatus = WebAdapterRulesService.shared.status
    @Published public private(set) var isRescanningLocalArchive: Bool = false
    @Published public private(set) var isLocalOnlyMode: Bool = false
    @Published public private(set) var localPopoverSummary: LocalUsagePopoverSummary = LocalUsagePopoverSummary()
    @Published public private(set) var isCloudFolderSyncEnabled: Bool = false
    @Published public private(set) var cloudSyncFolderDisplayPath: String?
    @Published public private(set) var cloudSyncLastSyncedAt: Date?
    @Published public private(set) var cloudSyncErrorMessage: String?
    @Published public private(set) var isSyncingCloudFolder: Bool = false
    @Published public var backgroundIntervalMinutes: Double = 5 {
        didSet {
            throttleGuard.updateBackgroundInterval(backgroundIntervalMinutes * 60)
            rescheduleBackgroundTimer()
        }
    }

    public static let dockIconStyleDefaultsKey = "gquota.dockIconStyle"

    public let sessionStore: GoogleSessionStore
    public let historyStore: UsageHistoryStore
    public let cloudSyncManager: CloudFolderSyncManager
    private let snapshotStore: AppGroupSnapshotStore
    private let userDefaults: UserDefaults
    private let geminiAdapter: any GeminiQuotaFetching
    private let antigravityAdapter: any AntigravityQuotaFetching
    private let connectRPCClient: any AntigravityConnectRPCFetching
    private let localTokenParser: LocalTokenParser
    private let unexpectedResetNotifier: (@Sendable (QuotaResetEvent) -> Void)?

    private var throttleGuard = RefreshThrottleGuard()
    private var geminiSampler = RollingTrendSampler()
    private var antigravitySampler = RollingTrendSampler()
    private var backgroundTimer: Timer?
    private var cooldownTimer: Timer?
    private var pendingSignOutTask: Task<Void, Never>?
    private var lastConnectRPCSummary: String = "<not probed>"
    private var lastConnectRPCStructure: String?
    private var lastTierRedactedStructure: String?

    private let deviceName: String

    public convenience init(
        sessionStore: GoogleSessionStore = GoogleSessionStore(),
        snapshotStore: AppGroupSnapshotStore = AppGroupSnapshotStore(),
        historyStore: UsageHistoryStore = UsageHistoryStore()
    ) {
        self.init(
            sessionStore: sessionStore,
            snapshotStore: snapshotStore,
            historyStore: historyStore,
            geminiAdapter: GeminiWebAdapterV1(sessionStore: sessionStore),
            antigravityAdapter: AntigravityWebAdapterV1(sessionStore: sessionStore),
            connectRPCClient: AntigravityConnectRPCClient(),
            localTokenParser: LocalTokenParser(),
            unexpectedResetNotifier: { event in
                QuotaAppViewModel.dispatchUnexpectedResetNotification(event)
            },
            startSideEffects: true
        )
    }

    init(
        sessionStore: GoogleSessionStore,
        snapshotStore: AppGroupSnapshotStore,
        historyStore: UsageHistoryStore? = nil,
        cloudSyncManager: CloudFolderSyncManager? = nil,
        geminiAdapter: any GeminiQuotaFetching,
        antigravityAdapter: any AntigravityQuotaFetching,
        connectRPCClient: any AntigravityConnectRPCFetching = UnavailableConnectRPCClient(),
        localTokenParser: LocalTokenParser = LocalTokenParser(),
        userDefaults: UserDefaults = .standard,
        unexpectedResetNotifier: (@Sendable (QuotaResetEvent) -> Void)? = nil,
        startSideEffects: Bool = false
    ) {
        self.sessionStore = sessionStore
        self.snapshotStore = snapshotStore
        self.userDefaults = userDefaults
        self.cloudSyncManager = cloudSyncManager ?? CloudFolderSyncManager(userDefaults: userDefaults)
        if let historyStore {
            self.historyStore = historyStore
        } else if let snapshotDir = try? snapshotStore.storageDirectoryURL() {
            self.historyStore = UsageHistoryStore(baseDirectoryURL: snapshotDir.appendingPathComponent("UsageHistory", isDirectory: true))
        } else {
            self.historyStore = UsageHistoryStore()
        }
        self.geminiAdapter = geminiAdapter
        self.antigravityAdapter = antigravityAdapter
        self.connectRPCClient = connectRPCClient
        self.localTokenParser = localTokenParser
        self.unexpectedResetNotifier = unexpectedResetNotifier
        self.deviceName = Host.current().localizedName ?? "Mac"
        let hasBookmark = localTokenParser.hasAuthorizedBookmark
        self.hasAuthorizedLocalDirectory = hasBookmark
        self.needsDirectoryAuth = !hasBookmark
        self.isCloudFolderSyncEnabled = self.cloudSyncManager.isEnabled
        self.cloudSyncFolderDisplayPath = self.cloudSyncManager.friendlyFolderPath
        self.cloudSyncLastSyncedAt = self.cloudSyncManager.lastSyncedAt

        let defaultsDockIcon = userDefaults.string(forKey: Self.dockIconStyleDefaultsKey)
            .flatMap(DockIconStyle.init(rawValue:))

        if let saved = try? snapshotStore.load() {
            let now = Date()
            var restoredPreferences = saved.preferences
            if restoredPreferences.dockIconStyle == .classic, let defaultsDockIcon, defaultsDockIcon != .classic {
                restoredPreferences.dockIconStyle = defaultsDockIcon
            }
            self.bundle = QuotaSnapshotBundle(
                gemini: StaleEvaluator.applyingStaleIfNeeded(saved.gemini, at: now).withLocalTokens(.zero),
                antigravity: StaleEvaluator.applyingStaleIfNeeded(saved.antigravity, at: now),
                preferences: restoredPreferences,
                isSignedIn: saved.isSignedIn,
                isGeminiSignedIn: saved.isGeminiSignedIn,
                isAntigravitySignedIn: saved.isAntigravitySignedIn,
                geminiErrorDetail: saved.geminiErrorDetail,
                antigravityErrorDetail: saved.antigravityErrorDetail,
                accountDisplayLabel: saved.accountDisplayLabel,
                updatedAt: saved.updatedAt
            )
        } else {
            self.bundle = QuotaSnapshotBundle(
                gemini: .unauthenticated(service: .gemini, device: deviceName),
                antigravity: .unauthenticated(service: .antigravity, device: deviceName),
                preferences: WidgetPreferences(dockIconStyle: defaultsDockIcon ?? .classic),
                isSignedIn: false,
                isGeminiSignedIn: false,
                isAntigravitySignedIn: false
            )
        }

        updateMenuBarPresentation()
        reloadDashboardAnalytics()
        if startSideEffects {
            startLocalWatcher()
            rescheduleBackgroundTimer()

            Task {
                async let pricingTask: Void = refreshPricingCatalog()
                async let rulesTask: Void = refreshWebAdapterRules()
                _ = await (pricingTask, rulesTask)
                await syncSessionStateOnLaunch()
            }
        }
    }

    // MARK: - Preferences

    public func setStyle(_ style: WidgetVisualStyle) {
        updatePreferences { $0.style = style }
    }

    public func setTheme(_ theme: ThemePreference) {
        updatePreferences { $0.theme = theme }
    }

    public func setDisplayMode(_ mode: QuotaDisplayMode) {
        updatePreferences { $0.displayMode = mode }
    }

    public func setShowLocalTokens(_ show: Bool) {
        updatePreferences { $0.showLocalTokens = show }
    }

    public func setSyncCloudQuotas(_ enabled: Bool) {
        let wasEnabled = bundle.preferences.syncCloudQuotas
        updatePreferences { $0.syncCloudQuotas = enabled }
        if !enabled {
            statusMessage = nil
            return
        }
        if !wasEnabled && bundle.isSignedIn {
            throttleGuard.clearHalt()
            Task {
                await performRefresh(isManual: true, bypassCooldown: true)
            }
        }
    }

    public func setMenuBarFocus(_ focus: MenuBarPoolFocus) {
        updatePreferences { $0.menuBarFocus = focus }
    }

    public func setShowMenuBarPercentage(_ show: Bool) {
        updatePreferences { $0.showMenuBarPercentage = show }
    }

    public func setNotifyOnUnexpectedReset(_ enabled: Bool) {
        updatePreferences { $0.notifyOnUnexpectedReset = enabled }
        if enabled {
            Self.requestNotificationPermissionIfNeeded()
        }
    }

    public func setShowInDock(_ show: Bool) {
        updatePreferences { $0.showInDock = show }
    }

    public func setDockIconStyle(_ style: DockIconStyle) {
        userDefaults.set(style.rawValue, forKey: Self.dockIconStyleDefaultsKey)
        updatePreferences { $0.dockIconStyle = style }
    }

    public func setDateRange(_ range: UsageDateRangeFilter) {
        selectedDateRange = range
        reloadDashboardAnalytics()
    }

    public func setSourceFilter(_ source: UsageSourceFilter) {
        selectedSourceFilter = source
        reloadDashboardAnalytics()
    }

    public func setSubscriptionPlan(_ plan: SubscriptionPlanPreset, customFeeUSD: Double? = nil) {
        updatePreferences { prefs in
            prefs.selectManualSubscriptionPlan(plan, customFeeUSD: customFeeUSD)
        }
    }

    public func setSubscriptionMonthlyFeeUSD(_ feeUSD: Double) {
        updatePreferences { prefs in
            prefs.setManualCustomMonthlyFeeUSD(feeUSD)
        }
    }

    public func enableAutomaticSubscriptionPlanDetection() {
        updatePreferences { prefs in
            prefs.enableAutomaticSubscriptionPlanDetection()
        }
    }

    private func updatePreferences(_ mutate: (inout WidgetPreferences) -> Void) {
        var prefs = bundle.preferences
        mutate(&prefs)
        bundle = QuotaSnapshotBundle(
            gemini: bundle.gemini,
            antigravity: bundle.antigravity,
            preferences: prefs,
            isSignedIn: bundle.isSignedIn,
            isGeminiSignedIn: bundle.isGeminiSignedIn,
            isAntigravitySignedIn: bundle.isAntigravitySignedIn,
            geminiErrorDetail: bundle.geminiErrorDetail,
            antigravityErrorDetail: bundle.antigravityErrorDetail,
            accountDisplayLabel: bundle.accountDisplayLabel,
            updatedAt: Date()
        )
        persistSnapshotAndUpdateMenuBar()
    }

    // MARK: - Unified Local Web Session Auth & Refresh

    public func syncSessionStateOnLaunch() async {
        let hasCookies = await sessionStore.hasActiveSessionCookies()
        await refreshLocalTokensOnly()
        await syncCloudFolderIfNeeded(force: true)

        guard bundle.preferences.syncCloudQuotas else { return }

        let hadSignedInSnapshot = bundle.isSignedIn || bundle.isGeminiSignedIn || bundle.isAntigravitySignedIn
        if hasCookies || hadSignedInSnapshot {
            await performRefresh(isManual: false)
        } else {
            let now = Date()
            bundle = QuotaSnapshotBundle(
                gemini: QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: deviceName),
                antigravity: QuotaSnapshot.unauthenticated(service: .antigravity, now: now, device: deviceName).withLocalTokens(bundle.antigravity.localTokens),
                preferences: bundle.preferences,
                isSignedIn: false,
                isGeminiSignedIn: false,
                isAntigravitySignedIn: false,
                updatedAt: now
            )
            persistSnapshotAndUpdateMenuBar()
        }
    }

    public func enterLocalOnlyMode() {
        isLocalOnlyMode = true
    }

    public func handleSignInCompleted() {
        Task {
            await performSignInCompleted()
        }
    }

    func performSignInCompleted() async {
        let hasCookies = await sessionStore.hasActiveSessionCookies()
        throttleGuard.clearHalt()
        let now = Date()
        var nextPrefs = bundle.preferences
        if hasCookies {
            isLocalOnlyMode = false
            nextPrefs.syncCloudQuotas = true
        }
        bundle = QuotaSnapshotBundle(
            gemini: bundle.gemini,
            antigravity: bundle.antigravity,
            preferences: nextPrefs,
            isSignedIn: hasCookies,
            isGeminiSignedIn: hasCookies,
            isAntigravitySignedIn: hasCookies,
            geminiErrorDetail: nil,
            antigravityErrorDetail: nil,
            accountDisplayLabel: hasCookies ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
            updatedAt: now
        )
        if hasCookies {
            isRefreshingGemini = true
            isRefreshingAntigravity = true
            await performRefresh(isManual: true, bypassCooldown: true)
        } else {
            persistSnapshotAndUpdateMenuBar()
        }
    }

    public func signOutGoogle() {
        pendingSignOutTask?.cancel()
        pendingSignOutTask = Task {
            await performSignOutGoogle()
        }
    }

    public func waitForPendingSignOut() async {
        await pendingSignOutTask?.value
        pendingSignOutTask = nil
    }

    func performSignOutGoogle() async {
        await sessionStore.signOutAndClearSession()
        throttleGuard.recordAuthRequired()
        lastTierRedactedStructure = nil
        isLocalOnlyMode = false
        let now = Date()
        let nextGemini = QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: deviceName)
        let nextAgy = QuotaSnapshot.unauthenticated(service: .antigravity, now: now, device: deviceName)
            .withLocalTokens(bundle.antigravity.localTokens)

        var nextPrefs = bundle.preferences
        nextPrefs.detectedSubscriptionPlan = nil
        nextPrefs.subscriptionPlanSource = .automatic
        nextPrefs.subscriptionPlan = .googleAIPro
        nextPrefs.subscriptionMonthlyFeeUSD = SubscriptionPlanPreset.googleAIPro.defaultMonthlyFeeUSD

        bundle = QuotaSnapshotBundle(
            gemini: nextGemini,
            antigravity: nextAgy,
            preferences: nextPrefs,
            isSignedIn: false,
            isGeminiSignedIn: false,
            isAntigravitySignedIn: false,
            geminiErrorDetail: nil,
            antigravityErrorDetail: nil,
            accountDisplayLabel: nil,
            updatedAt: now
        )
        statusMessage = GQuotaL10n.string(.statusSignedOut)
        persistSnapshotAndUpdateMenuBar()
    }

    public func requestManualRefresh() {
        Task {
            async let pricingTask: Void = refreshPricingCatalog()
            async let rulesTask: Void = refreshWebAdapterRules()
            _ = await (pricingTask, rulesTask)
            await performRefresh(isManual: true)
        }
    }

    public func refreshWebAdapterRules() async {
        let updated = await WebAdapterRulesService.shared.refreshFromRemoteIfNeeded()
        webAdapterRulesStatus = updated
    }

    public func refreshPricingCatalog() async {
        let previousVersion = pricingCatalogStatus.version
        let updated = await PricingCatalogService.shared.refreshFromRemoteIfConfigured()
        pricingCatalogStatus = updated
        if updated.version != previousVersion {
            localTokenParser.clearCache()
            await refreshLocalTokensOnly(forceRescan: true)
        }
    }

    func performRefresh(isManual: Bool, bypassCooldown: Bool = false, now: Date = Date()) async {
        guard !isRefreshing else { return }
        guard bundle.preferences.syncCloudQuotas else {
            await refreshLocalTokensOnly(now: now, forceRescan: isManual)
            return
        }

        if isManual {
            if !bypassCooldown, case .failure(.manualCooldown(let remaining)) = throttleGuard.canPerformManualRefresh(at: now) {
                cooldownRemaining = remaining
                startCooldownTimer()
                statusMessage = GQuotaL10n.format(.statusCooldownWaitFormat, Int(ceil(remaining)))
                return
            }
            throttleGuard.recordManualRefreshStarted(at: now)
            startCooldownTimer()
        } else {
            guard case .success = throttleGuard.canPerformBackgroundRefresh(at: now) else {
                return
            }
            throttleGuard.recordBackgroundRefreshStarted(at: now)
        }

        isRefreshing = true
        isRefreshingGemini = true
        isRefreshingAntigravity = true
        defer {
            isRefreshing = false
            isRefreshingGemini = false
            isRefreshingAntigravity = false
        }

        // Local files strictly supply Antigravity numeric local token counts only (Gemini web has no local token archive).
        let authorizedDirURL = localTokenParser.resolveAuthorizedDirectoryURL()
        let breakdown = authorizedDirURL.flatMap { localTokenParser.readBreakdown(from: $0, referenceDate: now) }
        let geminiLocalTokens: LocalTokens = .zero
        let desktopTokens = breakdown?.combined ?? .zero

        let hasCookiesBefore = await sessionStore.hasActiveSessionCookies()
        let previousGemini = bundle.gemini
        let previousAgy = bundle.antigravity
        let hadSignedInSnapshot = bundle.isSignedIn || bundle.isGeminiSignedIn || bundle.isAntigravitySignedIn
        let shouldAttemptSignedInProbe = hasCookiesBefore || hadSignedInSnapshot

        var geminiOutcome: GeminiWebAdapterV1.FetchOutcome?
        var agyOutcome: AntigravityWebAdapterV1.FetchOutcome?
        var agyUsedConnectRPC = false

        // Run Gemini and Antigravity concurrently, publishing each pool to the UI as soon as it finishes
        // so Gemini quota renders immediately without waiting for Antigravity fallback timeouts.
        let geminiTask = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isRefreshingGemini = false }
            let outcome: GeminiWebAdapterV1.FetchOutcome? = shouldAttemptSignedInProbe
                ? await self.geminiAdapter.fetchSnapshot(
                    previous: previousGemini,
                    localTokens: geminiLocalTokens,
                    deviceName: self.deviceName,
                    now: now,
                    allowProbeWithoutCookies: !hasCookiesBefore
                )
                : nil
            geminiOutcome = outcome

            let resolved = self.resolveGeminiSnapshot(outcome: outcome, previous: previousGemini, cliTokens: geminiLocalTokens, now: now)
            let geminiSignedIn = shouldAttemptSignedInProbe && (outcome != nil) && (outcome?.requiresAuth != true)
            let anySignedIn = geminiSignedIn || self.bundle.isAntigravitySignedIn
            var nextPrefs = self.bundle.preferences
            if let detected = outcome?.detectedPlan, agyOutcome?.detectedPlan == nil {
                nextPrefs.applyDetectedSubscriptionPlan(detected)
            }
            if let planDiag = outcome?.redactedPlanDiagnostic, (agyOutcome?.redactedPlanDiagnostic == nil && self.lastTierRedactedStructure == nil) {
                self.lastTierRedactedStructure = planDiag
            }
            self.bundle = QuotaSnapshotBundle(
                gemini: resolved.snapshot,
                antigravity: self.bundle.antigravity,
                preferences: nextPrefs,
                isSignedIn: anySignedIn,
                isGeminiSignedIn: geminiSignedIn,
                isAntigravitySignedIn: self.bundle.isAntigravitySignedIn,
                geminiErrorDetail: resolved.errorDetail,
                antigravityErrorDetail: self.bundle.antigravityErrorDetail,
                accountDisplayLabel: anySignedIn ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
                updatedAt: now
            )
            self.isRefreshingGemini = false
            self.persistSnapshotAndUpdateMenuBar()
        }

        let agyTask = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isRefreshingAntigravity = false }
            let fetched = await self.fetchAntigravityOutcome(
                dirURL: authorizedDirURL,
                hasCookiesBefore: hasCookiesBefore,
                shouldAttemptWebFetch: shouldAttemptSignedInProbe,
                previousGemini: previousGemini,
                previousAgy: previousAgy,
                desktopTokens: desktopTokens,
                now: now
            )
            agyOutcome = fetched.outcome
            agyUsedConnectRPC = fetched.usedConnectRPC

            let resolved = self.resolveAntigravitySnapshot(outcome: fetched.outcome, previous: previousAgy, desktopTokens: desktopTokens, now: now)
            let agySignedIn = (shouldAttemptSignedInProbe || fetched.usedConnectRPC) && (fetched.outcome != nil) && (fetched.outcome?.requiresAuth != true)
            let anySignedIn = self.bundle.isGeminiSignedIn || agySignedIn
            var nextPrefs = self.bundle.preferences
            if let detected = fetched.outcome?.detectedPlan {
                nextPrefs.applyDetectedSubscriptionPlan(detected)
            }
            if let planDiag = fetched.outcome?.redactedPlanDiagnostic {
                self.lastTierRedactedStructure = planDiag
            }
            self.bundle = QuotaSnapshotBundle(
                gemini: self.bundle.gemini,
                antigravity: resolved.snapshot,
                preferences: nextPrefs,
                isSignedIn: anySignedIn,
                isGeminiSignedIn: self.bundle.isGeminiSignedIn,
                isAntigravitySignedIn: agySignedIn,
                geminiErrorDetail: self.bundle.geminiErrorDetail,
                antigravityErrorDetail: resolved.errorDetail,
                accountDisplayLabel: anySignedIn ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
                updatedAt: now
            )
            self.isRefreshingAntigravity = false
            self.persistSnapshotAndUpdateMenuBar()
        }

        await geminiTask.value
        await agyTask.value

        let resolvedGemini = resolveGeminiSnapshot(outcome: geminiOutcome, previous: previousGemini, cliTokens: geminiLocalTokens, now: now)
        let resolvedAgy = resolveAntigravitySnapshot(outcome: agyOutcome, previous: previousAgy, desktopTokens: desktopTokens, now: now)
        let geminiErrorDetail = resolvedGemini.errorDetail
        let agyErrorDetail = resolvedAgy.errorDetail

        let hasCookiesAfter = await sessionStore.hasActiveSessionCookies()
        let geminiSignedInNow = (hasCookiesAfter || shouldAttemptSignedInProbe) && (geminiOutcome != nil) && (geminiOutcome?.requiresAuth != true)
        let agySignedInNow = (hasCookiesAfter || shouldAttemptSignedInProbe || agyUsedConnectRPC) && (agyOutcome != nil) && (agyOutcome?.requiresAuth != true)
        let anySignedIn = geminiSignedInNow || agySignedInNow

        let hitRateLimit = (geminiOutcome?.hitRateLimit == true) || (agyOutcome?.hitRateLimit == true)
        if hitRateLimit {
            throttleGuard.recordRateLimited()
            statusMessage = GQuotaL10n.string(.statusRateLimited)
        } else if !anySignedIn {
            throttleGuard.recordAuthRequired()
            if geminiOutcome?.requiresAuth == true || agyOutcome?.requiresAuth == true {
                isLocalOnlyMode = false
                statusMessage = GQuotaL10n.string(.statusSessionExpired)
            } else {
                statusMessage = nil
            }
        } else {
            throttleGuard.clearHalt()
            if let geminiErrorDetail, let agyErrorDetail {
                if geminiErrorDetail == agyErrorDetail {
                    statusMessage = geminiErrorDetail
                } else {
                    statusMessage = "Gemini: \(geminiErrorDetail) | Antigravity: \(agyErrorDetail)"
                }
            } else if let geminiErrorDetail {
                statusMessage = "Gemini: \(geminiErrorDetail)"
            } else if let agyErrorDetail {
                statusMessage = "Antigravity: \(agyErrorDetail)"
            } else {
                statusMessage = nil
            }
        }

        var finalPreferences = bundle.preferences
        if let detectedPlan = agyOutcome?.detectedPlan ?? geminiOutcome?.detectedPlan {
            finalPreferences.applyDetectedSubscriptionPlan(detectedPlan)
        }
        if let planDiag = agyOutcome?.redactedPlanDiagnostic ?? geminiOutcome?.redactedPlanDiagnostic {
            lastTierRedactedStructure = planDiag
        }

        bundle = QuotaSnapshotBundle(
            gemini: resolvedGemini.snapshot,
            antigravity: resolvedAgy.snapshot,
            preferences: finalPreferences,
            isSignedIn: anySignedIn,
            isGeminiSignedIn: geminiSignedInNow,
            isAntigravitySignedIn: agySignedInNow,
            geminiErrorDetail: geminiErrorDetail,
            antigravityErrorDetail: agyErrorDetail,
            accountDisplayLabel: anySignedIn ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
            updatedAt: now
        )
        recordQuotaSampleAndDetectResets(for: bundle, at: now)
        persistSnapshotAndUpdateMenuBar()
    }

    private func resolveGeminiSnapshot(
        outcome: GeminiWebAdapterV1.FetchOutcome?,
        previous: QuotaSnapshot,
        cliTokens: LocalTokens,
        now: Date
    ) -> (snapshot: QuotaSnapshot, errorDetail: String?) {
        guard let outcome else {
            return (
                QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: deviceName).withLocalTokens(cliTokens),
                nil
            )
        }
        if outcome.snapshot.dataSource.isHealthy {
            geminiSampler.record(remainingRatio: outcome.snapshot.fiveHour.remainingRatio, at: now)
            let snapshot = QuotaSnapshot(
                service: .gemini,
                fiveHour: outcome.snapshot.fiveHour,
                weekly: outcome.snapshot.weekly,
                secondaryPool: outcome.snapshot.secondaryPool,
                trendPoints: geminiSampler.remainingTrendPoints,
                localTokens: cliTokens,
                dataSource: outcome.snapshot.dataSource,
                syncedAt: outcome.snapshot.syncedAt,
                sourceDevice: outcome.snapshot.sourceDevice
            )
            return (snapshot, nil)
        }
        let sanitizedDetail = QuotaErrorFormatter.sanitizeForStorage(outcome.errorDetail)
        if !outcome.requiresAuth && outcome.snapshot.dataSource == .parseError && previous.hasUsableQuota {
            return (previous.withDataSource(.stale).withLocalTokens(cliTokens), sanitizedDetail)
        }
        return (outcome.snapshot, sanitizedDetail)
    }

    private func resolveAntigravitySnapshot(
        outcome: AntigravityWebAdapterV1.FetchOutcome?,
        previous: QuotaSnapshot,
        desktopTokens: LocalTokens,
        now: Date
    ) -> (snapshot: QuotaSnapshot, errorDetail: String?) {
        guard let outcome else {
            return (
                QuotaSnapshot.unauthenticated(service: .antigravity, now: now, device: deviceName).withLocalTokens(desktopTokens),
                nil
            )
        }
        if outcome.snapshot.dataSource.isHealthy {
            antigravitySampler.record(remainingRatio: outcome.snapshot.fiveHour.remainingRatio, at: now)
            let snapshot = QuotaSnapshot(
                service: .antigravity,
                fiveHour: outcome.snapshot.fiveHour,
                weekly: outcome.snapshot.weekly,
                secondaryPool: outcome.snapshot.secondaryPool,
                trendPoints: antigravitySampler.remainingTrendPoints,
                localTokens: desktopTokens,
                dataSource: outcome.snapshot.dataSource,
                syncedAt: outcome.snapshot.syncedAt,
                sourceDevice: outcome.snapshot.sourceDevice
            )
            return (snapshot, nil)
        }
        let sanitizedDetail = QuotaErrorFormatter.sanitizeForStorage(outcome.errorDetail)
        if !outcome.requiresAuth && outcome.snapshot.dataSource == .parseError && previous.hasUsableQuota {
            return (previous.withDataSource(.stale).withLocalTokens(desktopTokens), sanitizedDetail)
        }
        return (outcome.snapshot, sanitizedDetail)
    }

    private func fetchAntigravityOutcome(
        dirURL: URL?,
        hasCookiesBefore: Bool,
        shouldAttemptWebFetch: Bool,
        previousGemini: QuotaSnapshot,
        previousAgy: QuotaSnapshot,
        desktopTokens: LocalTokens,
        now: Date
    ) async -> (outcome: AntigravityWebAdapterV1.FetchOutcome?, usedConnectRPC: Bool) {
        // 1. Primary (Cross-Platform macOS + iOS): Antigravity Web Session (`Models & Usage` modal).
        if shouldAttemptWebFetch {
            let webOutcome = await antigravityAdapter.fetchSnapshot(
                previous: previousAgy,
                localTokens: desktopTokens,
                deviceName: deviceName,
                now: now,
                allowProbeWithoutCookies: !hasCookiesBefore
            )
            if webOutcome.snapshot.dataSource.isHealthy || webOutcome.hitRateLimit || webOutcome.requiresAuth {
                return (webOutcome, false)
            }

            // 2. Optional macOS local Connect-RPC fallback if already authorized & running.
            if let dirURL, localTokenParser.hasAuthorizedBookmark {
                let rpcResult = await connectRPCClient.fetchQuota(
                    directoryURL: dirURL,
                    previousGemini: previousGemini,
                    previousAntigravity: previousAgy,
                    now: now
                )
                switch rpcResult {
                case .success(let geminiPool, let agyPool, let endpointFilename, let structure):
                    if let primaryPool = geminiPool ?? agyPool {
                        let secondary: SecondaryPoolQuota? = if geminiPool != nil, let claudePool = agyPool {
                            SecondaryPoolQuota(
                                displayName: "Claude / GPT",
                                fiveHour: claudePool.fiveHour,
                                weekly: claudePool.weekly
                            )
                        } else {
                            nil
                        }
                        lastConnectRPCSummary = "connected(\(endpointFilename))"
                        lastConnectRPCStructure = structure
                        let snap = QuotaSnapshot(
                            service: .antigravity,
                            fiveHour: primaryPool.fiveHour,
                            weekly: primaryPool.weekly,
                            secondaryPool: secondary,
                            trendPoints: previousAgy.trendPoints,
                            localTokens: desktopTokens,
                            dataSource: .localCache,
                            syncedAt: now,
                            sourceDevice: deviceName
                        )
                        return (AntigravityWebAdapterV1.FetchOutcome(snapshot: snap, redactedDiagnostic: structure, errorDetail: nil, hitRateLimit: false, requiresAuth: false), true)
                    }
                    lastConnectRPCSummary = "parse_error(missing_pool)"
                case .notRunning:
                    lastConnectRPCSummary = "not_running"
                case .permissionDenied:
                    lastConnectRPCSummary = "permission_denied"
                case .parseError(let reason, _):
                    lastConnectRPCSummary = "parse_error(\(reason))"
                }
            }
            return (webOutcome, false)
        }

        return (nil, false)
    }

    /// Updates local token statistics only from `~/.gemini/antigravity`, strictly never synthesizing quota.
    func refreshLocalTokensOnly(now: Date = Date(), forceRescan: Bool = false) async {
        guard let dirURL = localTokenParser.resolveAuthorizedDirectoryURL() else {
            hasAuthorizedLocalDirectory = false
            needsDirectoryAuth = true
            localSyncStatus = .empty
            if bundle.antigravity.localTokens != .zero {
                bundle = QuotaSnapshotBundle(
                    gemini: bundle.gemini.withLocalTokens(.zero),
                    antigravity: bundle.antigravity.withLocalTokens(.zero),
                    preferences: bundle.preferences,
                    isSignedIn: bundle.isSignedIn,
                    isGeminiSignedIn: bundle.isGeminiSignedIn,
                    isAntigravitySignedIn: bundle.isAntigravitySignedIn,
                    geminiErrorDetail: bundle.geminiErrorDetail,
                    antigravityErrorDetail: bundle.antigravityErrorDetail,
                    accountDisplayLabel: bundle.accountDisplayLabel,
                    updatedAt: now
                )
            }
            reloadDashboardAnalytics(referenceDate: now)
            persistSnapshotAndUpdateMenuBar()
            return
        }
        let parser = localTokenParser
        let scanResult = await Task.detached(priority: .utility) {
            parser.scanArchive(from: dirURL, referenceDate: now, forceRescan: forceRescan)
        }.value

        let desktopTokens = scanResult.breakdown?.combined ?? bundle.antigravity.localTokens
        localSyncStatus = scanResult.syncStatus

        if !scanResult.sessions.isEmpty || !scanResult.archiveDailyBuckets.isEmpty {
            try? historyStore.saveSessions(
                scanResult.sessions,
                archiveDailyBuckets: scanResult.archiveDailyBuckets,
                referenceDate: now
            )
            await syncCloudFolderIfNeeded(force: false, referenceDate: now)
        }
        reloadDashboardAnalytics(referenceDate: now)

        bundle = QuotaSnapshotBundle(
            gemini: bundle.gemini.withLocalTokens(.zero),
            antigravity: bundle.antigravity.withLocalTokens(desktopTokens),
            preferences: bundle.preferences,
            isSignedIn: bundle.isSignedIn,
            isGeminiSignedIn: bundle.isGeminiSignedIn,
            isAntigravitySignedIn: bundle.isAntigravitySignedIn,
            geminiErrorDetail: bundle.geminiErrorDetail,
            antigravityErrorDetail: bundle.antigravityErrorDetail,
            accountDisplayLabel: bundle.accountDisplayLabel,
            updatedAt: now
        )
        refreshLocalPopoverSummary(referenceDate: now)
        persistSnapshotAndUpdateMenuBar()
    }

    /// Forces a full rescan of local Antigravity archives and refreshes Dashboard state.
    /// When the local directory is not yet authorized, immediately prompts the folder picker.
    public func rescanLocalArchive(force: Bool = true) {
        if localTokenParser.resolveAuthorizedDirectoryURL() == nil {
            hasAuthorizedLocalDirectory = false
            needsDirectoryAuth = true
            authorizeLocalGeminiDirectory()
            return
        }
        guard !isRescanningLocalArchive else { return }
        isRescanningLocalArchive = true
        Task {
            defer { isRescanningLocalArchive = false }
            await refreshLocalTokensOnly(now: Date(), forceRescan: force)
        }
    }

    public func reloadDashboardAnalytics(referenceDate: Date = Date()) {
        let snapshot = historyStore.dashboardAnalyticsSnapshot(
            in: selectedDateRange,
            sourceFilter: selectedSourceFilter,
            currentBundle: bundle,
            referenceDate: referenceDate
        )
        quotaHistorySamples = snapshot.quotaSamples
        resetEvents = snapshot.resetEvents
        sessions = snapshot.sessions
        dailyBuckets = snapshot.dailyBuckets
        currentMonthDailyBuckets = snapshot.currentMonthDailyBuckets
        monthlyBuckets = snapshot.monthlyBuckets
        modelSummaries = snapshot.modelSummaries
        projectSummaries = snapshot.projectSummaries
        efficiencyMetrics = snapshot.efficiencyMetrics
        refreshLocalPopoverSummary(referenceDate: referenceDate)
    }

    private func refreshLocalPopoverSummary(referenceDate: Date = Date()) {
        let thirtyDayMetrics: DashboardEfficiencyMetrics
        if selectedDateRange == .thirtyDays && selectedSourceFilter == .all {
            thirtyDayMetrics = efficiencyMetrics
        } else {
            thirtyDayMetrics = historyStore.dashboardAnalyticsSnapshot(
                in: .thirtyDays,
                sourceFilter: .all,
                referenceDate: referenceDate
            ).efficiencyMetrics
        }
        localPopoverSummary = LocalUsagePopoverSummary(
            todayTokens: bundle.antigravity.localTokens.todayTokens,
            weekTokens: bundle.antigravity.localTokens.weekTokens,
            thirtyDayCostUSD: thirtyDayMetrics.totalEstimatedCostUSD,
            cacheHitRate: thirtyDayMetrics.cacheHitRate
        )
    }

    public func dashboardPresentationData(referenceDate: Date = Date()) -> DashboardPresentationData {
        DashboardPresentationData(
            bundle: bundle,
            selectedRange: selectedDateRange,
            selectedSource: selectedSourceFilter,
            hasAuthorizedLocalDirectory: hasAuthorizedLocalDirectory,
            syncStatus: localSyncStatus,
            efficiency: efficiencyMetrics,
            dailyBuckets: dailyBuckets,
            currentMonthDailyBuckets: currentMonthDailyBuckets,
            monthlyBuckets: monthlyBuckets,
            modelSummaries: modelSummaries,
            projectSummaries: projectSummaries,
            sessions: sessions,
            quotaSamples: quotaHistorySamples,
            resetEvents: resetEvents,
            isRescanning: isRescanningLocalArchive,
            isRefreshingQuota: isRefreshing,
            referenceDate: referenceDate
        )
    }

    public func clearLocalUsageHistory() {
        try? historyStore.clearAll()
        localTokenParser.clearCache()
        localSyncStatus = .empty
        reloadDashboardAnalytics()
    }

    public func exportUsageJSONData() -> Data? {
        try? DiagnosticsExporter.exportUsageJSON(
            range: selectedDateRange,
            efficiency: efficiencyMetrics,
            daily: dailyBuckets,
            models: modelSummaries,
            projects: projectSummaries,
            sessions: sessions
        )
    }

    public func exportUsageCSVString() -> String {
        DiagnosticsExporter.exportUsageCSV(daily: dailyBuckets)
    }

    private func recordQuotaSampleAndDetectResets(for newBundle: QuotaSnapshotBundle, at now: Date) {
        let sample = QuotaHistorySample(bundle: newBundle, timestamp: now)
        let hasAnyQuota = sample.geminiFiveHourRemaining != nil
            || sample.geminiWeeklyRemaining != nil
            || sample.antigravityFiveHourRemaining != nil
            || sample.antigravityWeeklyRemaining != nil
        guard hasAnyQuota else { return }

        let previous = historyStore.latestQuotaSample()
        let events = QuotaResetDetector.detectResets(
            previous: previous,
            current: sample,
            recentResetEvents: resetEvents
        )
        _ = try? historyStore.recordQuotaSample(sample, resetEvents: events)

        if !events.isEmpty {
            if newBundle.preferences.notifyOnUnexpectedReset {
                for event in events where event.kind == .unexpected {
                    unexpectedResetNotifier?(event)
                }
            }
            reloadDashboardAnalytics(referenceDate: now)
            Task {
                await syncCloudFolderIfNeeded(force: true, referenceDate: now)
            }
        } else {
            quotaHistorySamples = historyStore.quotaSamples(in: selectedDateRange, referenceDate: now)
        }
    }

    // MARK: - Cloud Folder Backup & Sync

    public func chooseCloudSyncFolder(provider: CloudFolderSyncManager.CloudSyncProvider = .custom) {
        NSApp.activate(ignoringOtherApps: true)
        let target = CloudFolderSyncManager.defaultPickerDirectoryURL(
            for: provider,
            homeDirectoryURL: LocalTokenParser.realUserHomeDirectoryURL
        )
        let panel = NSOpenPanel()
        switch provider {
        case .iCloudDrive:
            panel.title = GQuotaL10n.string(.settingsCloudBackupPanelTitleICloud)
            panel.message = target.detected
                ? GQuotaL10n.string(.settingsCloudBackupPanelMessage)
                : GQuotaL10n.string(.settingsCloudBackupPanelMessageICloudMissing)
        case .googleDrive:
            panel.title = GQuotaL10n.string(.settingsCloudBackupPanelTitleGoogleDrive)
            panel.message = target.detected
                ? GQuotaL10n.string(.settingsCloudBackupPanelMessage)
                : GQuotaL10n.string(.settingsCloudBackupPanelMessageGoogleDriveMissing)
        case .custom:
            panel.title = GQuotaL10n.string(.settingsCloudBackupPanelTitle)
            panel.message = GQuotaL10n.string(.settingsCloudBackupPanelMessage)
        }
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = target.url
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try cloudSyncManager.saveFolderBookmark(for: url)
            isCloudFolderSyncEnabled = true
            cloudSyncFolderDisplayPath = CloudFolderSyncManager.formatFriendlyPath(for: url.path)
            cloudSyncErrorMessage = nil
            Task {
                await syncCloudFolderIfNeeded(force: true)
            }
        } catch {
            cloudSyncErrorMessage = error.localizedDescription
        }
    }

    public func disableCloudFolderSync() {
        cloudSyncManager.disableSync()
        isCloudFolderSyncEnabled = false
        cloudSyncFolderDisplayPath = nil
        cloudSyncLastSyncedAt = nil
        cloudSyncErrorMessage = nil
    }

    public func syncCloudFolderNow() {
        Task {
            await syncCloudFolderIfNeeded(force: true)
        }
    }

    public func syncCloudFolderIfNeeded(force: Bool, referenceDate: Date = Date()) async {
        guard cloudSyncManager.shouldRunAutoSync(at: referenceDate, force: force) else { return }
        guard !isSyncingCloudFolder else { return }
        isSyncingCloudFolder = true
        defer { isSyncingCloudFolder = false }

        let manager = cloudSyncManager
        let store = historyStore
        let currentBundle = bundle
        do {
            let syncedAt = try await Task.detached(priority: .utility) {
                try manager.syncNow(
                    historyStore: store,
                    currentBundle: currentBundle,
                    referenceDate: referenceDate
                )
            }.value
            isCloudFolderSyncEnabled = true
            cloudSyncFolderDisplayPath = manager.friendlyFolderPath
            cloudSyncLastSyncedAt = syncedAt
            cloudSyncErrorMessage = nil
            reloadDashboardAnalytics(referenceDate: referenceDate)
        } catch {
            cloudSyncErrorMessage = error.localizedDescription
        }
    }

    nonisolated private static func requestNotificationPermissionIfNeeded() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    nonisolated private static func dispatchUnexpectedResetNotification(_ event: QuotaResetEvent) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = GQuotaL10n.format(.notificationUnexpectedResetTitleFormat, event.service.displayName)
            let windowLabel = event.window == .fiveHour
                ? GQuotaL10n.string(.dashboardResetWindow5H)
                : GQuotaL10n.string(.dashboardResetWindowWeek)
            content.body = GQuotaL10n.format(
                .notificationUnexpectedResetBodyFormat,
                event.service.displayName,
                windowLabel,
                TokenFormatter.formatPercent(event.previousRemainingRatio),
                TokenFormatter.formatPercent(event.newRemainingRatio)
            )
            content.sound = .default
            let request = UNNotificationRequest(identifier: "gquota-reset-\(event.id.uuidString)", content: content, trigger: nil)
            center.add(request)
        }
    }

    // MARK: - Sandbox Folder Authorization (Token Counts Only)

    public func authorizeLocalGeminiDirectory() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = GQuotaL10n.string(.openPanelTitle)
        panel.message = GQuotaL10n.string(.openPanelMessage)
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = LocalTokenParser.realUserHomeDirectoryURL.appendingPathComponent(".gemini/antigravity")
        panel.showsHiddenFiles = true

        if panel.runModal() == .OK, let url = panel.url {
            applyAuthorizedDirectorySelection(url)
        }
    }

    func applyAuthorizedDirectorySelection(_ url: URL) {
        do {
            try localTokenParser.saveAuthorizedDirectoryBookmark(for: url)
            hasAuthorizedLocalDirectory = localTokenParser.hasAuthorizedBookmark
            needsDirectoryAuth = false
            statusMessage = nil
            startLocalWatcher()
            Task {
                await refreshLocalTokensOnly()
                await performRefresh(isManual: true, bypassCooldown: true)
            }
        } catch {
            needsDirectoryAuth = true
            statusMessage = GQuotaL10n.format(.statusBookmarkSaveFailedFormat, error.localizedDescription)
        }
    }

    public func buildRedactedDiagnosticReport() -> String {
        DiagnosticsExporter.buildRedactedDiagnosticsReport(context: makeDiagnosticsContext())
    }

    public func buildRedactedDiagnosticsJSONData() -> Data? {
        try? DiagnosticsExporter.buildRedactedDiagnosticsJSON(context: makeDiagnosticsContext())
    }

    private func makeDiagnosticsContext() -> DiagnosticsExporter.DiagnosticsContext {
        let geminiIntercept = geminiAdapter.lastGraphQLInterceptSummary ?? "<no GraphQL intercept yet>"
        let geminiStruct = geminiAdapter.lastRedactedStructure ?? "<no Gemini fetch yet>"

        let agyIntercept = antigravityAdapter.lastInterceptSummary ?? "<no Antigravity intercept yet>"
        let agyHTTP = antigravityAdapter.lastObservedHTTPStatus.map(String.init) ?? "<none>"
        let agyStruct = lastConnectRPCStructure ?? antigravityAdapter.lastRedactedStructure ?? "<no Antigravity fetch yet>"

        let agyExists: Bool
        if let resolvedDir = localTokenParser.resolveAuthorizedDirectoryURL() {
            let agyPath = resolvedDir.appendingPathComponent("token_usage_archive_v2.json").path
            agyExists = FileManager.default.fileExists(atPath: agyPath)
        } else {
            agyExists = false
        }

        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        let build = (info?["CFBundleVersion"] as? String) ?? "1"

        return DiagnosticsExporter.DiagnosticsContext(
            appVersion: version,
            appBuild: build,
            bundle: bundle,
            syncStatus: localSyncStatus,
            recentResetEvents: resetEvents,
            geminiInterceptSummary: geminiIntercept,
            geminiRedactedStructure: geminiStruct,
            agyInterceptSummary: agyIntercept,
            agyHTTPStatus: agyHTTP,
            agyRedactedStructure: agyStruct,
            connectRPCSummary: lastConnectRPCSummary,
            tierRedactedStructure: lastTierRedactedStructure ?? "<none>",
            localArchivePresent: agyExists,
            homeDirectoryPath: LocalTokenParser.realUserHomeDirectoryURL.path
        )
    }

    // MARK: - Persistence & Timers

    private func persistSnapshotAndUpdateMenuBar() {
        try? snapshotStore.save(bundle)
        updateMenuBarPresentation()
    }

    private func updateMenuBarPresentation() {
        let ratio = PaceCalculator.sparkRingRatio(
            snapshots: bundle.preferences.syncCloudQuotas ? bundle.allSnapshots : [],
            focus: bundle.preferences.menuBarFocus,
            mode: bundle.preferences.displayMode
        )
        menuBarImage = SparkRingTemplateRenderer.makeTemplateImage(ratio: ratio)
        menuBarPercentageText = PaceCalculator.menuBarPercentageText(bundle: bundle)
    }

    /// Exposes a synchronous snapshot-update helper for unit tests verifying Menu Bar presentation state.
    func applyBundleForTesting(_ newBundle: QuotaSnapshotBundle) {
        bundle = newBundle
        updateMenuBarPresentation()
    }

    /// Exposes a synchronous cloud-sync presentation helper for UI preview/unit tests.
    func applyCloudSyncStateForTesting(
        isEnabled: Bool,
        folderDisplayPath: String? = nil,
        lastSyncedAt: Date? = nil,
        errorMessage: String? = nil
    ) {
        isCloudFolderSyncEnabled = isEnabled
        cloudSyncFolderDisplayPath = folderDisplayPath
        cloudSyncLastSyncedAt = lastSyncedAt
        cloudSyncErrorMessage = errorMessage
    }

    var autoRefreshHaltedReasonForTesting: RefreshThrottleGuard.BlockReason? {
        throttleGuard.autoRefreshHaltedReason
    }

    private func startLocalWatcher() {
        guard let dirURL = localTokenParser.resolveAuthorizedDirectoryURL() else { return }
        localTokenParser.startWatching(directoryURL: dirURL) { [weak self] in
            Task { @MainActor [weak self] in
                await self?.refreshLocalTokensOnly()
            }
        }
    }

    private func rescheduleBackgroundTimer() {
        backgroundTimer?.invalidate()
        let interval = throttleGuard.backgroundInterval
        backgroundTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.performRefresh(isManual: false)
            }
        }
    }

    private func startCooldownTimer() {
        cooldownTimer?.invalidate()
        cooldownRemaining = throttleGuard.manualCooldownRemaining()
        guard cooldownRemaining > 0 else { return }
        cooldownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let remaining = self.throttleGuard.manualCooldownRemaining()
                self.cooldownRemaining = remaining
                if remaining <= 0 {
                    self.cooldownTimer?.invalidate()
                    self.cooldownTimer = nil
                }
            }
        }
    }
}
