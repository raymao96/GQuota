import XCTest
import SwiftUI
import AppKit
import WebKit
import Network
import GQuotaCore
#if ENABLE_SPARKLE
import Sparkle
#endif
@testable import GQuota

@MainActor
final class GQuotaMacAppTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GQuotaMacTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(atPath: dir.path)
        }
        return dir
    }

    func testPerformRefreshReentrancyGuardPreventsConcurrentExecution() async throws {
        let tempDir = try makeTempDir()
        let adapter = SuspendingGeminiFetcher()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: adapter,
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )

        let firstStarted = XCTestExpectation(description: "First refresh entered adapter")
        adapter.onFetchStarted = { firstStarted.fulfill() }

        let task1 = Task { await vm.performRefresh(isManual: true, bypassCooldown: true) }
        await fulfillment(of: [firstStarted], timeout: 2.0)

        XCTAssertTrue(vm.isRefreshing)
        // Concurrent second call while isRefreshing == true must bail out immediately
        let task2 = Task { await vm.performRefresh(isManual: true, bypassCooldown: true) }
        _ = await task2.value

        XCTAssertEqual(adapter.fetchCount, 1, "Reentrancy guard must block concurrent performRefresh calls")
        XCTAssertTrue(vm.isRefreshing)

        adapter.completeCurrentFetch(with: makeHealthyGeminiOutcome())
        _ = await task1.value

        XCTAssertFalse(vm.isRefreshing, "isRefreshing must return to false once in-flight refresh completes")
        XCTAssertEqual(adapter.fetchCount, 1)
    }

    func testAuthorizeDirectoryBookmarkFailureSurfacesStatusMessage() throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            geminiAdapter: SuspendingGeminiFetcher(),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )

        let nonexistentURL = tempDir.appendingPathComponent("missing-folder-\(UUID().uuidString)", isDirectory: true)
        vm.applyAuthorizedDirectorySelection(nonexistentURL)

        XCTAssertTrue(vm.needsDirectoryAuth)
        XCTAssertNotNil(vm.statusMessage)
        let expectedPrefix = GQuotaL10n.format(.statusBookmarkSaveFailedFormat, "")
        XCTAssertTrue(vm.statusMessage?.hasPrefix(expectedPrefix) == true)
    }

    func testShowMenuBarPercentageToggleAndPersistence() throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            geminiAdapter: SuspendingGeminiFetcher(),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )

        XCTAssertFalse(vm.bundle.preferences.showMenuBarPercentage)
        XCTAssertNil(vm.menuBarPercentageText)

        let now = Date()
        let healthyBundle = QuotaSnapshotBundle(
            gemini: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.78, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
                weekly: QuotaWindow(remainingRatio: 0.64, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
                dataSource: .accountSession,
                syncedAt: now,
                sourceDevice: "TestMac"
            ),
            antigravity: QuotaSnapshot(
                service: .antigravity,
                fiveHour: QuotaWindow(remainingRatio: 0.35, resetAt: now.addingTimeInterval(3600), windowDuration: 18_000),
                weekly: QuotaWindow(remainingRatio: 0.74, resetAt: now.addingTimeInterval(86_400), windowDuration: 604_800),
                dataSource: .accountSession,
                syncedAt: now,
                sourceDevice: "TestMac"
            ),
            preferences: WidgetPreferences(displayMode: .remaining, menuBarFocus: .antigravityFiveHour, showMenuBarPercentage: false),
            isSignedIn: true,
            updatedAt: now
        )
        vm.applyBundleForTesting(healthyBundle)
        XCTAssertNil(vm.menuBarPercentageText)

        vm.setShowMenuBarPercentage(true)
        XCTAssertTrue(vm.bundle.preferences.showMenuBarPercentage)
        XCTAssertEqual(vm.menuBarPercentageText, "35%")
        XCTAssertEqual(try store.load()?.preferences.showMenuBarPercentage, true)

        vm.setDisplayMode(.used)
        XCTAssertEqual(vm.menuBarPercentageText, "65%")

        vm.setMenuBarFocus(.antigravityWeekly)
        XCTAssertEqual(vm.menuBarPercentageText, "26%")

        vm.setMenuBarFocus(.geminiFiveHour)
        XCTAssertEqual(vm.menuBarPercentageText, "22%")

        vm.setMenuBarFocus(.geminiWeekly)
        XCTAssertEqual(vm.menuBarPercentageText, "36%")

        vm.setShowMenuBarPercentage(false)
        XCTAssertNil(vm.menuBarPercentageText)
        XCTAssertEqual(try store.load()?.preferences.showMenuBarPercentage, false)
    }

    func testGeminiWebAdapterConcurrentLoadUsagePageTextDoesNotLeakContinuation() async throws {
        let tempDir = try makeTempDir()
        let adapter = GeminiWebAdapterV1(sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()), postFinishGraceSeconds: 0.5)
        let htmlA = tempDir.appendingPathComponent("pageA.html")
        let htmlB = tempDir.appendingPathComponent("pageB.html")
        try "<html><body><div data-usage='1'><p>5H limit: 80% remaining</p><p>Weekly limit: 60% remaining</p></div></body></html>"
            .write(to: htmlA, atomically: true, encoding: .utf8)
        try "<html><body><div data-usage='1'><p>5H limit: 72% remaining</p><p>Weekly limit: 55% remaining</p></div></body></html>"
            .write(to: htmlB, atomically: true, encoding: .utf8)

        async let firstResult = adapter.loadUsagePageText(url: htmlA)
        await Task.yield()
        async let secondResult = adapter.loadUsagePageText(url: htmlB)

        let (r1, r2) = await (firstResult, secondResult)

        switch r1 {
        case .failure(let err):
            XCTAssertTrue(err is CancellationError || (err as NSError).code == NSURLErrorCancelled)
        case .success:
            break
        }

        switch r2 {
        case .success(let text):
            XCTAssertTrue(text.contains("72%"))
        case .failure(let err):
            XCTFail("Second request should complete cleanly, got error: \(err)")
        }
    }

    func testGeminiWebAdapterInterceptsAsyncGraphQLFetchAndCompletesEarly() async throws {
        let graphqlPayload = """
        )]}'
        {
          "data": {
            "viewer": {
              "rpcs": {
                "getUsageInfo": {
                  "pools": [
                    {
                      "budgetPoolType": "GXU_FIVE_HOURLY",
                      "percentageUsed": 0.25,
                      "gxu": { "windowRefreshesAt": "2026-12-09T12:00:00Z" }
                    },
                    {
                      "budgetPoolType": "GXU_WEEKLY",
                      "percentageUsed": 0,
                      "gxu": { "windowRefreshesAt": "2026-12-15T00:00:00Z" }
                    }
                  ]
                }
              }
            }
          }
        }
        """

        let server = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
            <head><title>Gemini Usage</title></head>
            <body>
              <a href="https://accounts.google.com/SignOutOptions">Sign out</a>
              <div>Loading usage...</div>
              <script>
                setTimeout(() => {
                  fetch('/_/BardChatUi/data/GEMINI_WEB_GRAPHQL/executeQuery', { method: 'POST', body: '{}' });
                }, 40);
              </script>
            </body>
            </html>
            """,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiResponseBody: graphqlPayload
        )
        addTeardownBlock { server.stop() }
        let port = try await server.start()

        let adapter = GeminiWebAdapterV1(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            postFinishGraceSeconds: 6.0
        )
        let usageURL = URL(string: "http://127.0.0.1:\(port)/usage")!
        let start = Date()
        let result = await adapter.loadUsagePageText(url: usageURL)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertLessThan(elapsed, 4.0, "Should complete early once valid GraphQL payload is intercepted rather than waiting full 6s")
        guard case .success(let rawPayload) = result else {
            return XCTFail("Expected intercepted GraphQL payload, got \(result)")
        }
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: rawPayload) else {
            return XCTFail("Expected parsed GraphQL usage from intercepted payload: \(rawPayload)")
        }
        XCTAssertEqual(fh.remainingRatio, 0.75, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 1.0, accuracy: 1e-9)
    }

    func testGeminiWebAdapterStaysSignedInWhenPageHasAccountsLinksAndNoQuotaAfterGrace() async throws {
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let unrelatedGraphQL = #"{"data":{"viewer":{"user":"<redacted>"}}}"#
        let server = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
            <head><title>Gemini</title></head>
            <body>
              <a href="https://accounts.google.com/SignOutOptions">Sign out</a>
              <script>
                setTimeout(() => {
                  fetch('/_/BardChatUi/data/GEMINI_WEB_GRAPHQL/executeQuery', { method: 'POST', body: '{}' });
                }, 40);
              </script>
            </body>
            </html>
            """,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiResponseBody: unrelatedGraphQL
        )
        addTeardownBlock { server.stop() }
        let port = try await server.start()

        let adapter = GeminiWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 0.4)
        let usageURL = URL(string: "http://127.0.0.1:\(port)/usage")!
        let result = await adapter.loadUsagePageText(url: usageURL)

        guard case .success(let rawPayload) = result else {
            return XCTFail("Expected raw payload after grace period, got \(result)")
        }
        let parsed = GeminiQuotaParser.parse(payload: rawPayload)
        if case .parseError = parsed {
            // Expected: non-quota GraphQL response degrades to parseError, NOT .authRequired
        } else {
            XCTFail("Expected .parseError (not .authRequired), got \(parsed)")
        }
        XCTAssertTrue(adapter.lastGraphQLInterceptSummary?.contains("GEMINI_WEB_GRAPHQL/executeQuery") == true)
    }

    func testGeminiWebAdapterJSScriptExcludesSidebarAndChatTranscript() async throws {
        let falsePositiveHTML = """
        <!doctype html>
        <html>
          <head><title>Gemini</title></head>
          <body>
            <bard-sidenav>
              <nav>
                <a href="/app/chat1">5h 50% remaining, week 80% remaining</a>
              </nav>
            </bard-sidenav>
            <aside class="sidebar">5H limit: 15% remaining, Weekly limit: 25% remaining</aside>
            <main role="main">
              <chat-window>
                <user-query><p>Check 5h 50% and week 80%</p></user-query>
                <model-response><p>5H limit: 50% remaining, Weekly limit: 80% remaining</p></model-response>
              </chat-window>
            </main>
          </body>
        </html>
        """

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let delegate = NavigationWaiter()
        webView.navigationDelegate = delegate

        let loadedFalsePositive = XCTestExpectation(description: "WKWebView loaded false-positive fixture")
        delegate.onFinish = { loadedFalsePositive.fulfill() }
        webView.loadHTMLString(falsePositiveHTML, baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loadedFalsePositive], timeout: 5.0)

        let extractedFalsePositive = try await webView.evaluateJavaScript(GeminiWebAdapterV1.usageExtractionScript) as? String ?? ""
        if case .parseError = GeminiQuotaParser.parse(payload: extractedFalsePositive) {
            // Expected: chat & sidebar text excluded -> clean parseError
        } else {
            XCTFail("Expected parseError for chat/sidebar false-positive DOM, got extracted: \(extractedFalsePositive)")
        }

        let validUsageHTML = """
        <!doctype html>
        <html>
          <head><title>Gemini</title></head>
          <body>
            <bard-sidenav><nav>5h 10% remaining, week 10% remaining</nav></bard-sidenav>
            <chat-window><model-response><p>5h 20% remaining, week 20% remaining</p></model-response></chat-window>
            <div role="dialog" aria-label="Usage Quota">
              <p>5H limit: 78% remaining · resets in 2h 14m</p>
              <p>Weekly limit: 64% remaining · resets in 3d 8h</p>
            </div>
          </body>
        </html>
        """

        let loadedValid = XCTestExpectation(description: "WKWebView loaded valid usage fixture")
        delegate.onFinish = { loadedValid.fulfill() }
        webView.loadHTMLString(validUsageHTML, baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loadedValid], timeout: 5.0)

        let extractedValid = try await webView.evaluateJavaScript(GeminiWebAdapterV1.usageExtractionScript) as? String ?? ""
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: extractedValid) else {
            return XCTFail("Expected parsed quota from usage dialog, got: \(extractedValid)")
        }
        XCTAssertEqual(fh.remainingRatio, 0.78, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.64, accuracy: 1e-9)
    }

    func testGoogleSignInOnlyCompletesWhenLandingOnGeminiAfterDidFinish() async throws {
        // 1. Strict landing URL checks: intermediate domains (accounts.google.com, accounts.youtube.com, gds.google.com) must return false
        XCTAssertFalse(GoogleSignInWindowView.isGeminiLandingURL(URL(string: "https://accounts.google.com/ServiceLogin")!))
        XCTAssertFalse(GoogleSignInWindowView.isGeminiLandingURL(URL(string: "https://accounts.google.com/v3/signin/challenge")!))
        XCTAssertFalse(GoogleSignInWindowView.isGeminiLandingURL(URL(string: "https://accounts.youtube.com/accounts/SetSID?ss=1")!))
        XCTAssertFalse(GoogleSignInWindowView.isGeminiLandingURL(URL(string: "https://gds.google.com/web/landing")!))
        XCTAssertTrue(GoogleSignInWindowView.isGeminiLandingURL(URL(string: "https://gemini.google.com/usage")!))
        XCTAssertTrue(GoogleSignInWindowView.isGeminiLandingURL(URL(string: "https://gemini.google.com/app")!))

        // 2. Coordinator must NOT complete during didStart/redirect/didCommit or on accounts.youtube.com didFinish;
        //    must ONLY complete after didFinish on gemini.google.com when active cookies exist.
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        var detectedCount = 0
        let signedInExpectation = XCTestExpectation(description: "Detected signed in only after gemini.google.com didFinish")

        let coordinator = PersistentGoogleWebView.Coordinator(
            sessionStore: sessionStore,
            cookieSettleDelaySeconds: 0.1,
            onURLChange: { _ in },
            onLoadingChange: { _ in },
            onDetectedSignedIn: {
                detectedCount += 1
                signedInExpectation.fulfill()
            }
        )

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: sessionStore.makeWebViewConfiguration())
        let waiter = NavigationWaiter()
        webView.navigationDelegate = waiter

        // Step A: Load accounts.youtube.com/accounts/SetSID -> didFinish must NOT trigger sign-in completion
        let youtubeLoaded = XCTestExpectation(description: "Loaded intermediate youtube SetSID")
        waiter.onFinish = { youtubeLoaded.fulfill() }
        webView.loadHTMLString("<html><body>SetSID</body></html>", baseURL: URL(string: "https://accounts.youtube.com/accounts/SetSID"))
        await fulfillment(of: [youtubeLoaded], timeout: 5.0)
        coordinator.webView(webView, didStartProvisionalNavigation: nil)
        coordinator.webView(webView, didReceiveServerRedirectForProvisionalNavigation: nil)
        coordinator.webView(webView, didCommit: nil)
        coordinator.webView(webView, didFinish: nil)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(detectedCount, 0, "Intermediate accounts.youtube.com must never complete sign-in")

        // Step B: Land on gemini.google.com/usage -> didStart/redirect/didCommit must NOT complete early; only didFinish does
        let geminiLoaded = XCTestExpectation(description: "Loaded gemini.google.com/usage")
        waiter.onFinish = { geminiLoaded.fulfill() }
        webView.loadHTMLString("<html><body>Gemini Usage</body></html>", baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [geminiLoaded], timeout: 5.0)

        coordinator.webView(webView, didStartProvisionalNavigation: nil)
        coordinator.webView(webView, didReceiveServerRedirectForProvisionalNavigation: nil)
        coordinator.webView(webView, didCommit: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(detectedCount, 0, "didStart/redirect/didCommit must not prematurely trigger sign-in completion")

        coordinator.webView(webView, didFinish: nil)
        await fulfillment(of: [signedInExpectation], timeout: 3.0)
        XCTAssertEqual(detectedCount, 1)
    }

    func testAntigravityWebAdapterInterceptsQuotaJSONAndHandlesAuthAndRedactedDiagnostics() async throws {
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-09T09:00:00Z")!

        // 1. Async fetch interception of retrieveUserQuotaSummary JSON
        let quotaPayload = """
        )]}'
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  { "window": "5h", "remainingFraction": 0.88, "resetTime": "2026-12-09T12:00:00Z" },
                  { "window": "weekly", "remainingFraction": 0.72, "resetTime": "2026-12-14T00:00:00Z" }
                ]
              },
              {
                "displayName": "Claude and GPT models",
                "buckets": [
                  { "window": "5h", "remainingFraction": 0.34, "resetTime": "2026-12-09T11:30:00Z" },
                  { "window": "weekly", "remainingFraction": 0.61, "resetTime": "2026-12-15T00:00:00Z" }
                ]
              }
            ]
          }
        }
        """
        let successServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
            <head><title>Antigravity</title></head>
            <body>
              <div>Antigravity Workspace</div>
              <script>
                setTimeout(() => {
                  fetch('/api/v1internal:retrieveUserQuotaSummary', { method: 'POST', body: '{}' });
                }, 40);
              </script>
            </body>
            </html>
            """,
            apiPathSubstring: "retrieveUserQuotaSummary",
            apiResponseBody: quotaPayload
        )
        addTeardownBlock { successServer.stop() }
        let successPort = try await successServer.start()

        let adapter = AntigravityWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 6.0)
        let start = Date()
        let outcome = await adapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(successPort)/")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: LocalTokens(todayTokens: 12_000, weekTokens: 90_000),
            deviceName: "TestMac",
            now: fixedNow
        )
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 4.0)
        XCTAssertFalse(outcome.requiresAuth)
        XCTAssertEqual(outcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(outcome.snapshot.fiveHour.remainingRatio, 0.88, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.remainingRatio, 0.72, accuracy: 1e-9)
        let secondary = try XCTUnwrap(outcome.snapshot.secondaryPool)
        XCTAssertEqual(secondary.displayName, "Claude / GPT")
        XCTAssertEqual(secondary.fiveHour.remainingRatio, 0.34, accuracy: 1e-9)
        XCTAssertEqual(secondary.weekly.remainingRatio, 0.61, accuracy: 1e-9)

        // 2. Non-quota JSON containing PII/secret must degrade to .parseError (requiresAuth == false) with redacted diagnostics
        let unknownPayload = """
        {
          "user": { "email": "sensitive@example.com", "prompt": "secret user prompt" },
          "quota": { "tier": "pro", "status": "unknown_shape" }
        }
        """
        let parseErrServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
            <body>
              <div>Workspace prompt content should never appear in diagnostics</div>
              <script>
                fetch('/api/getQuotaMetadata', { method: 'POST', body: '{}' });
              </script>
            </body>
            </html>
            """,
            apiPathSubstring: "getQuotaMetadata",
            apiResponseBody: unknownPayload
        )
        addTeardownBlock { parseErrServer.stop() }
        let parseErrPort = try await parseErrServer.start()

        let shortGraceAdapter = AntigravityWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 0.4)
        let parseErrOutcome = await shortGraceAdapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(parseErrPort)/")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertFalse(parseErrOutcome.requiresAuth, "Staying on antigravity web page without quota must NOT mark signed out")
        XCTAssertEqual(parseErrOutcome.snapshot.dataSource, .parseError)
        let diag = try XCTUnwrap(parseErrOutcome.redactedDiagnostic)
        XCTAssertTrue(diag.contains("quota"))
        XCTAssertFalse(diag.contains("sensitive@example.com"))
        XCTAssertFalse(diag.contains("secret user prompt"))
        XCTAssertTrue(shortGraceAdapter.lastInterceptSummary?.contains("getQuotaMetadata") == true)

        // 3. HTTP 401 / UNAUTHENTICATED response must return requiresAuth == true
        let unauthServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html><body><script>fetch('/api/retrieveUserQuota', { method: 'POST' });</script></body></html>
            """,
            apiPathSubstring: "retrieveUserQuota",
            apiStatusCode: 401,
            apiResponseBody: #"{"error":{"code":401,"status":"UNAUTHENTICATED"}}"#
        )
        addTeardownBlock { unauthServer.stop() }
        let unauthPort = try await unauthServer.start()

        let unauthOutcome = await adapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(unauthPort)/")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertTrue(unauthOutcome.requiresAuth)
        XCTAssertEqual(unauthOutcome.snapshot.dataSource, .authRequired)
    }

    func testConnectRPCSupportsHttpsPortAndNestedRemainingFraction() async throws {
        let tempDir = try makeTempDir()
        let daemonDir = tempDir.appendingPathComponent("daemon", isDirectory: true)
        try FileManager.default.createDirectory(at: daemonDir, withIntermediateDirectories: true)

        let lsFile = daemonDir.appendingPathComponent("ls_10443.json")
        try #"{"httpPort":10080,"httpsPort":10443,"csrfToken":"tok-https"}"#.write(to: lsFile, atomically: true, encoding: .utf8)

        let transport = MockConnectRPCTransport { url, _, _ in
            if url.scheme == "https" && url.port == 10443 {
                let body = """
                {
                  "response": {
                    "groups": [
                      {
                        "displayName": "Claude and GPT models",
                        "buckets": [
                          { "bucketId": "3p-5h", "window": "5h", "remaining": { "remainingFraction": 0.22, "resetTime": "2026-12-09T09:21:29Z" } },
                          { "bucketId": "3p-weekly", "window": "weekly", "remaining": { "remainingFraction": 0.58, "resetTime": "2026-12-16T04:21:29Z" } }
                        ]
                      }
                    ]
                  }
                }
                """
                return (200, Data(body.utf8))
            }
            throw URLError(.cannotConnectToHost)
        }

        let client = AntigravityConnectRPCClient(transport: transport)
        let now = ISO8601DateFormatter().date(from: "2026-12-09T07:00:00Z")!
        let outcome = await client.fetchQuota(
            directoryURL: tempDir,
            previousGemini: .unauthenticated(service: .gemini, now: now),
            previousAntigravity: .unauthenticated(service: .antigravity, now: now),
            now: now
        )
        guard case .success(_, let aPool, _, _) = outcome else {
            return XCTFail("Expected Connect-RPC HTTPS success, got \(outcome)")
        }
        XCTAssertEqual(aPool?.fiveHour.remainingRatio ?? -1, 0.22, accuracy: 1e-9)
        XCTAssertEqual(aPool?.weekly.remainingRatio ?? -1, 0.58, accuracy: 1e-9)
    }

    func testViewModelUnifiedGoogleWebSessionIndependentPoolErrorsAndSignOut() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let now = ISO8601DateFormatter().date(from: "2026-12-09T09:00:00Z")!

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        let geminiStub = StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: now))
        geminiStub.lastGraphQLInterceptSummary = "intercepted_parsed(https://gemini.google.com/graphql)"
        geminiStub.lastRedactedStructure = #"{"data":{"viewer":"<nested>"}}"#

        let agyStub = StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(now: now))
        agyStub.lastInterceptSummary = "intercepted_parsed(https://antigravity.google.com/rpc)"
        agyStub.lastObservedHTTPStatus = 200
        agyStub.lastRedactedStructure = "- group=Claude and GPT models"

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: geminiStub,
            antigravityAdapter: agyStub,
            startSideEffects: false
        )

        // 1. Before sign-in: both pools are .authRequired
        await vm.performRefresh(isManual: true, bypassCooldown: true, now: now)
        XCTAssertFalse(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.bundle.isGeminiSignedIn)
        XCTAssertFalse(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .authRequired)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)

        // 2. After unified Google Web Sign-In: one pool returning .parseError must NOT affect the other pool or clear isSignedIn
        await setDummyGoogleCookie(on: sessionStore)
        agyStub.outcome = AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .parseError(service: .antigravity, now: now, device: "TestMac"),
            redactedDiagnostic: #"{"quota":"<string>"}"#,
            errorDetail: "No Antigravity quota response intercepted",
            hitRateLimit: false,
            requiresAuth: false
        )
        agyStub.lastInterceptSummary = "no_quota_intercepted endpoints=[https://antigravity.google.com/api [200]]"
        agyStub.lastRedactedStructure = #"{"quota":"<string>"}"#

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: now.addingTimeInterval(10))
        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.bundle.isGeminiSignedIn)
        XCTAssertTrue(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.gemini.fiveHour.remainingRatio, 0.8, accuracy: 1e-9)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .parseError)
        XCTAssertEqual(vm.bundle.antigravityErrorDetail, "No Antigravity quota response intercepted")

        let report = vm.buildRedactedDiagnosticReport()
        XCTAssertTrue(report.contains("Google Web Session SignedIn: true"))
        XCTAssertTrue(report.contains("Gemini GraphQL Intercept"))
        XCTAssertTrue(report.contains("Antigravity Web Intercept: no_quota_intercepted"))
        XCTAssertFalse(report.contains("OAuth Client"))

        // 3. Unified sign-out clears cookies and resets both pools to .authRequired
        await vm.performSignOutGoogle()
        XCTAssertFalse(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.bundle.isGeminiSignedIn)
        XCTAssertFalse(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .authRequired)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)
    }

    func testAntigravityWebAdapterIgnoresSystemEndpoint429And401AndRecordsLandingURL() async throws {
        // 1. Verify JS networkHookScript classifies RotateCookies & telemetry 429/401 as 'endpoint', never 'payload'
        let collector = ScriptMessageCollector()
        let config = WKWebViewConfiguration()
        config.userContentController.add(collector, name: AntigravityWebAdapterV1.messageHandlerName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
        let waiter = NavigationWaiter()
        webView.navigationDelegate = waiter
        let loaded = XCTestExpectation(description: "Loaded stub HTML for Antigravity hook check")
        waiter.onFinish = { loaded.fulfill() }
        webView.loadHTMLString("<html><body>Stub</body></html>", baseURL: URL(string: "https://antigravity.google.com/"))
        await fulfillment(of: [loaded], timeout: 5.0)

        let stubFetchAndRunHook = """
        window.__gquotaAntigravityHookInstalled = false;
        window.fetch = async (url) => {
            const u = String(url);
            const status = u.indexOf('RotateCookies') !== -1 || u.indexOf('play.google.com/log') !== -1 || u.indexOf('ccm/collect') !== -1 ? 429 : 401;
            return {
                url: u,
                status,
                clone() { return { text: async () => '' }; }
            };
        };
        \(AntigravityWebAdapterV1.networkHookScript)
        await window.fetch('https://accounts.google.com/RotateCookies?foo=1');
        await window.fetch('https://play.google.com/log?format=json');
        await window.fetch('https://ogads-pa.clients6.google.com/v1/ads');
        await window.fetch('https://www.google.com/ccm/collect?tid=123');
        await window.fetch('https://waa-pa.clients6.google.com/v1/waa');
        await window.fetch('https://signaler-pa.clients6.google.com/v1/sig');
        await window.fetch('https://antigravity.google.com/unrelated/helper');
        return true;
        """
        _ = try await webView.callAsyncJavaScript(stubFetchAndRunHook, arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(collector.messages.count, 7)
        XCTAssertTrue(collector.messages.allSatisfy { ($0["kind"] as? String) == "endpoint" },
                      "Excluded system endpoints & non-quota 429/401 must never post kind='payload': \(collector.messages)")

        // 2. End-to-end Swift WKScriptMessageHandler ignores RotateCookies 429/401 and still parses retrieveUserQuotaSummary
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-09T09:00:00Z")!

        let quotaPayload = """
        )]}'
        {
          "response": {
            "groups": [
              {
                "displayName": "Claude and GPT models",
                "buckets": [
                  { "window": "5h", "remainingFraction": 0.44, "resetTime": "2026-12-09T11:30:00Z" },
                  { "window": "weekly", "remainingFraction": 0.66, "resetTime": "2026-12-15T00:00:00Z" }
                ]
              }
            ]
          }
        }
        """
        let server = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html><body>
              <script>
                const h = window.webkit.messageHandlers.gquotaAntigravityUsage;
                h.postMessage({ kind: 'payload', url: 'https://accounts.google.com/RotateCookies?hl=en', status: 429, body: 'Too Many Requests' });
                h.postMessage({ kind: 'payload', url: 'https://accounts.google.com/RotateCookies', status: 401, body: '{"error":{"code":401}}' });
                h.postMessage({ kind: 'payload', url: 'https://play.google.com/log', status: 429, body: '' });
                h.postMessage({ kind: 'payload', url: 'https://ogads-pa.clients6.google.com/v1', status: 401, body: '' });
                h.postMessage({ kind: 'payload', url: 'https://www.google.com/ccm/collect', status: 429, body: '' });
                h.postMessage({ kind: 'payload', url: 'https://waa-pa.clients6.google.com/v1', status: 401, body: '' });
                h.postMessage({ kind: 'payload', url: 'https://signaler-pa.clients6.google.com/v1', status: 429, body: '' });
                setTimeout(() => {
                  fetch('/api/v1internal:retrieveUserQuotaSummary', { method: 'POST', body: '{}' });
                }, 50);
              </script>
            </body></html>
            """,
            apiPathSubstring: "retrieveUserQuotaSummary",
            apiResponseBody: quotaPayload
        )
        addTeardownBlock { server.stop() }
        let port = try await server.start()

        let adapter = AntigravityWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 6.0)
        let outcome = await adapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(port)/workspace?secret=token123")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )

        XCTAssertFalse(outcome.hitRateLimit, "RotateCookies 429 must never trigger hitRateLimit")
        XCTAssertFalse(outcome.requiresAuth, "RotateCookies 401 must never trigger requiresAuth")
        XCTAssertEqual(outcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(outcome.snapshot.fiveHour.remainingRatio, 0.44, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.remainingRatio, 0.66, accuracy: 1e-9)
        let summary = try XCTUnwrap(adapter.lastInterceptSummary)
        XCTAssertTrue(summary.contains("landing=http://127.0.0.1:\(port)/workspace"))
        XCTAssertFalse(summary.contains("secret=token123"), "Query string must be stripped from landing URL")
        XCTAssertTrue(summary.contains("https://accounts.google.com/RotateCookies [429]"))
    }

    func testGeminiWebAdapterIgnoresRotateCookiesAndParsesSSRAndExcludesQueryDefinition() async throws {
        // 1. Verify Gemini networkHookScript ignores RotateCookies & telemetry 429/401
        let collector = ScriptMessageCollector()
        let config = WKWebViewConfiguration()
        config.userContentController.add(collector, name: GeminiWebAdapterV1.messageHandlerName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
        let waiter = NavigationWaiter()
        webView.navigationDelegate = waiter
        let loaded = XCTestExpectation(description: "Loaded stub HTML for Gemini hook check")
        waiter.onFinish = { loaded.fulfill() }
        webView.loadHTMLString("<html><body>Stub</body></html>", baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loaded], timeout: 5.0)

        let stubFetchAndRunHook = """
        window.__gquotaNetworkHookInstalled = false;
        window.fetch = async (url) => {
            const u = String(url);
            const status = u.indexOf('RotateCookies') !== -1 ? 429 : 401;
            return {
                url: u,
                status,
                clone() { return { text: async () => '' }; }
            };
        };
        \(GeminiWebAdapterV1.networkHookScript)
        await window.fetch('https://accounts.google.com/RotateCookies?foo=1');
        await window.fetch('https://play.google.com/log');
        await window.fetch('https://signaler-pa.clients6.google.com/v1');
        return true;
        """
        _ = try await webView.callAsyncJavaScript(stubFetchAndRunHook, arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(collector.messages.count, 3)
        XCTAssertTrue(collector.messages.allSatisfy { ($0["kind"] as? String) == "endpoint" })

        // 2. Verify usageExtractionScript ignores expected+querySignature JSON and extracts SSR <script> getUsageInfo
        let queryDefHTML = """
        <!doctype html>
        <html><head><title>Gemini</title></head><body>
          <script type="application/json">
            {"expected":{"queryName":"UsagePageQuery"},"querySignature":"sig_only_def","variables":{"includeUsageLimits":true}}
          </script>
          <main><div>Usage view</div></main>
        </body></html>
        """
        let loadedDef = XCTestExpectation(description: "Loaded query-definition-only page")
        waiter.onFinish = { loadedDef.fulfill() }
        webView.loadHTMLString(queryDefHTML, baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loadedDef], timeout: 5.0)

        let extractedDef = try await webView.evaluateJavaScript(GeminiWebAdapterV1.usageExtractionScript) as? String ?? ""
        XCTAssertFalse(extractedDef.contains("sig_only_def"), "Query definition JSON must be excluded from DOM extraction")
        if case .parseError = GeminiQuotaParser.parse(payload: extractedDef) {
            // Expected
        } else {
            XCTFail("Query definition JSON must not parse as quota or auth error")
        }

        let ssrHTML = """
        <!doctype html>
        <html><head><title>Gemini</title></head><body>
          <script type="application/json">
            {"expected":{"queryName":"UsagePageQuery"},"querySignature":"sig_only_def","variables":{"includeUsageLimits":true}}
          </script>
          <script>
            AF_initDataCallback({
              key: 'ds:usage',
              data: {
                "email": "private@example.com",
                "cookie": "SID=secret",
                "viewer": {
                  "rpcs": {
                    "getUsageInfo": {
                      "pools": [
                        { "budgetPoolType": "GXU_FIVE_HOURLY", "percentageUsed": 0.35, "gxu": { "windowRefreshesAt": "2026-12-09T14:00:00Z" } },
                        { "budgetPoolType": "GXU_WEEKLY", "percentageUsed": 0.12, "gxu": { "windowRefreshesAt": "2026-12-16T00:00:00Z" } }
                      ]
                    }
                  }
                }
              }
            });
          </script>
        </body></html>
        """
        let loadedSSR = XCTestExpectation(description: "Loaded SSR script page")
        waiter.onFinish = { loadedSSR.fulfill() }
        webView.loadHTMLString(ssrHTML, baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loadedSSR], timeout: 5.0)

        let extractedSSR = try await webView.evaluateJavaScript(GeminiWebAdapterV1.usageExtractionScript) as? String ?? ""
        XCTAssertFalse(extractedSSR.contains("private@example.com"), "SSR scanner must never extract email/PII")
        XCTAssertFalse(extractedSSR.contains("SID=secret"), "SSR scanner must never extract cookies/tokens")
        guard case .parsed(let ssrFH, let ssrWK) = GeminiQuotaParser.parse(payload: extractedSSR) else {
            return XCTFail("Expected parsed SSR <script> quota, got: \(extractedSSR)")
        }
        XCTAssertEqual(ssrFH.remainingRatio, 0.65, accuracy: 1e-9)
        XCTAssertEqual(ssrWK.remainingRatio, 0.88, accuracy: 1e-9)

        // 3. End-to-end Swift handler ignores RotateCookies 429/401 and parses subsequent executeQuery
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-09T10:00:00Z")!

        let graphqlPayload = """
        )]}'
        {"data":{"viewer":{"rpcs":{"getUsageInfo":{"pools":[
          {"budgetPoolType":"GXU_FIVE_HOURLY","percentageUsed":0.18,"gxu":{"windowRefreshesAt":"2026-12-09T14:00:00Z"}},
          {"budgetPoolType":"GXU_WEEKLY","percentageUsed":0.05,"gxu":{"windowRefreshesAt":"2026-12-16T00:00:00Z"}}
        ]}}}}}
        """
        let server = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html><body>
              <script>
                const h = window.webkit.messageHandlers.gquotaUsage;
                h.postMessage({ kind: 'payload', url: 'https://accounts.google.com/RotateCookies', status: 429, body: '' });
                h.postMessage({ kind: 'payload', url: 'https://accounts.google.com/RotateCookies', status: 401, body: '' });
                setTimeout(() => {
                  fetch('/_/BardChatUi/data/GEMINI_WEB_GRAPHQL/executeQuery', { method: 'POST', body: '{}' });
                }, 50);
              </script>
            </body></html>
            """,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiResponseBody: graphqlPayload
        )
        addTeardownBlock { server.stop() }
        let port = try await server.start()

        let adapter = GeminiWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 6.0)
        let loadResult = await adapter.loadUsagePageText(url: URL(string: "http://127.0.0.1:\(port)/usage?hl=zh-TW")!)
        guard case .success(let rawPayload) = loadResult else {
            return XCTFail("Expected success after ignoring RotateCookies, got \(loadResult)")
        }
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: rawPayload, now: fixedNow) else {
            return XCTFail("Expected parsed Gemini quota, got \(rawPayload)")
        }
        XCTAssertEqual(fh.remainingRatio, 0.82, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.95, accuracy: 1e-9)
        let summary = try XCTUnwrap(adapter.lastGraphQLInterceptSummary)
        XCTAssertTrue(summary.contains("landing=http://127.0.0.1:\(port)/usage"))
        XCTAssertFalse(summary.contains("hl=zh-TW"))
        XCTAssertTrue(summary.contains("https://accounts.google.com/RotateCookies [429]"))
    }

    func testGeminiWebAdapterSingleActiveExecuteQueryFallbackCases() async throws {
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-09T10:00:00Z")!

        let pageWithExpectedQueryDef = """
        <!doctype html>
        <html>
          <head><title>Gemini Usage</title></head>
          <body>
            <script type="application/json">
              {"expected":{"queryName":"OtherQuery"},"querySignature":"sig_other","variables":{"foo":"bar"}}
            </script>
            <script type="application/json">
              {"expected":{"queryName":"UsagePageQuery","surface":"GEMINI_USAGE_SETTINGS_UPGRADE_BANNER"},"querySignature":"sig_usage_r9","variables":{"includeUsageLimits":true,"surface":"GEMINI_USAGE_SETTINGS_UPGRADE_BANNER"}}
            </script>
            <main><div>Loading usage...</div></main>
          </body>
        </html>
        """

        // Case A: Single active GET executeQuery succeeds using extracted querySignature & variables
        let validGraphQL = """
        )]}'
        {"data":{"viewer":{"rpcs":{"getUsageInfo":{"pools":[
          {"budgetPoolType":"GXU_FIVE_HOURLY","percentageUsed":0.40,"gxu":{"windowRefreshesAt":"2026-12-09T14:00:00Z"}},
          {"budgetPoolType":"GXU_WEEKLY","percentageUsed":0.10,"gxu":{"windowRefreshesAt":"2026-12-16T00:00:00Z"}}
        ]}}}}}
        """
        let serverA = try LocalWebStubServer(
            htmlBody: pageWithExpectedQueryDef,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiResponseBody: validGraphQL
        )
        addTeardownBlock { serverA.stop() }
        let portA = try await serverA.start()

        let adapterA = GeminiWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 2.0,
            activeFallbackWaitSeconds: 0.15,
            allowLoopbackFallbackForTesting: true
        )
        let outcomeA = await adapterA.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(portA)/usage?source=menu")!,
            previous: .unauthenticated(service: .gemini, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(serverA.apiRequestCount, 1, "Active executeQuery fallback must send exactly 1 request")
        let reqA = try XCTUnwrap(serverA.capturedAPIRequestLines.first)
        XCTAssertTrue(reqA.hasPrefix("GET /_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery?"))
        XCTAssertTrue(reqA.contains("querySignature=sig_usage_r9"))
        XCTAssertTrue(reqA.contains("includeUsageLimits"))
        XCTAssertFalse(outcomeA.requiresAuth)
        XCTAssertFalse(outcomeA.hitRateLimit)
        XCTAssertEqual(outcomeA.snapshot.dataSource, .accountSession)
        XCTAssertEqual(outcomeA.snapshot.fiveHour.remainingRatio, 0.60, accuracy: 1e-9)
        XCTAssertEqual(outcomeA.snapshot.weekly.remainingRatio, 0.90, accuracy: 1e-9)

        // Case B: Active executeQuery returns HTTP 200 with unparseable structure -> keep isSignedIn=true, redact response skeleton, record status + landing
        let serverB = try LocalWebStubServer(
            htmlBody: pageWithExpectedQueryDef,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiResponseBody: #"{"data":{"viewer":{"unexpectedQuotaField":{"value":42,"email":"secret@example.com"}}}}"#
        )
        addTeardownBlock { serverB.stop() }
        let portB = try await serverB.start()

        let adapterB = GeminiWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 2.0,
            activeFallbackWaitSeconds: 0.15,
            allowLoopbackFallbackForTesting: true
        )
        let outcomeB = await adapterB.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(portB)/usage?token=abc")!,
            previous: .unauthenticated(service: .gemini, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(serverB.apiRequestCount, 1)
        XCTAssertFalse(outcomeB.requiresAuth, "Unparseable active executeQuery 200 must keep isSignedIn = true")
        XCTAssertFalse(outcomeB.hitRateLimit)
        XCTAssertEqual(outcomeB.snapshot.dataSource, .parseError)
        let diagB = try XCTUnwrap(outcomeB.redactedDiagnostic)
        XCTAssertTrue(diagB.contains("unexpectedQuotaField"))
        XCTAssertFalse(diagB.contains("secret@example.com"))
        XCTAssertFalse(diagB.contains("querySignature"), "Preloaded expected JSON must not overwrite response diagnostic skeleton")
        let summaryB = try XCTUnwrap(adapterB.lastGraphQLInterceptSummary)
        XCTAssertTrue(summaryB.contains("http=200"))
        XCTAssertTrue(summaryB.contains("landing=http://127.0.0.1:\(portB)/usage"))
        XCTAssertFalse(summaryB.contains("token=abc"))

        // Case C: Active executeQuery returns HTTP 401 -> requiresAuth = true (single request)
        let serverC = try LocalWebStubServer(
            htmlBody: pageWithExpectedQueryDef,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiStatusCode: 401,
            apiResponseBody: #"{"error":"unauthorized"}"#
        )
        addTeardownBlock { serverC.stop() }
        let portC = try await serverC.start()

        let adapterC = GeminiWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 2.0,
            activeFallbackWaitSeconds: 0.15,
            allowLoopbackFallbackForTesting: true
        )
        let outcomeC = await adapterC.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(portC)/usage")!,
            previous: .unauthenticated(service: .gemini, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(serverC.apiRequestCount, 1)
        XCTAssertTrue(outcomeC.requiresAuth)
        XCTAssertFalse(outcomeC.hitRateLimit)
        XCTAssertEqual(outcomeC.snapshot.dataSource, .authRequired)

        // Case D: Active executeQuery returns HTTP 429 -> hitRateLimit = true, single request (no retry)
        let serverD = try LocalWebStubServer(
            htmlBody: pageWithExpectedQueryDef,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiStatusCode: 429,
            apiResponseBody: "Too Many Requests"
        )
        addTeardownBlock { serverD.stop() }
        let portD = try await serverD.start()

        let adapterD = GeminiWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 2.0,
            activeFallbackWaitSeconds: 0.15,
            allowLoopbackFallbackForTesting: true
        )
        let outcomeD = await adapterD.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(portD)/usage")!,
            previous: .unauthenticated(service: .gemini, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(serverD.apiRequestCount, 1, "Must NEVER retry after 429")
        XCTAssertTrue(outcomeD.hitRateLimit)
        XCTAssertFalse(outcomeD.requiresAuth)
    }

    func testGoogleSignInInterstitialRedirectRespectsCookiesAndMaxCap() async throws {
        // 1. Interstitial URL classification covers post-sign-in prompts while excluding 2FA/Passkey & Gemini landing
        XCTAssertTrue(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://gds.google.com/web/chip?hl=zh-TW")!))
        XCTAssertTrue(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://myaccount.google.com/interstitials/birthday")!))
        XCTAssertTrue(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://accounts.google.com/interstitial")!))
        XCTAssertTrue(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://accounts.google.com/addrecovery")!))
        XCTAssertTrue(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://accounts.google.com/recoveryoptions")!))
        XCTAssertTrue(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://accounts.google.com/speedbump")!))

        XCTAssertFalse(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://accounts.google.com/v3/signin/challenge/pk")!))
        XCTAssertFalse(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://accounts.google.com/v3/signin/challenge/totp")!))
        XCTAssertFalse(PersistentGoogleWebView.Coordinator.isPostSignInInterstitialURL(URL(string: "https://gemini.google.com/usage")!))

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        var redirectedURLs: [URL] = []
        var detectedCount = 0
        let signedInExpectation = XCTestExpectation(description: "Completes sign-in after landing on gemini.google.com/usage")

        let coordinator = PersistentGoogleWebView.Coordinator(
            sessionStore: sessionStore,
            cookieSettleDelaySeconds: 0.05,
            onURLChange: { _ in },
            onLoadingChange: { _ in },
            onDetectedSignedIn: {
                detectedCount += 1
                signedInExpectation.fulfill()
            },
            onRedirectToGeminiUsage: { target in
                redirectedURLs.append(target)
            }
        )

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: sessionStore.makeWebViewConfiguration())
        let waiter = NavigationWaiter()
        webView.navigationDelegate = waiter

        // 2. Without active session cookies: neither interstitials nor 2FA/Passkey pages should be redirected
        let loadNoCookiesChip = XCTestExpectation(description: "Loaded gds chip without cookies")
        waiter.onFinish = { loadNoCookiesChip.fulfill() }
        webView.loadHTMLString("<html><body>Chip</body></html>", baseURL: URL(string: "https://gds.google.com/web/chip"))
        await fulfillment(of: [loadNoCookiesChip], timeout: 5.0)
        coordinator.webView(webView, didCommit: nil)
        coordinator.webView(webView, didFinish: nil)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(redirectedURLs.isEmpty, "Must not redirect away from gds.google.com when session cookies are absent")
        XCTAssertEqual(coordinator.interstitialRedirectCount, 0)

        let loadPasskey = XCTestExpectation(description: "Loaded Passkey challenge without cookies")
        waiter.onFinish = { loadPasskey.fulfill() }
        webView.loadHTMLString("<html><body>Passkey</body></html>", baseURL: URL(string: "https://accounts.google.com/v3/signin/challenge/pk"))
        await fulfillment(of: [loadPasskey], timeout: 5.0)
        coordinator.webView(webView, didCommit: nil)
        coordinator.webView(webView, didFinish: nil)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(redirectedURLs.isEmpty, "Must never interfere with 2FA/Passkey pages")
        XCTAssertEqual(detectedCount, 0)

        // 3. With active session cookies: redirects interstitials to gemini.google.com/usage up to max 2 times
        await setDummyGoogleCookie(on: sessionStore)

        let loadChipWithCookies = XCTestExpectation(description: "Loaded gds.google.com/web/chip with cookies")
        waiter.onFinish = { loadChipWithCookies.fulfill() }
        webView.loadHTMLString("<html><body>Add phone</body></html>", baseURL: URL(string: "https://gds.google.com/web/chip"))
        await fulfillment(of: [loadChipWithCookies], timeout: 5.0)
        coordinator.webView(webView, didFinish: nil)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(redirectedURLs, [PersistentGoogleWebView.Coordinator.geminiUsageURL])
        XCTAssertEqual(coordinator.interstitialRedirectCount, 1)

        let loadMyAccountInterstitial = XCTestExpectation(description: "Loaded myaccount interstitial with cookies")
        waiter.onFinish = { loadMyAccountInterstitial.fulfill() }
        webView.loadHTMLString("<html><body>Interstitial</body></html>", baseURL: URL(string: "https://myaccount.google.com/interstitials/birthday"))
        await fulfillment(of: [loadMyAccountInterstitial], timeout: 5.0)
        coordinator.webView(webView, didFinish: nil)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(redirectedURLs.count, 2)
        XCTAssertEqual(coordinator.interstitialRedirectCount, 2)

        // 3rd interstitial must be ignored due to maxInterstitialRedirects == 2
        let loadSpeedbump = XCTestExpectation(description: "Loaded speedbump beyond cap")
        waiter.onFinish = { loadSpeedbump.fulfill() }
        webView.loadHTMLString("<html><body>Speedbump</body></html>", baseURL: URL(string: "https://accounts.google.com/speedbump"))
        await fulfillment(of: [loadSpeedbump], timeout: 5.0)
        coordinator.webView(webView, didFinish: nil)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(redirectedURLs.count, 2, "Must enforce max 2 interstitial redirects per sign-in")
        XCTAssertEqual(coordinator.interstitialRedirectCount, 2)

        // Landing on gemini.google.com/usage afterwards completes sign-in cleanly
        let loadGeminiUsage = XCTestExpectation(description: "Loaded gemini.google.com/usage")
        waiter.onFinish = { loadGeminiUsage.fulfill() }
        webView.loadHTMLString("<html><body>Usage</body></html>", baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loadGeminiUsage], timeout: 5.0)
        coordinator.webView(webView, didFinish: nil)
        await fulfillment(of: [signedInExpectation], timeout: 3.0)
        XCTAssertEqual(detectedCount, 1)
    }

    func testAntigravityWebAdapterExpandedRPCKeywordsSkeletonNavAndErrorDetail() async throws {
        // 1. Verify JS networkHookScript classifies expanded aicode.clients6.google.com quota endpoints as 'payload'
        //    and non-quota $rpc endpoints (e.g. GetMendelFlags) as 'rpc_diagnostic'
        let collector = ScriptMessageCollector()
        let config = WKWebViewConfiguration()
        config.userContentController.add(collector, name: AntigravityWebAdapterV1.messageHandlerName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
        let waiter = NavigationWaiter()
        webView.navigationDelegate = waiter
        let loaded = XCTestExpectation(description: "Loaded stub HTML for Antigravity RPC hook check")
        waiter.onFinish = { loaded.fulfill() }
        webView.loadHTMLString("<html><body>Stub</body></html>", baseURL: URL(string: "https://antigravity.google.com/"))
        await fulfillment(of: [loaded], timeout: 5.0)

        let stubFetchAndRunHook = """
        window.__gquotaAntigravityHookInstalled = false;
        window.fetch = async (url) => {
            const u = String(url);
            const body = u.indexOf('FetchAvailableModels') !== -1
                ? '{"models":{"claude-sonnet":{"quotaInfo":{"remainingFraction":0.6,"resetTime":"2026-12-10T18:00:00Z"}}}}'
                : '{"flags":{"enableFeature":true}}';
            return {
                url: u,
                status: 200,
                clone() { return { text: async () => body }; }
            };
        };
        \(AntigravityWebAdapterV1.networkHookScript)
        await window.fetch('https://aicode.clients6.google.com/$rpc/google.internal.cloud.code.v1internal.CodeAssistService/FetchAvailableModels');
        await window.fetch('https://aicode.clients6.google.com/$rpc/google.internal.cloud.code.v1internal.ExperimentsService/GetMendelFlags');
        await window.fetch('https://antigravity.google.com/$rpc/antigravity.v1.UserService/GetCredits');
        return true;
        """
        _ = try await webView.callAsyncJavaScript(stubFetchAndRunHook, arguments: [:], in: nil, contentWorld: .page)
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(collector.messages.count, 3)
        XCTAssertEqual(collector.messages[0]["kind"] as? String, "payload")
        XCTAssertEqual(collector.messages[1]["kind"] as? String, "rpc_diagnostic")
        XCTAssertEqual(collector.messages[2]["kind"] as? String, "payload")

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T09:00:00Z")!

        // 2. In-page button click ("Models") triggers fetchAvailableModels without hitting /settings
        let fetchModelsPayload = """
        {
          "models": {
            "claude-3-7-sonnet": {
              "displayName": "Claude 3.7 Sonnet",
              "window": "5h",
              "quotaInfo": {
                "remainingFraction": 0.52,
                "resetTime": "2026-12-10T13:00:00Z"
              }
            }
          }
        }
        """
        let inPageClickServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html><body>
              <nav>
                <button type="button" onclick="fetch('/$rpc/aicode.clients6.google.com/FetchAvailableModels', { method: 'POST' })">Models</button>
              </nav>
            </body></html>
            """,
            apiPathSubstring: "FetchAvailableModels",
            apiResponseBody: fetchModelsPayload
        )
        addTeardownBlock { inPageClickServer.stop() }
        let clickPort = try await inPageClickServer.start()

        let clickAdapter = AntigravityWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 3.0,
            homeWaitBeforeSettingsNavSeconds: 0.1,
            settingsNavWaitSeconds: 1.5,
            allowLoopbackSettingsNavigationForTesting: true
        )
        let clickOutcome = await clickAdapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(clickPort)/")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(inPageClickServer.settingsPageRequestCount, 0, "In-page button click must not trigger fallback /settings reload")
        XCTAssertEqual(clickOutcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(clickOutcome.snapshot.fiveHour.remainingRatio, 0.52, accuracy: 1e-9)
        XCTAssertTrue(clickAdapter.lastInterceptSummary?.contains("models") == true)

        // 3. In-place polling without reloading /settings when no quota response appears:
        //    - Records non-quota $rpc (GetMendelFlags) redacted JSON key skeleton
        //    - Collects only allowlisted static nav items (excluding project names and personal emails)
        //    - Does NOT reload /settings and does NOT overwrite errorDetail with "HTTP 200"
        let noQuotaFallbackServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html><body>
              <nav>
                <a href="/project/secret">SecretClientProjectAlpha</a>
                <a href="/docs">Docs</a>
                <span>owner@secret-corp.example</span>
              </nav>
              <aside>
                <button type="button">Preferences</button>
                <button type="button">PrivateRepoXYZ</button>
              </aside>
              <div>No quota counters rendered yet</div>
              <script>
                fetch('/$rpc/google.internal.cloud.code.v1internal.ExperimentsService/GetMendelFlags', { method: 'POST' });
              </script>
            </body></html>
            """,
            apiPathSubstring: "GetMendelFlags",
            apiResponseBody: #"{"flags":{"rolloutTier":"enterprise_secret","maxTokens":4096},"userEmail":"leaked@example.com"}"#
        )
        addTeardownBlock { noQuotaFallbackServer.stop() }
        let fallbackPort = try await noQuotaFallbackServer.start()

        let fallbackAdapter = AntigravityWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 0.6,
            homeWaitBeforeSettingsNavSeconds: 0.1,
            settingsNavWaitSeconds: 0.3,
            allowLoopbackSettingsNavigationForTesting: true
        )
        let fallbackOutcome = await fallbackAdapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(fallbackPort)/")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(noQuotaFallbackServer.settingsPageRequestCount, 0, "Must poll in-place without reloading /settings")
        XCTAssertFalse(fallbackOutcome.requiresAuth)
        XCTAssertEqual(fallbackOutcome.snapshot.dataSource, .parseError)
        XCTAssertEqual(fallbackOutcome.errorDetail, "No Antigravity quota response intercepted", "HTTP 200 must never overwrite errorDetail")
        XCTAssertNotEqual(fallbackOutcome.errorDetail, "HTTP 200")

        let diag = try XCTUnwrap(fallbackOutcome.redactedDiagnostic)
        XCTAssertTrue(diag.contains("GetMendelFlags"))
        XCTAssertTrue(diag.contains("flags"))
        XCTAssertTrue(diag.contains("rolloutTier"))
        XCTAssertFalse(diag.contains("enterprise_secret"))
        XCTAssertFalse(diag.contains("leaked@example.com"))

        let summary = try XCTUnwrap(fallbackAdapter.lastInterceptSummary)
        XCTAssertTrue(summary.contains("nav=["))
        XCTAssertTrue(summary.contains("docs"))
        XCTAssertTrue(summary.contains("preferences"))
        XCTAssertFalse(summary.contains("SecretClientProjectAlpha"))
        XCTAssertFalse(summary.contains("PrivateRepoXYZ"))
        XCTAssertFalse(summary.contains("owner@secret-corp.example"))
    }

    func testGeminiWebAdapterExcludesNestedExpectedQueryDefAndRecordsQuotaSkeleton() async throws {
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T10:00:00Z")!

        // Page contains nested expected + querySignature definition JSON AND SSR <script> with actual getUsageInfo pools
        let ssrServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
              <head><title>Gemini Usage</title></head>
              <body>
                <script type="application/json">
                  {
                    "wrapper": {
                      "expected": { "queryName": "UsageLimitsQuery" }
                    },
                    "meta": {
                      "querySignature": "sig_nested_expected_r10"
                    },
                    "variables": { "includeUsageLimits": true }
                  }
                </script>
                <script>
                  AF_initDataCallback({
                    key: 'ds:usage',
                    data: {
                      "email": "private-r10@example.com",
                      "viewer": {
                        "rpcs": {
                          "getUsageInfo": {
                            "pools": [
                              {
                                "budgetPoolType": "GXU_FIVE_HOURLY",
                                "percentageUsed": 0.28,
                                "gxu": { "windowRefreshesAt": "2026-12-10T15:00:00Z" }
                              },
                              {
                                "budgetPoolType": "GXU_WEEKLY",
                                "percentageUsed": 0.14,
                                "gxu": { "windowRefreshesAt": "2026-12-17T00:00:00Z" }
                              }
                            ]
                          }
                        }
                      }
                    }
                  });
                </script>
              </body>
            </html>
            """,
            apiPathSubstring: "GEMINI_WEB_GRAPHQL/executeQuery",
            apiResponseBody: "{}"
        )
        addTeardownBlock { ssrServer.stop() }
        let ssrPort = try await ssrServer.start()

        let adapter = GeminiWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 2.0)
        let outcome = await adapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(ssrPort)/usage")!,
            previous: .unauthenticated(service: .gemini, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )

        XCTAssertFalse(outcome.requiresAuth)
        XCTAssertEqual(outcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(outcome.snapshot.fiveHour.remainingRatio, 0.72, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.remainingRatio, 0.86, accuracy: 1e-9)

        let diag = try XCTUnwrap(adapter.lastRedactedStructure)
        XCTAssertTrue(diag.contains("getUsageInfo"), "lastRedactedStructure must capture actual quota key skeleton: \(diag)")
        XCTAssertTrue(diag.contains("pools"))
        XCTAssertFalse(diag.contains("expected"), "Nested expected query definition must not leak into lastRedactedStructure")
        XCTAssertFalse(diag.contains("querySignature"))
        XCTAssertFalse(diag.contains("sig_nested_expected_r10"))
        XCTAssertFalse(diag.contains("private-r10@example.com"))
    }

    func testAntigravityWebAdapterParsesModelsAndUsageDOMIntoDualPoolSnapshot() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!

        let domServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
              <head><title>Antigravity Models & Usage</title></head>
              <body>
                <section>
                  <h2>Models &amp; Usage</h2>
                  <div>
                    <h3>Gemini Models</h3>
                    <p>Weekly limit remaining</p>
                    <p>Refreshes in 2 days, 13 hours.</p>
                    <span>62%</span>
                    <p>Five hour limit remaining</p>
                    <span>100%</span>
                  </div>
                  <div>
                    <h3>Claude and GPT models</h3>
                    <p>Weekly limit remaining</p>
                    <p>Refreshes in 5 days, 15 hours.</p>
                    <span>52%</span>
                    <p>Five hour limit remaining</p>
                    <span>100%</span>
                  </div>
                </section>
              </body>
            </html>
            """,
            apiPathSubstring: "unusedEndpoint",
            apiResponseBody: "{}"
        )
        addTeardownBlock { domServer.stop() }
        let port = try await domServer.start()

        let adapter = AntigravityWebAdapterV1(sessionStore: sessionStore, postFinishGraceSeconds: 3.0)
        let outcome = await adapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(port)/remote?settingsOpen=true&settingsScreen=Models")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: LocalTokens(todayTokens: 3_500, weekTokens: 21_000),
            deviceName: "TestMac",
            now: fixedNow
        )

        XCTAssertFalse(outcome.requiresAuth)
        XCTAssertFalse(outcome.hitRateLimit)
        XCTAssertEqual(outcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(outcome.snapshot.fiveHour.remainingRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.remainingRatio, 0.62, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.resetAt.timeIntervalSince(fixedNow), 2 * 86_400 + 13 * 3_600, accuracy: 1.0)

        let secondary = try XCTUnwrap(outcome.snapshot.secondaryPool)
        XCTAssertEqual(secondary.displayName, "Claude / GPT")
        XCTAssertEqual(secondary.fiveHour.remainingRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(secondary.weekly.remainingRatio, 0.52, accuracy: 1e-9)
        XCTAssertEqual(secondary.weekly.resetAt.timeIntervalSince(fixedNow), 5 * 86_400 + 15 * 3_600, accuracy: 1.0)

        let bundle = QuotaSnapshotBundle(
            gemini: .unauthenticated(service: .gemini, now: fixedNow),
            antigravity: outcome.snapshot,
            isSignedIn: true,
            isGeminiSignedIn: false,
            isAntigravitySignedIn: true,
            updatedAt: fixedNow
        )
        try store.save(bundle)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.antigravity.secondaryPool, secondary)
        XCTAssertEqual(loaded.antigravity.weekly.remainingRatio, 0.62, accuracy: 1e-9)
    }

    func testQuotaAppViewModelPreservesSecondaryPoolAcrossRefreshAndLocalTokenUpdate() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!
        let expectedSecondary = SecondaryPoolQuota(
            displayName: "Claude / GPT",
            fiveHour: QuotaWindow(
                remainingRatio: 0.95,
                resetAt: fixedNow.addingTimeInterval(4 * 3600),
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0.52,
                resetAt: fixedNow.addingTimeInterval(5 * 86_400 + 15 * 3600),
                windowDuration: QuotaWindow.weeklyDuration
            )
        )
        let agySnapshot = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(
                remainingRatio: 1.0,
                resetAt: fixedNow.addingTimeInterval(5 * 3600),
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0.62,
                resetAt: fixedNow.addingTimeInterval(2 * 86_400 + 13 * 3600),
                windowDuration: QuotaWindow.weeklyDuration
            ),
            secondaryPool: expectedSecondary,
            dataSource: .accountSession,
            syncedAt: fixedNow,
            sourceDevice: "TestMac"
        )
        let agyOutcome = AntigravityWebAdapterV1.FetchOutcome(
            snapshot: agySnapshot,
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: false
        )

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: fixedNow)),
            antigravityAdapter: StubAntigravityFetcher(outcome: agyOutcome),
            startSideEffects: false
        )

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: fixedNow)

        let afterRefreshSecondary = try XCTUnwrap(vm.bundle.antigravity.secondaryPool)
        XCTAssertEqual(afterRefreshSecondary.displayName, "Claude / GPT")
        XCTAssertEqual(afterRefreshSecondary.fiveHour, expectedSecondary.fiveHour)
        XCTAssertEqual(afterRefreshSecondary.weekly, expectedSecondary.weekly)

        let persistedAfterRefresh = try XCTUnwrap(store.load())
        XCTAssertEqual(persistedAfterRefresh.antigravity.secondaryPool, expectedSecondary)

        await vm.refreshLocalTokensOnly(now: fixedNow.addingTimeInterval(60))

        let afterLocalTokensSecondary = try XCTUnwrap(vm.bundle.antigravity.secondaryPool)
        XCTAssertEqual(afterLocalTokensSecondary.displayName, "Claude / GPT")
        XCTAssertEqual(afterLocalTokensSecondary.fiveHour, expectedSecondary.fiveHour)
        XCTAssertEqual(afterLocalTokensSecondary.weekly, expectedSecondary.weekly)

        let persistedAfterLocalTokens = try XCTUnwrap(store.load())
        XCTAssertEqual(persistedAfterLocalTokens.antigravity.secondaryPool, expectedSecondary)
    }

    func testQuotaAppViewModelConnectRPCFallbackPopulatesDualPoolSecondaryPool() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let previousBookmark = UserDefaults.standard.data(forKey: LocalTokenParser.bookmarkDefaultsKey)
        addTeardownBlock {
            if let previousBookmark {
                UserDefaults.standard.set(previousBookmark, forKey: LocalTokenParser.bookmarkDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: LocalTokenParser.bookmarkDefaultsKey)
            }
        }

        let tokenParser = LocalTokenParser()
        try tokenParser.saveAuthorizedDirectoryBookmark(for: tempDir)

        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!
        let geminiPool = AntigravityPoolQuota(
            pool: .gemini,
            fiveHour: QuotaWindow(
                remainingRatio: 1.0,
                resetAt: fixedNow.addingTimeInterval(4 * 3600),
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0.62,
                resetAt: fixedNow.addingTimeInterval(2 * 86_400 + 13 * 3600),
                windowDuration: QuotaWindow.weeklyDuration
            )
        )
        let claudePool = AntigravityPoolQuota(
            pool: .antigravity,
            fiveHour: QuotaWindow(
                remainingRatio: 0.88,
                resetAt: fixedNow.addingTimeInterval(3 * 3600),
                windowDuration: QuotaWindow.fiveHourDuration
            ),
            weekly: QuotaWindow(
                remainingRatio: 0.52,
                resetAt: fixedNow.addingTimeInterval(5 * 86_400 + 15 * 3600),
                windowDuration: QuotaWindow.weeklyDuration
            )
        )

        let failingWebOutcome = AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .parseError(service: .antigravity, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: "No Antigravity quota response intercepted",
            hitRateLimit: false,
            requiresAuth: false
        )
        let rpcStub = StubConnectRPCFetcher(
            outcome: .success(
                gemini: geminiPool,
                antigravity: claudePool,
                endpointFilename: "ls_test.json",
                redactedStructure: "stub-rpc"
            )
        )

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: fixedNow)),
            antigravityAdapter: StubAntigravityFetcher(outcome: failingWebOutcome),
            connectRPCClient: rpcStub,
            localTokenParser: tokenParser,
            startSideEffects: false
        )

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: fixedNow)

        XCTAssertEqual(vm.bundle.antigravity.dataSource, .localCache)
        XCTAssertEqual(vm.bundle.antigravity.fiveHour, geminiPool.fiveHour)
        XCTAssertEqual(vm.bundle.antigravity.weekly, geminiPool.weekly)

        let secondary = try XCTUnwrap(vm.bundle.antigravity.secondaryPool)
        XCTAssertEqual(secondary.displayName, "Claude / GPT")
        XCTAssertEqual(secondary.fiveHour, claudePool.fiveHour)
        XCTAssertEqual(secondary.weekly, claudePool.weekly)

        let persisted = try XCTUnwrap(store.load())
        XCTAssertEqual(persisted.antigravity.secondaryPool, secondary)
    }

    func testLocalTokensAttributedOnlyToAntigravityAndAuthorizationUpdatesState() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let previousBookmark = UserDefaults.standard.data(forKey: LocalTokenParser.bookmarkDefaultsKey)
        UserDefaults.standard.removeObject(forKey: LocalTokenParser.bookmarkDefaultsKey)
        addTeardownBlock {
            if let previousBookmark {
                UserDefaults.standard.set(previousBookmark, forKey: LocalTokenParser.bookmarkDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: LocalTokenParser.bookmarkDefaultsKey)
            }
        }

        let fixedNow = Date()
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let todayKey = dayFormatter.string(from: fixedNow)

        let archiveJSON = """
        {
          "dailyMapBySource": {
            "all": { "\(todayKey)": { "total": 125000 } },
            "cli": { "\(todayKey)": { "total": 42000 } },
            "desktop": { "\(todayKey)": { "total": 83000 } }
          }
        }
        """
        try archiveJSON.write(
            to: tempDir.appendingPathComponent("token_usage_archive_v2.json"),
            atomically: true,
            encoding: .utf8
        )

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: fixedNow)),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(now: fixedNow)),
            localTokenParser: LocalTokenParser(),
            startSideEffects: false
        )

        XCTAssertFalse(vm.hasAuthorizedLocalDirectory)
        vm.applyAuthorizedDirectorySelection(tempDir)
        XCTAssertTrue(vm.hasAuthorizedLocalDirectory)

        await vm.refreshLocalTokensOnly(now: fixedNow)
        XCTAssertEqual(vm.bundle.gemini.localTokens, .zero)
        XCTAssertEqual(vm.bundle.antigravity.localTokens.todayTokens, 125_000)

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: fixedNow)
        XCTAssertEqual(vm.bundle.gemini.localTokens, .zero)
        XCTAssertEqual(vm.bundle.antigravity.localTokens.todayTokens, 125_000)
    }

    func testColdLaunchPreservesSignedInSnapshotAndProbesAdaptersWhenCookiesInitiallyUnavailable() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!

        // Simulate legacy/previous signed-in snapshot persisted on disk (including legacy non-zero Gemini localTokens)
        let savedBundle = QuotaSnapshotBundle(
            gemini: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.91, resetAt: fixedNow.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.82, resetAt: fixedNow.addingTimeInterval(86400), windowDuration: QuotaWindow.weeklyDuration),
                localTokens: LocalTokens(todayTokens: 9_999, weekTokens: 88_888),
                dataSource: .accountSession,
                syncedAt: fixedNow,
                sourceDevice: "TestMac"
            ),
            antigravity: QuotaSnapshot(
                service: .antigravity,
                fiveHour: QuotaWindow(remainingRatio: 0.72, resetAt: fixedNow.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.64, resetAt: fixedNow.addingTimeInterval(86400), windowDuration: QuotaWindow.weeklyDuration),
                localTokens: LocalTokens(todayTokens: 1_200, weekTokens: 12_000),
                dataSource: .accountSession,
                syncedAt: fixedNow,
                sourceDevice: "TestMac"
            ),
            isSignedIn: true,
            isGeminiSignedIn: true,
            isAntigravitySignedIn: true,
            updatedAt: fixedNow
        )
        try store.save(savedBundle)

        // Case A: hasActiveSessionCookies() returns false initially, adapters succeed -> stays signed in
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        let geminiStub = StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: fixedNow))
        let agyStub = StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(now: fixedNow))

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: geminiStub,
            antigravityAdapter: agyStub,
            startSideEffects: false
        )
        XCTAssertEqual(vm.backgroundIntervalMinutes, 5)
        XCTAssertEqual(vm.bundle.gemini.localTokens, .zero, "Init must clear legacy localTokens on Gemini snapshot")
        XCTAssertTrue(vm.bundle.isSignedIn)

        await vm.syncSessionStateOnLaunch()

        XCTAssertEqual(geminiStub.fetchCount, 1)
        XCTAssertEqual(geminiStub.lastAllowProbeWithoutCookies, true)
        XCTAssertEqual(agyStub.fetchCount, 1)
        XCTAssertEqual(agyStub.lastAllowProbeWithoutCookies, true)
        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.bundle.isGeminiSignedIn)
        XCTAssertTrue(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .accountSession)

        // Case B: adapters explicitly report requiresAuth == true -> transitions to unauthenticated
        geminiStub.outcome = GeminiWebAdapterV1.FetchOutcome(
            snapshot: .unauthenticated(service: .gemini, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: true
        )
        agyStub.outcome = AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .unauthenticated(service: .antigravity, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: true
        )

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: fixedNow.addingTimeInterval(10))

        XCTAssertEqual(geminiStub.fetchCount, 2)
        XCTAssertEqual(agyStub.fetchCount, 2)
        XCTAssertFalse(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.bundle.isGeminiSignedIn)
        XCTAssertFalse(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .authRequired)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)
    }

    func testHandleSignInCompletedProgressiveRevealAndIndependentPoolLoadingStates() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-11T08:00:00Z")!

        let geminiAdapter = SuspendingGeminiFetcher()
        let agyAdapter = SuspendingAntigravityFetcher()
        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: geminiAdapter,
            antigravityAdapter: agyAdapter,
            startSideEffects: false
        )

        XCTAssertFalse(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.isRefreshingGemini)
        XCTAssertFalse(vm.isRefreshingAntigravity)

        let geminiStarted = XCTestExpectation(description: "Gemini fetch started after sign-in")
        let agyStarted = XCTestExpectation(description: "Antigravity fetch started after sign-in")
        geminiAdapter.onFetchStarted = { geminiStarted.fulfill() }
        agyAdapter.onFetchStarted = { agyStarted.fulfill() }

        vm.handleSignInCompleted()
        await fulfillment(of: [geminiStarted, agyStarted], timeout: 3.0)

        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.isRefreshing)
        XCTAssertTrue(vm.isRefreshingGemini)
        XCTAssertTrue(vm.isRefreshingAntigravity)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .authRequired)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)

        // Gemini completes first while Antigravity is still loading
        geminiAdapter.completeCurrentFetch(with: makeHealthyGeminiOutcome(now: fixedNow))
        for _ in 0..<50 where vm.isRefreshingGemini {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertFalse(vm.isRefreshingGemini)
        XCTAssertTrue(vm.isRefreshingAntigravity)
        XCTAssertTrue(vm.isRefreshing)
        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.bundle.isGeminiSignedIn)
        XCTAssertTrue(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.gemini.fiveHour.remainingRatio, 0.8, accuracy: 1e-9)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)

        // Antigravity finishes with healthy quota -> both loading flags converge to false
        agyAdapter.completeCurrentFetch(with: makeHealthyAntigravityOutcome(now: fixedNow))
        for _ in 0..<50 where vm.isRefreshing {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertFalse(vm.isRefreshingGemini)
        XCTAssertFalse(vm.isRefreshingAntigravity)
        XCTAssertFalse(vm.isRefreshing)
        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.bundle.isGeminiSignedIn)
        XCTAssertTrue(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.antigravity.fiveHour.remainingRatio, 0.45, accuracy: 1e-9)
    }

    func testInitialRefreshShowsAuthRequiredAfterFetchCompletesWithRequiresAuth() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-11T08:05:00Z")!

        let geminiAdapter = SuspendingGeminiFetcher()
        let agyAdapter = SuspendingAntigravityFetcher()
        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: geminiAdapter,
            antigravityAdapter: agyAdapter,
            startSideEffects: false
        )

        // Part A: Gemini healthy, Antigravity completes with requiresAuth == true
        let geminiStarted = XCTestExpectation(description: "Gemini started")
        let agyStarted = XCTestExpectation(description: "Antigravity started")
        geminiAdapter.onFetchStarted = { geminiStarted.fulfill() }
        agyAdapter.onFetchStarted = { agyStarted.fulfill() }

        vm.handleSignInCompleted()
        await fulfillment(of: [geminiStarted, agyStarted], timeout: 3.0)

        geminiAdapter.completeCurrentFetch(with: makeHealthyGeminiOutcome(now: fixedNow))
        for _ in 0..<50 where vm.isRefreshingGemini {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(vm.isRefreshingAntigravity)
        XCTAssertTrue(vm.bundle.isAntigravitySignedIn)

        agyAdapter.completeCurrentFetch(with: AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .unauthenticated(service: .antigravity, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: true
        ))
        for _ in 0..<50 where vm.isRefreshing {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertFalse(vm.isRefreshingGemini)
        XCTAssertFalse(vm.isRefreshingAntigravity)
        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.bundle.isGeminiSignedIn)
        XCTAssertFalse(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)

        // Part B: Both pools finish with requiresAuth == true -> transitions to unauthenticated/expired
        let geminiStarted2 = XCTestExpectation(description: "Gemini started 2")
        let agyStarted2 = XCTestExpectation(description: "Antigravity started 2")
        geminiAdapter.onFetchStarted = { geminiStarted2.fulfill() }
        agyAdapter.onFetchStarted = { agyStarted2.fulfill() }

        let refreshTask = Task { await vm.performRefresh(isManual: true, bypassCooldown: true, now: fixedNow.addingTimeInterval(10)) }
        await fulfillment(of: [geminiStarted2, agyStarted2], timeout: 3.0)

        geminiAdapter.completeCurrentFetch(with: GeminiWebAdapterV1.FetchOutcome(
            snapshot: .unauthenticated(service: .gemini, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: true
        ))
        agyAdapter.completeCurrentFetch(with: AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .unauthenticated(service: .antigravity, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: true
        ))
        _ = await refreshTask.value

        XCTAssertFalse(vm.isRefreshingGemini)
        XCTAssertFalse(vm.isRefreshingAntigravity)
        XCTAssertFalse(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.bundle.isGeminiSignedIn)
        XCTAssertFalse(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .authRequired)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)
        XCTAssertEqual(vm.statusMessage, GQuotaL10n.string(.statusSessionExpired))
    }

    func testSettingsViewThreeTabsHaveNoScrollViewAndCompactHeights() throws {
        XCTAssertEqual(SettingsTab.allCases, [.general, .account, .advanced])
        XCTAssertEqual(SettingsTab.general.symbolName, "gearshape")
        XCTAssertEqual(SettingsTab.account.symbolName, "person.crop.circle")
        XCTAssertEqual(SettingsTab.advanced.symbolName, "wrench.and.screwdriver")

        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            geminiAdapter: SuspendingGeminiFetcher(),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )
        let now = Date()
        vm.applyBundleForTesting(
            QuotaSnapshotBundle(
                gemini: makeHealthyGeminiOutcome(now: now).snapshot,
                antigravity: makeHealthyAntigravityOutcome(now: now).snapshot,
                preferences: WidgetPreferences(style: .bars, theme: .system, displayMode: .remaining, showLocalTokens: true),
                isSignedIn: true,
                isGeminiSignedIn: true,
                isAntigravitySignedIn: true,
                updatedAt: now
            )
        )

        func containsScrollView(in view: NSView) -> Bool {
            if view is NSScrollView {
                return true
            }
            return view.subviews.contains { containsScrollView(in: $0) }
        }

        let shouldRenderPreviews = ProcessInfo.processInfo.environment["GQUOTA_RENDER_SETTINGS_PREVIEWS"] == "1"
        let previewDirURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("gquota-settings-previews", isDirectory: true)
        if shouldRenderPreviews {
            try FileManager.default.createDirectory(at: previewDirURL, withIntermediateDirectories: true)
            print("SETTINGS_PREVIEW_DIR=\(previewDirURL.path)")
        }

        let updater = AppUpdaterController(startUpdater: false, previewCanCheckForUpdates: true)
        let generalHeightRange: ClosedRange<CGFloat> = updater.isSupported ? 420...590 : 320...465

        let cases: [(SettingsTab, NSAppearance.Name, ClosedRange<CGFloat>, String)] = [
            (.general, .aqua, generalHeightRange, "settings_tab_general_light.png"),
            (.general, .darkAqua, generalHeightRange, "settings_tab_general_dark.png"),
            (.account, .aqua, 200...350, "settings_tab_account_light.png"),
            (.account, .darkAqua, 200...350, "settings_tab_account_dark.png"),
            (.advanced, .aqua, 220...370, "settings_tab_advanced_light.png"),
            (.advanced, .darkAqua, 220...370, "settings_tab_advanced_dark.png")
        ]

        for (tab, appearanceName, expectedHeightRange, filename) in cases {
            let rootView = SettingsView(
                viewModel: vm,
                updater: updater,
                initialTab: tab,
                onOpenSignIn: {},
                onSignOut: {}
            )
            .environment(\.gquotaLanguage, .zhHant)

            let hosting = NSHostingView(rootView: rootView)
            hosting.appearance = NSAppearance(named: appearanceName)
            hosting.layoutSubtreeIfNeeded()

            let size = hosting.fittingSize
            XCTAssertEqual(size.width, 520, accuracy: 2.0, "Tab \(tab) width should remain 520pt")
            XCTAssertTrue(
                expectedHeightRange.contains(size.height),
                "Tab \(tab) height \(size.height) outside expected compact range \(expectedHeightRange)"
            )

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: ceil(size.width), height: ceil(size.height)),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearanceName)
            window.contentView = hosting
            hosting.frame = NSRect(x: 0, y: 0, width: ceil(size.width), height: ceil(size.height))
            hosting.layoutSubtreeIfNeeded()

            XCTAssertFalse(
                containsScrollView(in: hosting),
                "SettingsView (\(tab.rawValue)) must not contain any NSScrollView"
            )

            if shouldRenderPreviews {
                if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                    hosting.cacheDisplay(in: hosting.bounds, to: rep)
                    if let pngData = rep.representation(using: .png, properties: [:]) {
                        try pngData.write(to: previewDirURL.appendingPathComponent(filename), options: .atomic)
                    }
                }
            }
            window.contentView = nil
            window.close()
        }
    }

    func testAppUpdaterControllerAndSettingsUpdateCardVisibility() throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            geminiAdapter: SuspendingGeminiFetcher(),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )

        let sideloadUpdater = AppUpdaterController(startUpdater: false, previewCanCheckForUpdates: true)
        let appStoreUpdater = AppUpdaterController.unsupportedStub()

        #if ENABLE_SPARKLE
        XCTAssertTrue(sideloadUpdater.isSupported)
        XCTAssertFalse(
            sideloadUpdater.responds(to: #selector(SPUUpdaterDelegate.updater(_:didAbortWithError:))),
            "Background abort errors must not trigger unconditional focus activation"
        )
        XCTAssertFalse(
            sideloadUpdater.responds(to: #selector(SPUUpdaterDelegate.updater(_:didFindValidUpdate:))),
            "Background update discovery must not steal focus before user driver UI is shown"
        )
        XCTAssertTrue(sideloadUpdater.responds(to: #selector(SPUUpdaterDelegate.updaterDidNotFindUpdate(_:error:))))
        XCTAssertTrue(sideloadUpdater.responds(to: #selector(SPUUpdaterDelegate.updaterWillRelaunchApplication(_:))))
        XCTAssertTrue(sideloadUpdater.responds(to: #selector(SPUStandardUserDriverDelegate.standardUserDriverWillShowModalAlert)))
        XCTAssertTrue(
            sideloadUpdater.responds(
                to: #selector(SPUStandardUserDriverDelegate.standardUserDriverWillHandleShowingUpdate(_:forUpdate:state:))
            )
        )
        #else
        XCTAssertFalse(sideloadUpdater.isSupported)
        #endif
        XCTAssertFalse(appStoreUpdater.isSupported)
        XCTAssertFalse(sideloadUpdater.currentShortVersion.isEmpty)
        XCTAssertFalse(sideloadUpdater.currentBuildVersion.isEmpty)

        func measureGeneralHeight(updater: AppUpdaterController) -> CGFloat {
            let hosting = NSHostingView(
                rootView: SettingsView(
                    viewModel: vm,
                    updater: updater,
                    initialTab: .general,
                    onOpenSignIn: {},
                    onSignOut: {}
                )
                .environment(\.gquotaLanguage, .zhHant)
            )
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }

        let hiddenHeight = measureGeneralHeight(updater: appStoreUpdater)
        XCTAssertTrue((320...465).contains(hiddenHeight), "General tab without Software Update card should stay compact (\(hiddenHeight))")

        #if ENABLE_SPARKLE
        let shownHeight = measureGeneralHeight(updater: sideloadUpdater)
        XCTAssertGreaterThan(shownHeight, hiddenHeight + 60, "Software Update card should expand General tab when isSupported == true")

        // Verify General tab (with Software Update card) fits without scrollview across en / zh-Hant / zh-Hans in Light & Dark
        for locale in [AppLanguage.en, .zhHant, .zhHans] {
            for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
                let hosting = NSHostingView(
                    rootView: SettingsView(
                        viewModel: vm,
                        updater: sideloadUpdater,
                        initialTab: .general,
                        onOpenSignIn: {},
                        onSignOut: {}
                    )
                    .environment(\.gquotaLanguage, locale)
                )
                hosting.appearance = NSAppearance(named: appearanceName)
                hosting.layoutSubtreeIfNeeded()
                let size = hosting.fittingSize
                XCTAssertEqual(size.width, 520, accuracy: 2.0, "General tab width mismatch for \(locale.rawValue)")
                XCTAssertTrue((420...590).contains(size.height), "General tab height \(size.height) out of range for \(locale.rawValue)")
            }
        }
        #endif
    }

    func testPopoverDockedWindowPositionerUses10PtHorizontalGap() {
        XCTAssertEqual(PopoverDockedWindowPositioner.Coordinator.horizontalGap, 10)

        let screenFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let windowSize = CGSize(width: 520, height: 400)

        // Normal case: docks 10 pt to the left of the MenuBarExtra popover with aligned top edges
        let rightPopover = NSRect(x: 1080, y: 360, width: 340, height: 500)
        let leftOrigin = PopoverDockedWindowPositioner.Coordinator.dockedOrigin(
            windowSize: windowSize,
            popoverFrame: rightPopover,
            screenFrame: screenFrame
        )
        XCTAssertEqual(leftOrigin.x, 1080 - 10 - 520)
        XCTAssertEqual(rightPopover.minX - (leftOrigin.x + windowSize.width), 10)
        XCTAssertEqual(leftOrigin.y + windowSize.height, rightPopover.maxY)

        // Fallback case: when insufficient space on left, docks 10 pt to the right of the popover
        let leftEdgePopover = NSRect(x: 20, y: 360, width: 340, height: 500)
        let rightOrigin = PopoverDockedWindowPositioner.Coordinator.dockedOrigin(
            windowSize: windowSize,
            popoverFrame: leftEdgePopover,
            screenFrame: screenFrame
        )
        XCTAssertEqual(rightOrigin.x, leftEdgePopover.maxX + 10)
        XCTAssertEqual(rightOrigin.x - leftEdgePopover.maxX, 10)
        XCTAssertEqual(rightOrigin.y + windowSize.height, leftEdgePopover.maxY)
    }

    private func setDummyGoogleCookie(on store: GoogleSessionStore) async {
        let cookie = HTTPCookie(properties: [
            .domain: ".google.com",
            .path: "/",
            .name: "SID",
            .value: "dummy-test-sid"
        ])!
        await store.websiteDataStore.httpCookieStore.setCookie(cookie)
    }

    private func makeHealthyGeminiOutcome(now: Date = Date()) -> GeminiWebAdapterV1.FetchOutcome {
        let snap = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.8, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.6, resetAt: now.addingTimeInterval(86400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "TestMac"
        )
        return GeminiWebAdapterV1.FetchOutcome(snapshot: snap, redactedDiagnostic: nil, errorDetail: nil, hitRateLimit: false, requiresAuth: false)
    }

    private func makeHealthyAntigravityOutcome(now: Date = Date()) -> AntigravityWebAdapterV1.FetchOutcome {
        let snap = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.45, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.75, resetAt: now.addingTimeInterval(86400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "TestMac"
        )
        return AntigravityWebAdapterV1.FetchOutcome(snapshot: snap, redactedDiagnostic: nil, errorDetail: nil, hitRateLimit: false, requiresAuth: false)
    }
}

// MARK: - Test Doubles

@MainActor
private final class StubAntigravityFetcher: AntigravityQuotaFetching {
    var outcome: AntigravityWebAdapterV1.FetchOutcome
    var lastRedactedStructure: String?
    var lastInterceptSummary: String?
    var lastObservedHTTPStatus: Int?
    var fetchCount = 0
    var lastAllowProbeWithoutCookies: Bool?

    init(outcome: AntigravityWebAdapterV1.FetchOutcome) {
        self.outcome = outcome
    }

    func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date,
        allowProbeWithoutCookies: Bool
    ) async -> AntigravityWebAdapterV1.FetchOutcome {
        fetchCount += 1
        lastAllowProbeWithoutCookies = allowProbeWithoutCookies
        return outcome
    }
}

private final class StubConnectRPCFetcher: AntigravityConnectRPCFetching, Sendable {
    let outcome: AntigravityConnectRPCOutcome

    init(outcome: AntigravityConnectRPCOutcome) {
        self.outcome = outcome
    }

    func fetchQuota(
        directoryURL: URL,
        previousGemini: QuotaSnapshot,
        previousAntigravity: QuotaSnapshot,
        now: Date
    ) async -> AntigravityConnectRPCOutcome {
        outcome
    }
}

@MainActor
private final class StubGeminiFetcher: GeminiQuotaFetching {
    var outcome: GeminiWebAdapterV1.FetchOutcome
    var lastRedactedStructure: String?
    var lastGraphQLInterceptSummary: String?
    var fetchCount = 0
    var lastAllowProbeWithoutCookies: Bool?

    init(outcome: GeminiWebAdapterV1.FetchOutcome) {
        self.outcome = outcome
    }

    func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date,
        allowProbeWithoutCookies: Bool
    ) async -> GeminiWebAdapterV1.FetchOutcome {
        fetchCount += 1
        lastAllowProbeWithoutCookies = allowProbeWithoutCookies
        return outcome
    }
}

@MainActor
private final class SuspendingAntigravityFetcher: AntigravityQuotaFetching {
    var lastRedactedStructure: String?
    var lastInterceptSummary: String?
    var lastObservedHTTPStatus: Int?
    var fetchCount = 0
    var onFetchStarted: (() -> Void)?
    private var continuation: CheckedContinuation<AntigravityWebAdapterV1.FetchOutcome, Never>?

    func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date,
        allowProbeWithoutCookies: Bool
    ) async -> AntigravityWebAdapterV1.FetchOutcome {
        fetchCount += 1
        onFetchStarted?()
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func completeCurrentFetch(with outcome: AntigravityWebAdapterV1.FetchOutcome) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: outcome)
    }
}

@MainActor
private final class SuspendingGeminiFetcher: GeminiQuotaFetching {
    var lastRedactedStructure: String?
    var lastGraphQLInterceptSummary: String?
    var fetchCount = 0
    var onFetchStarted: (() -> Void)?
    private var continuation: CheckedContinuation<GeminiWebAdapterV1.FetchOutcome, Never>?

    func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date,
        allowProbeWithoutCookies: Bool
    ) async -> GeminiWebAdapterV1.FetchOutcome {
        fetchCount += 1
        onFetchStarted?()
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func completeCurrentFetch(with outcome: GeminiWebAdapterV1.FetchOutcome) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: outcome)
    }
}

private final class ScriptMessageCollector: NSObject, WKScriptMessageHandler {
    private(set) var messages: [[String: Any]] = []

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let dict = message.body as? [String: Any] {
            messages.append(dict)
        }
    }
}

private final class NavigationWaiter: NSObject, WKNavigationDelegate {
    var onFinish: (() -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onFinish?()
    }
}

private final class MockConnectRPCTransport: ConnectRPCTransporting, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: @Sendable (URL, [String: String], Data) throws -> (Int, Data)
    private var _visitedPorts: [Int] = []

    init(handler: @escaping @Sendable (URL, [String: String], Data) throws -> (Int, Data)) {
        self.handler = handler
    }

    private func recordPort(_ port: Int) {
        lock.withLock { _visitedPorts.append(port) }
    }

    func postJSON(
        url: URL,
        headers: [String: String],
        body: Data,
        timeout: TimeInterval
    ) async throws -> (statusCode: Int, data: Data) {
        if let port = url.port {
            recordPort(port)
        }
        return try handler(url, headers, body)
    }
}

private final class LocalWebStubServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.gquota.test.webstub")
    private let lock = NSLock()
    private let listener: NWListener
    private let htmlBody: String
    private let settingsHTMLBody: String?
    private let apiPathSubstring: String
    private let apiStatusCode: Int
    private let apiResponseBody: String
    private var startContinuation: CheckedContinuation<UInt16, Error>?
    private var _capturedAPIRequestLines: [String] = []
    private var _settingsPageRequestCount: Int = 0

    var apiRequestCount: Int {
        lock.withLock { _capturedAPIRequestLines.count }
    }

    var capturedAPIRequestLines: [String] {
        lock.withLock { _capturedAPIRequestLines }
    }

    var settingsPageRequestCount: Int {
        lock.withLock { _settingsPageRequestCount }
    }

    init(
        htmlBody: String,
        settingsHTMLBody: String? = nil,
        apiPathSubstring: String,
        apiStatusCode: Int = 200,
        apiResponseBody: String
    ) throws {
        self.htmlBody = htmlBody
        self.settingsHTMLBody = settingsHTMLBody
        self.apiPathSubstring = apiPathSubstring
        self.apiStatusCode = apiStatusCode
        self.apiResponseBody = apiResponseBody
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        self.listener = try NWListener(using: params)
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.startContinuation = cont
                self.listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    if case .ready = state, let port = self.listener.port?.rawValue, let c = self.startContinuation {
                        self.startContinuation = nil
                        c.resume(returning: port)
                    } else if case .failed(let err) = state, let c = self.startContinuation {
                        self.startContinuation = nil
                        c.resume(throwing: err)
                    }
                }
                self.listener.newConnectionHandler = { [weak self] conn in
                    self?.handleConnection(conn)
                }
                self.listener.start(queue: self.queue)
            }
        }
    }

    func stop() {
        queue.async {
            self.listener.cancel()
        }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self, let data, let raw = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let firstLine = raw.components(separatedBy: "\r\n").first ?? ""
            if firstLine.contains(self.apiPathSubstring) {
                self.lock.withLock { self._capturedAPIRequestLines.append(firstLine) }
                let bodyData = Data(self.apiResponseBody.utf8)
                let reason: String = switch self.apiStatusCode {
                case 401: "Unauthorized"
                case 429: "Too Many Requests"
                default: "OK"
                }
                let header = "HTTP/1.1 \(self.apiStatusCode) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
                var payload = Data(header.utf8)
                payload.append(bodyData)
                connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
            } else if firstLine.contains("GET /settings") {
                self.lock.withLock { self._settingsPageRequestCount += 1 }
                let bodyData = Data((self.settingsHTMLBody ?? self.htmlBody).utf8)
                let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
                var payload = Data(header.utf8)
                payload.append(bodyData)
                connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
            } else {
                let bodyData = Data(self.htmlBody.utf8)
                let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
                var payload = Data(header.utf8)
                payload.append(bodyData)
                connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }
}
