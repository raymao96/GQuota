import Foundation
import SwiftUI
import WidgetKit
import AppKit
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
    @Published public var backgroundIntervalMinutes: Double = 5 {
        didSet {
            throttleGuard.updateBackgroundInterval(backgroundIntervalMinutes * 60)
            rescheduleBackgroundTimer()
        }
    }

    public let sessionStore: GoogleSessionStore
    private let snapshotStore: AppGroupSnapshotStore
    private let geminiAdapter: any GeminiQuotaFetching
    private let antigravityAdapter: any AntigravityQuotaFetching
    private let connectRPCClient: any AntigravityConnectRPCFetching
    private let localTokenParser: LocalTokenParser

    private var throttleGuard = RefreshThrottleGuard()
    private var geminiSampler = RollingTrendSampler()
    private var antigravitySampler = RollingTrendSampler()
    private var backgroundTimer: Timer?
    private var cooldownTimer: Timer?
    private var lastConnectRPCSummary: String = "<not probed>"
    private var lastConnectRPCStructure: String?

    private let deviceName: String

    public convenience init(
        sessionStore: GoogleSessionStore = GoogleSessionStore(),
        snapshotStore: AppGroupSnapshotStore = AppGroupSnapshotStore()
    ) {
        self.init(
            sessionStore: sessionStore,
            snapshotStore: snapshotStore,
            geminiAdapter: GeminiWebAdapterV1(sessionStore: sessionStore),
            antigravityAdapter: AntigravityWebAdapterV1(sessionStore: sessionStore),
            connectRPCClient: AntigravityConnectRPCClient(),
            localTokenParser: LocalTokenParser(),
            startSideEffects: true
        )
    }

    init(
        sessionStore: GoogleSessionStore,
        snapshotStore: AppGroupSnapshotStore,
        geminiAdapter: any GeminiQuotaFetching,
        antigravityAdapter: any AntigravityQuotaFetching,
        connectRPCClient: any AntigravityConnectRPCFetching = UnavailableConnectRPCClient(),
        localTokenParser: LocalTokenParser = LocalTokenParser(),
        startSideEffects: Bool = false
    ) {
        self.sessionStore = sessionStore
        self.snapshotStore = snapshotStore
        self.geminiAdapter = geminiAdapter
        self.antigravityAdapter = antigravityAdapter
        self.connectRPCClient = connectRPCClient
        self.localTokenParser = localTokenParser
        self.deviceName = Host.current().localizedName ?? "Mac"
        self.hasAuthorizedLocalDirectory = localTokenParser.hasAuthorizedBookmark

        if let saved = try? snapshotStore.load() {
            let now = Date()
            self.bundle = QuotaSnapshotBundle(
                gemini: StaleEvaluator.applyingStaleIfNeeded(saved.gemini, at: now).withLocalTokens(.zero),
                antigravity: StaleEvaluator.applyingStaleIfNeeded(saved.antigravity, at: now),
                preferences: saved.preferences,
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
                preferences: WidgetPreferences(),
                isSignedIn: false,
                isGeminiSignedIn: false,
                isAntigravitySignedIn: false
            )
        }

        updateMenuBarPresentation()
        if startSideEffects {
            startLocalWatcher()
            rescheduleBackgroundTimer()

            Task {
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

    public func setMenuBarFocus(_ focus: MenuBarPoolFocus) {
        updatePreferences { $0.menuBarFocus = focus }
    }

    public func setShowMenuBarPercentage(_ show: Bool) {
        updatePreferences { $0.showMenuBarPercentage = show }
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
        persistAndNotifyWidgets()
    }

    // MARK: - Unified Local Web Session Auth & Refresh

    public func syncSessionStateOnLaunch() async {
        let hasCookies = await sessionStore.hasActiveSessionCookies()
        await refreshLocalTokensOnly()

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
            persistAndNotifyWidgets()
        }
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
        bundle = QuotaSnapshotBundle(
            gemini: bundle.gemini,
            antigravity: bundle.antigravity,
            preferences: bundle.preferences,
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
            persistAndNotifyWidgets()
        }
    }

    public func signOutGoogle() {
        Task {
            await performSignOutGoogle()
        }
    }

    func performSignOutGoogle() async {
        await sessionStore.signOutAndClearSession()
        throttleGuard.recordAuthRequired()
        let now = Date()
        let nextGemini = QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: deviceName)
        let nextAgy = QuotaSnapshot.unauthenticated(service: .antigravity, now: now, device: deviceName)
            .withLocalTokens(bundle.antigravity.localTokens)

        bundle = QuotaSnapshotBundle(
            gemini: nextGemini,
            antigravity: nextAgy,
            preferences: bundle.preferences,
            isSignedIn: false,
            isGeminiSignedIn: false,
            isAntigravitySignedIn: false,
            geminiErrorDetail: nil,
            antigravityErrorDetail: nil,
            accountDisplayLabel: nil,
            updatedAt: now
        )
        statusMessage = GQuotaL10n.string(.statusSignedOut)
        persistAndNotifyWidgets()
    }

    public func requestManualRefresh() {
        Task {
            await performRefresh(isManual: true)
        }
    }

    func performRefresh(isManual: Bool, bypassCooldown: Bool = false, now: Date = Date()) async {
        guard !isRefreshing else { return }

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
        let dirURL = localTokenParser.resolveDirectoryURL()
        let breakdown = localTokenParser.readBreakdown(from: dirURL, referenceDate: now)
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

            let resolved = self.resolveGeminiSnapshot(outcome: outcome, cliTokens: geminiLocalTokens, now: now)
            let geminiSignedIn = shouldAttemptSignedInProbe && (outcome != nil) && (outcome?.requiresAuth != true)
            let anySignedIn = geminiSignedIn || self.bundle.isAntigravitySignedIn
            self.bundle = QuotaSnapshotBundle(
                gemini: resolved.snapshot,
                antigravity: self.bundle.antigravity,
                preferences: self.bundle.preferences,
                isSignedIn: anySignedIn,
                isGeminiSignedIn: geminiSignedIn,
                isAntigravitySignedIn: self.bundle.isAntigravitySignedIn,
                geminiErrorDetail: resolved.errorDetail,
                antigravityErrorDetail: self.bundle.antigravityErrorDetail,
                accountDisplayLabel: anySignedIn ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
                updatedAt: now
            )
            self.isRefreshingGemini = false
            self.persistAndNotifyWidgets()
        }

        let agyTask = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isRefreshingAntigravity = false }
            let fetched = await self.fetchAntigravityOutcome(
                dirURL: dirURL,
                hasCookiesBefore: hasCookiesBefore,
                shouldAttemptWebFetch: shouldAttemptSignedInProbe,
                previousGemini: previousGemini,
                previousAgy: previousAgy,
                desktopTokens: desktopTokens,
                now: now
            )
            agyOutcome = fetched.outcome
            agyUsedConnectRPC = fetched.usedConnectRPC

            let resolved = self.resolveAntigravitySnapshot(outcome: fetched.outcome, desktopTokens: desktopTokens, now: now)
            let agySignedIn = (shouldAttemptSignedInProbe || fetched.usedConnectRPC) && (fetched.outcome != nil) && (fetched.outcome?.requiresAuth != true)
            let anySignedIn = self.bundle.isGeminiSignedIn || agySignedIn
            self.bundle = QuotaSnapshotBundle(
                gemini: self.bundle.gemini,
                antigravity: resolved.snapshot,
                preferences: self.bundle.preferences,
                isSignedIn: anySignedIn,
                isGeminiSignedIn: self.bundle.isGeminiSignedIn,
                isAntigravitySignedIn: agySignedIn,
                geminiErrorDetail: self.bundle.geminiErrorDetail,
                antigravityErrorDetail: resolved.errorDetail,
                accountDisplayLabel: anySignedIn ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
                updatedAt: now
            )
            self.isRefreshingAntigravity = false
            self.persistAndNotifyWidgets()
        }

        await geminiTask.value
        await agyTask.value

        let resolvedGemini = resolveGeminiSnapshot(outcome: geminiOutcome, cliTokens: geminiLocalTokens, now: now)
        let resolvedAgy = resolveAntigravitySnapshot(outcome: agyOutcome, desktopTokens: desktopTokens, now: now)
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
                statusMessage = GQuotaL10n.string(.statusSessionExpired)
            } else {
                statusMessage = nil
            }
        } else {
            throttleGuard.clearHalt()
            if let geminiErrorDetail, let agyErrorDetail {
                statusMessage = "Gemini: \(geminiErrorDetail) | Antigravity: \(agyErrorDetail)"
            } else if let geminiErrorDetail {
                statusMessage = "Gemini: \(geminiErrorDetail)"
            } else if let agyErrorDetail {
                statusMessage = "Antigravity: \(agyErrorDetail)"
            } else {
                statusMessage = nil
            }
        }

        bundle = QuotaSnapshotBundle(
            gemini: resolvedGemini.snapshot,
            antigravity: resolvedAgy.snapshot,
            preferences: bundle.preferences,
            isSignedIn: anySignedIn,
            isGeminiSignedIn: geminiSignedInNow,
            isAntigravitySignedIn: agySignedInNow,
            geminiErrorDetail: geminiErrorDetail,
            antigravityErrorDetail: agyErrorDetail,
            accountDisplayLabel: anySignedIn ? GQuotaL10n.string(.accountLocalSessionLabel) : nil,
            updatedAt: now
        )
        persistAndNotifyWidgets()
    }

    private func resolveGeminiSnapshot(
        outcome: GeminiWebAdapterV1.FetchOutcome?,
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
        return (outcome.snapshot, outcome.errorDetail)
    }

    private func resolveAntigravitySnapshot(
        outcome: AntigravityWebAdapterV1.FetchOutcome?,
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
        return (outcome.snapshot, outcome.errorDetail)
    }

    private func fetchAntigravityOutcome(
        dirURL: URL,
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
            if localTokenParser.hasAuthorizedBookmark {
                let rpcResult = await connectRPCClient.fetchQuota(
                    directoryURL: dirURL,
                    previousGemini: previousGemini,
                    previousAntigravity: previousAgy,
                    now: now
                )
                if case .success(let geminiPool, let agyPool, let endpointFilename, let structure) = rpcResult,
                   let primaryPool = geminiPool ?? agyPool {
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
            }
            return (webOutcome, false)
        }

        return (nil, false)
    }

    /// Updates local token statistics only from `~/.gemini/antigravity`, strictly never synthesizing quota.
    func refreshLocalTokensOnly(now: Date = Date()) async {
        let dirURL = localTokenParser.resolveDirectoryURL()
        let breakdown = localTokenParser.readBreakdown(from: dirURL, referenceDate: now)
        let desktopTokens = breakdown?.combined ?? bundle.antigravity.localTokens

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
        persistAndNotifyWidgets()
    }

    // MARK: - Sandbox Folder Authorization (Token Counts Only)

    public func authorizeLocalGeminiDirectory() {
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
        let geminiIntercept = geminiAdapter.lastGraphQLInterceptSummary ?? "<no GraphQL intercept yet>"
        let geminiStruct = geminiAdapter.lastRedactedStructure ?? "<no Gemini fetch yet>"

        let agyIntercept = antigravityAdapter.lastInterceptSummary ?? "<no Antigravity intercept yet>"
        let agyHTTP = antigravityAdapter.lastObservedHTTPStatus.map(String.init) ?? "<none>"
        let agyStruct = lastConnectRPCStructure ?? antigravityAdapter.lastRedactedStructure ?? "<no Antigravity fetch yet>"

        let resolvedDir = localTokenParser.resolveDirectoryURL()
        let agyPath = resolvedDir.appendingPathComponent("token_usage_archive_v2.json").path
        let agyExists = FileManager.default.fileExists(atPath: agyPath)

        return """
        GQuota Redacted Diagnostics (Schema v\(QuotaSnapshot.currentSchemaVersion))
        - Google Web Session SignedIn: \(bundle.isSignedIn)
        - Gemini SignedIn: \(bundle.isGeminiSignedIn)
        - Gemini DataSource: \(bundle.gemini.dataSource.rawValue)
        - Gemini Error: \(bundle.geminiErrorDetail ?? "<none>")
        - Gemini GraphQL Intercept: \(geminiIntercept)
        - Gemini Redacted Structure:
        \(geminiStruct)
        - Antigravity SignedIn: \(bundle.isAntigravitySignedIn)
        - Antigravity DataSource: \(bundle.antigravity.dataSource.rawValue)
        - Antigravity Connect-RPC: \(lastConnectRPCSummary)
        - Antigravity HTTP Status: \(agyHTTP)
        - Antigravity Error: \(bundle.antigravityErrorDetail ?? "<none>")
        - Antigravity Web Intercept: \(agyIntercept)
        - Antigravity Redacted Structure:
        \(agyStruct)
        - Local Token Archive Present (Tokens Only): \(agyExists)
        """
    }

    // MARK: - Persistence & Timers

    private func persistAndNotifyWidgets() {
        try? snapshotStore.save(bundle)
        WidgetCenter.shared.reloadAllTimelines()
        updateMenuBarPresentation()
    }

    private func updateMenuBarPresentation() {
        let ratio = PaceCalculator.sparkRingRatio(
            snapshots: bundle.allSnapshots,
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

    var autoRefreshHaltedReasonForTesting: RefreshThrottleGuard.BlockReason? {
        throttleGuard.autoRefreshHaltedReason
    }

    private func startLocalWatcher() {
        localTokenParser.startWatching { [weak self] in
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
