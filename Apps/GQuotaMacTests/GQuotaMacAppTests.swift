import XCTest
import SwiftUI
import AppKit
import WebKit
import Network
import GQuotaCore
import GQuotaUI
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

        // Step B: Land on gemini.google.com/usage -> didStart/redirect must NOT complete early; didCommit with active cookies completes promptly
        let geminiLoaded = XCTestExpectation(description: "Loaded gemini.google.com/usage")
        waiter.onFinish = { geminiLoaded.fulfill() }
        webView.loadHTMLString("<html><body>Gemini Usage</body></html>", baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [geminiLoaded], timeout: 5.0)

        coordinator.webView(webView, didStartProvisionalNavigation: nil)
        coordinator.webView(webView, didReceiveServerRedirectForProvisionalNavigation: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(detectedCount, 0, "didStart/redirect must not prematurely trigger sign-in completion")

        coordinator.webView(webView, didCommit: nil)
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
            requiresAuth: false,
            redactedPlanDiagnostic: #"{"userTier":{"id":"<string>"}}"#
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
        XCTAssertTrue(report.contains(#"{"userTier":{"id":"<string>"}}"#))
        XCTAssertFalse(report.contains("OAuth Client"))

        // 3. Unified sign-out clears cookies, tier diagnostic cache, and resets both pools to .authRequired
        await vm.performSignOutGoogle()
        XCTAssertFalse(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.bundle.isGeminiSignedIn)
        XCTAssertFalse(vm.bundle.isAntigravitySignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .authRequired)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .authRequired)
        let postSignOutReport = vm.buildRedactedDiagnosticReport()
        XCTAssertFalse(postSignOutReport.contains(#"{"userTier":{"id":"<string>"}}"#))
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

    func testAntigravityWebAdapterPrioritizesUsageTabAndParsesNewUsageDOMAndProPlan() async throws {
        XCTAssertTrue(AntigravityWebAdapterV1.webPageURL.absoluteString.contains("settingsScreen=Usage"))
        XCTAssertTrue(AntigravityWebAdapterV1.settingsFallbackURL.absoluteString.contains("settingsScreen=Usage"))

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!

        // Page starts on Models (Orchestrator settings) with both "Models" and "Usage" buttons in sidebar.
        // Clicking "Models" must NOT happen; clicking "Usage" renders the new Usage page with Plan + dual-pool quota.
        let splitSettingsServer = try LocalWebStubServer(
            htmlBody: """
            <!doctype html>
            <html>
              <head><title>Antigravity Settings</title></head>
              <body>
                <div role="dialog">
                  <aside>
                    <button id="models-tab" type="button" onclick="window.__clickedModels = true; document.getElementById('panel').innerHTML = '<h2>Models</h2><p>Orchestrator Model</p><p>Executor Model</p>';">Models</button>
                    <button id="usage-tab" type="button" onclick="window.__clickedUsage = true; document.getElementById('panel').innerHTML = '<h1>Usage</h1><p>Manage your plan, model quota, and credits.</p><section><h2>Plan</h2><p>Your plan: Google AI Pro</p></section><section><h2>Gemini Models</h2><p>Weekly limit remaining</p><p>Refreshes in 2 days, 13 hours.</p><span>62%</span><p>Five hour limit remaining</p><span>100%</span></section><section><h2>Claude and GPT models</h2><p>Weekly limit remaining</p><p>Refreshes in 5 days, 15 hours.</p><span>52%</span><p>Five hour limit remaining</p><span>100%</span></section>';">Usage</button>
                  </aside>
                  <main id="panel">
                    <h2>Models</h2>
                    <p>Orchestrator Model</p>
                    <p>Executor Model</p>
                  </main>
                </div>
              </body>
            </html>
            """,
            apiPathSubstring: "unusedEndpoint",
            apiResponseBody: "{}"
        )
        addTeardownBlock { splitSettingsServer.stop() }
        let port = try await splitSettingsServer.start()

        let adapter = AntigravityWebAdapterV1(
            sessionStore: sessionStore,
            postFinishGraceSeconds: 3.0,
            homeWaitBeforeSettingsNavSeconds: 0.1,
            settingsNavWaitSeconds: 1.5,
            allowLoopbackSettingsNavigationForTesting: true
        )
        let outcome = await adapter.fetchSnapshot(
            url: URL(string: "http://127.0.0.1:\(port)/remote?settingsOpen=true&settingsScreen=Usage")!,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: LocalTokens(todayTokens: 1_200, weekTokens: 9_600),
            deviceName: "TestMac",
            now: fixedNow
        )

        XCTAssertEqual(splitSettingsServer.settingsPageRequestCount, 0)
        XCTAssertFalse(outcome.requiresAuth)
        XCTAssertFalse(outcome.hitRateLimit)
        XCTAssertEqual(outcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(outcome.snapshot.fiveHour.remainingRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.remainingRatio, 0.62, accuracy: 1e-9)
        XCTAssertEqual(outcome.snapshot.weekly.resetAt.timeIntervalSince(fixedNow), 2 * 86_400 + 13 * 3_600, accuracy: 1.0)
        XCTAssertEqual(outcome.detectedPlan, .googleAIPro)

        let secondary = try XCTUnwrap(outcome.snapshot.secondaryPool)
        XCTAssertEqual(secondary.displayName, "Claude / GPT")
        XCTAssertEqual(secondary.fiveHour.remainingRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(secondary.weekly.remainingRatio, 0.52, accuracy: 1e-9)
        XCTAssertEqual(secondary.weekly.resetAt.timeIntervalSince(fixedNow), 5 * 86_400 + 15 * 3_600, accuracy: 1.0)

        let summary = try XCTUnwrap(adapter.lastInterceptSummary)
        XCTAssertTrue(summary.contains("mTab=usage"), "Expected mTab=usage in summary: \(summary)")
        XCTAssertTrue(summary.contains("cached_tab=usage"), "Expected cached_tab=usage in summary: \(summary)")

        // Verify rule-driven settingsNavigationScript traverses candidate tabs (models) before falling back to settings
        let navCheckWebView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navWaiter = NavigationWaiter()
        navCheckWebView.navigationDelegate = navWaiter
        let navLoaded = XCTestExpectation(description: "Loaded Settings+Models nav fixture")
        navWaiter.onFinish = { navLoaded.fulfill() }
        navCheckWebView.loadHTMLString(
            """
            <html><body>
              <nav>
                <button type="button">Models</button>
                <button type="button">Settings</button>
              </nav>
            </body></html>
            """,
            baseURL: URL(string: "https://antigravity.google.com/remote")
        )
        await fulfillment(of: [navLoaded], timeout: 5.0)

        let navResult = try await navCheckWebView.evaluateJavaScript(AntigravityWebAdapterV1.settingsNavigationScript) as? [String: Any]
        XCTAssertEqual(navResult?["action"] as? String, "clicked")
        XCTAssertEqual(navResult?["matchedKeyword"] as? String, "models")
        let diag = try XCTUnwrap(navResult?["diag"] as? String)
        XCTAssertTrue(diag.contains("mTab=models"), "Expected mTab=models in diag: \(diag)")
        XCTAssertTrue(diag.contains("sBtn=button"), "Expected sBtn=button in diag: \(diag)")
    }

    func testQuotaAppViewModelUpdatesConnectRPCSummaryOnProbeFailure() async throws {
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
        let failingWebOutcome = AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .parseError(service: .antigravity, now: fixedNow, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: "No Antigravity quota response intercepted",
            hitRateLimit: false,
            requiresAuth: false
        )

        let cases: [(AntigravityConnectRPCOutcome, String)] = [
            (.notRunning, "not_running"),
            (.permissionDenied, "permission_denied"),
            (.parseError(reason: "no_quota", redactedStructure: nil), "parse_error(no_quota)")
        ]

        for (index, entry) in cases.enumerated() {
            let vm = QuotaAppViewModel(
                sessionStore: sessionStore,
                snapshotStore: store,
                geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: fixedNow)),
                antigravityAdapter: StubAntigravityFetcher(outcome: failingWebOutcome),
                connectRPCClient: StubConnectRPCFetcher(outcome: entry.0),
                localTokenParser: tokenParser,
                startSideEffects: false
            )
            await vm.performRefresh(isManual: true, bypassCooldown: true, now: fixedNow.addingTimeInterval(Double(index) * 60))
            let report = vm.buildRedactedDiagnosticReport()
            XCTAssertTrue(
                report.contains("Antigravity Connect-RPC: \(entry.1)"),
                "Expected Connect-RPC summary \(entry.1) in report:\n\(report)"
            )
            XCTAssertFalse(report.contains("<not probed>"))
        }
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
        let previewDirURL = Self.resolveSettingsPreviewsOutputDirectory()
        if shouldRenderPreviews {
            try FileManager.default.createDirectory(at: previewDirURL, withIntermediateDirectories: true)
            print("SETTINGS_PREVIEW_DIR=\(previewDirURL.path)")
        }

        let updater = AppUpdaterController(startUpdater: false, previewCanCheckForUpdates: true)
        let generalHeightRange: ClosedRange<CGFloat> = updater.isSupported ? 440...880 : 340...760

        let cases: [(SettingsTab, NSAppearance.Name, ClosedRange<CGFloat>, String)] = [
            (.general, .aqua, generalHeightRange, "settings_tab_general_light.png"),
            (.general, .darkAqua, generalHeightRange, "settings_tab_general_dark.png"),
            (.account, .aqua, 260...460, "settings_tab_account_light.png"),
            (.account, .darkAqua, 260...460, "settings_tab_account_dark.png"),
            (.advanced, .aqua, 230...430, "settings_tab_advanced_light.png"),
            (.advanced, .darkAqua, 230...430, "settings_tab_advanced_dark.png")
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
        XCTAssertTrue((340...660).contains(hiddenHeight), "General tab without Software Update card should stay compact (\(hiddenHeight))")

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
                XCTAssertTrue((440...790).contains(size.height), "General tab height \(size.height) out of range for \(locale.rawValue)")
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

    func testViewModelDashboardAnalyticsResetDetectionAndClear() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let historyStore = UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true))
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

        let now = Date()
        let iso = ISO8601DateFormatter()
        let ledgerJSON = """
        {
          "version": "1.0.0",
          "calls": {
            "dash-1#1": {
              "cascadeId": "dash-session-1",
              "source": "desktop",
              "workspace": "/Users/testuser/Projects/DemoRepo",
              "model": "gemini-2.5-pro",
              "inputTokens": 200000,
              "outputTokens": 20000,
              "cacheReadTokens": 400000,
              "cacheTokens": 400000,
              "totalTokens": 620000,
              "durationSec": 5.0,
              "created_at": "\(iso.string(from: now.addingTimeInterval(-120)))"
            }
          }
        }
        """
        try ledgerJSON.write(to: tempDir.appendingPathComponent("pricing_ledger_v1.json"), atomically: true, encoding: .utf8)

        let geminiStub = StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: now))
        let agyStub = StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(now: now))
        final class EventRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [QuotaResetEvent] = []
            func append(_ e: QuotaResetEvent) { lock.withLock { items.append(e) } }
            var events: [QuotaResetEvent] { lock.withLock { items } }
        }
        let recorder = EventRecorder()

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            historyStore: historyStore,
            geminiAdapter: geminiStub,
            antigravityAdapter: agyStub,
            localTokenParser: LocalTokenParser(),
            unexpectedResetNotifier: { event in
                recorder.append(event)
            },
            startSideEffects: false
        )

        vm.applyAuthorizedDirectorySelection(tempDir)
        await vm.refreshLocalTokensOnly(now: now, forceRescan: true)

        XCTAssertEqual(vm.sessions.count, 1)
        XCTAssertEqual(vm.sessions.first?.projectName, "DemoRepo")
        XCTAssertGreaterThan(vm.efficiencyMetrics.totalEstimatedCostUSD, 0)
        XCTAssertEqual(vm.localSyncStatus.parsedSessionsCount, 1)

        // Simulate low quota then unexpected early refill (+60% jump well before expected reset)
        geminiStub.outcome = GeminiWebAdapterV1.FetchOutcome(
            snapshot: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.25, resetAt: now.addingTimeInterval(3 * 3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.60, resetAt: now.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .accountSession,
                syncedAt: now,
                sourceDevice: "TestMac"
            ),
            redactedDiagnostic: nil, errorDetail: nil, hitRateLimit: false, requiresAuth: false
        )
        await vm.performRefresh(isManual: true, bypassCooldown: true, now: now)

        let t2 = now.addingTimeInterval(600)
        geminiStub.outcome = GeminiWebAdapterV1.FetchOutcome(
            snapshot: QuotaSnapshot(
                service: .gemini,
                fiveHour: QuotaWindow(remainingRatio: 0.95, resetAt: t2.addingTimeInterval(5 * 3600), windowDuration: QuotaWindow.fiveHourDuration),
                weekly: QuotaWindow(remainingRatio: 0.60, resetAt: t2.addingTimeInterval(86_400), windowDuration: QuotaWindow.weeklyDuration),
                dataSource: .accountSession,
                syncedAt: t2,
                sourceDevice: "TestMac"
            ),
            redactedDiagnostic: nil, errorDetail: nil, hitRateLimit: false, requiresAuth: false
        )
        await vm.performRefresh(isManual: true, bypassCooldown: true, now: t2)

        XCTAssertEqual(vm.resetEvents.count, 1)
        XCTAssertEqual(vm.resetEvents.first?.kind, .unexpected)
        XCTAssertEqual(recorder.events.count, 1)

        // Diagnostics JSON export must be valid and non-empty
        let diagJSON = try XCTUnwrap(vm.buildRedactedDiagnosticsJSONData())
        let diagStr = try XCTUnwrap(String(data: diagJSON, encoding: .utf8))
        XCTAssertTrue(diagStr.contains("pricingTableVersion"))

        // Clear local usage history removes all persisted samples & sessions
        vm.clearLocalUsageHistory()
        XCTAssertTrue(vm.sessions.isEmpty)
        XCTAssertTrue(vm.resetEvents.isEmpty)
        XCTAssertEqual(vm.localSyncStatus, .empty)
    }

    func testDashboardWindowControllerMinSizeAndHideOnClose() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GQuotaDashWin-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: AppGroupSnapshotStore(overrideDirectoryURL: tempDir),
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )
        let controller = DashboardWindowController(viewModel: vm, onOpenSettings: {}, onOpenSignIn: {})
        controller.showAndActivate()

        let win = controller.window
        XCTAssertNotNil(win)
        XCTAssertEqual(win?.minSize, NSSize(width: 1020, height: 680))
        XCTAssertEqual(DashboardWindowController.defaultSize.height, 790)
        XCTAssertEqual(win?.isReleasedWhenClosed, false)
        if let win {
            XCTAssertFalse(controller.windowShouldClose(win), "Closing Dashboard window must hide rather than quit app")
            win.orderOut(nil)
        }

        // Verify source filter and subscription plan persistence on ViewModel
        vm.setSourceFilter(.cli)
        XCTAssertEqual(vm.selectedSourceFilter, .cli)
        XCTAssertEqual(vm.dashboardPresentationData().selectedSource, .cli)

        vm.setSubscriptionPlan(.googleAIUltra)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .googleAIUltra)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 249.99, accuracy: 1e-6)

        vm.setSubscriptionMonthlyFeeUSD(29.50)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .custom)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 29.50, accuracy: 1e-6)

        // Verify DashboardOverviewView fits comfortably within default 790pt window height (excluding ~52pt toolbar)
        let overviewHosting = NSHostingView(
            rootView: DashboardOverviewView(data: vm.dashboardPresentationData())
                .frame(width: 960)
                .environment(\.dashboardScrollEnabled, false)
                .environment(\.gquotaLanguage, .zhHant)
        )
        overviewHosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(
            overviewHosting.fittingSize.height,
            738,
            "DashboardOverviewView (empty state) must fit inside default 1180x790 window without vertical scrollbar"
        )

        let now = Date()
        let populatedData = DashboardPresentationData(
            bundle: QuotaSnapshotBundle(
                gemini: makeHealthyGeminiOutcome(now: now).snapshot,
                antigravity: makeHealthyAntigravityOutcome(now: now).snapshot,
                preferences: WidgetPreferences(),
                isSignedIn: true,
                updatedAt: now
            ),
            hasAuthorizedLocalDirectory: true,
            dailyBuckets: (0..<14).map { idx in
                let d = now.addingTimeInterval(Double(-idx) * 86_400)
                return DailyUsageBucket(
                    dateKey: String(format: "2026-12-%02d", 14 - idx),
                    date: d,
                    inputTokens: 100_000,
                    outputTokens: 20_000,
                    cacheReadTokens: 400_000,
                    totalTokens: 520_000,
                    estimatedCostUSD: 1.5,
                    sessionCount: 2,
                    callCount: 10
                )
            },
            projectSummaries: (0..<5).map { idx in
                ProjectUsageSummary(
                    projectName: "Project-\(idx)",
                    sessionCount: 3,
                    callCount: 12,
                    totalTokens: 500_000,
                    inputTokens: 100_000,
                    outputTokens: 20_000,
                    cacheReadTokens: 380_000,
                    estimatedCostUSD: 2.5,
                    unpricedTokens: 0,
                    lastActiveAt: now,
                    costShareRatio: 0.2
                )
            },
            resetEvents: [
                QuotaResetEvent(
                    service: .gemini,
                    window: .weekly,
                    detectedAt: now.addingTimeInterval(-3600),
                    previousRemainingRatio: 0.2,
                    newRemainingRatio: 1.0,
                    kind: .scheduled
                )
            ],
            referenceDate: now
        )
        let populatedHosting = NSHostingView(
            rootView: DashboardOverviewView(data: populatedData)
                .frame(width: 960)
                .environment(\.dashboardScrollEnabled, false)
                .environment(\.gquotaLanguage, .zhHant)
        )
        populatedHosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(
            populatedHosting.fittingSize.height,
            738,
            "DashboardOverviewView (populated state) must fit inside default 1180x790 window without vertical scrollbar"
        )
    }

    func testDashboardSettingsViewSignedInCloudModeFitsDefaultViewport() throws {
        XCTAssertEqual(DashboardLayout.pagePadding, 16)

        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )
        let now = Date()
        vm.applyBundleForTesting(
            QuotaSnapshotBundle(
                gemini: makeHealthyGeminiOutcome(now: now).snapshot,
                antigravity: makeHealthyAntigravityOutcome(now: now).snapshot,
                preferences: WidgetPreferences(
                    style: .bars,
                    theme: .system,
                    displayMode: .remaining,
                    showLocalTokens: true,
                    syncCloudQuotas: true
                ),
                isSignedIn: true,
                isGeminiSignedIn: true,
                isAntigravitySignedIn: true,
                updatedAt: now
            )
        )

        let updater = AppUpdaterController(startUpdater: false, previewCanCheckForUpdates: true)
        let launchAtLogin = LaunchAtLoginController(
            manager: MockLaunchAtLoginManager(initialStatus: .enabled),
            observeAppActivation: false
        )

        func measureHeight(cloudSyncEnabled: Bool, width: CGFloat, viewportHeight: CGFloat) -> CGFloat {
            if cloudSyncEnabled {
                vm.applyCloudSyncStateForTesting(
                    isEnabled: true,
                    folderDisplayPath: "iCloud Drive",
                    lastSyncedAt: now.addingTimeInterval(-12 * 60),
                    errorMessage: nil
                )
            } else {
                vm.applyCloudSyncStateForTesting(isEnabled: false)
            }
            let hosting = NSHostingView(
                rootView: DashboardSettingsView(
                    viewModel: vm,
                    updater: updater,
                    launchAtLogin: launchAtLogin,
                    initialViewportHeight: viewportHeight,
                    onOpenSignIn: {},
                    onSignOut: {}
                )
                .frame(width: width)
                .environment(\.dashboardScrollEnabled, false)
                .environment(\.gquotaLanguage, .zhHant)
            )
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }

        for cloudSyncEnabled in [false, true] {
            for width in [CGFloat(800), CGFloat(960)] {
                let h720 = measureHeight(cloudSyncEnabled: cloudSyncEnabled, width: width, viewportHeight: 720)
                let h738 = measureHeight(cloudSyncEnabled: cloudSyncEnabled, width: width, viewportHeight: 738)
                let h820 = measureHeight(cloudSyncEnabled: cloudSyncEnabled, width: width, viewportHeight: 820)
                print("SETTINGS_HEIGHT cloudSync=\(cloudSyncEnabled) width=\(Int(width)) -> h720=\(h720) h738=\(h738) h820=\(h820)")

                XCTAssertLessThanOrEqual(
                    h720,
                    720,
                    "DashboardSettingsView (cloudSync=\(cloudSyncEnabled), width=\(width)) must fit inside 720pt toolbar-buffered viewport (got \(h720))"
                )
                XCTAssertLessThanOrEqual(
                    h738,
                    738,
                    "DashboardSettingsView (cloudSync=\(cloudSyncEnabled), width=\(width)) must fit inside default 738pt viewport (got \(h738))"
                )
                XCTAssertGreaterThanOrEqual(
                    h738,
                    645,
                    "DashboardSettingsView (cloudSync=\(cloudSyncEnabled), width=\(width)) should fill default 738pt viewport without excessive bottom whitespace (got \(h738))"
                )
                XCTAssertGreaterThan(
                    h820,
                    h738,
                    "DashboardSettingsView height should scale up smoothly at taller 820pt viewport"
                )
                XCTAssertLessThanOrEqual(
                    h820,
                    820,
                    "DashboardSettingsView (cloudSync=\(cloudSyncEnabled), width=\(width)) must fit inside taller 820pt viewport (got \(h820))"
                )
            }
        }
    }

    func testShowInDockPreferencePersistenceAndAppDelegateLifecycle() throws {
        // 1. Default showInDock is true; launch opens Dashboard automatically, reopens on Dock click, and toggling persists
        let tempDir1 = try makeTempDir()
        let store1 = AppGroupSnapshotStore(overrideDirectoryURL: tempDir1)
        let vm1 = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store1,
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir1.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )
        XCTAssertTrue(vm1.bundle.preferences.showInDock)

        var appliedPolicies1: [NSApplication.ActivationPolicy] = []
        let delegate1 = GQuotaAppDelegate(
            viewModel: vm1,
            updaterController: AppUpdaterController.unsupportedStub(),
            applyActivationPolicy: { appliedPolicies1.append($0) }
        )
        defer { delegate1.tearDownForTesting() }

        delegate1.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        XCTAssertEqual(appliedPolicies1, [.regular])
        XCTAssertTrue(delegate1.isDashboardWindowVisible, "Default launch with showInDock=true must open Dashboard window")

        // Hide Dashboard window (simulating user closing window without quitting), then click Dock icon
        let dashboardWindow = try XCTUnwrap(delegate1.dashboardWindow)
        XCTAssertTrue(dashboardWindow.isVisible)
        XCTAssertFalse(dashboardWindow.delegate?.windowShouldClose?(dashboardWindow) ?? true)
        XCTAssertFalse(delegate1.isDashboardWindowVisible)

        XCTAssertTrue(delegate1.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
        XCTAssertTrue(delegate1.isDashboardWindowVisible, "Dock icon reopen must reveal Dashboard window when hidden")

        vm1.setShowInDock(false)
        XCTAssertFalse(vm1.bundle.preferences.showInDock)
        XCTAssertEqual(try store1.load()?.preferences.showInDock, false)
        XCTAssertEqual(appliedPolicies1, [.regular, .accessory], "Toggling showInDock off must immediately switch to .accessory")

        vm1.setShowInDock(true)
        XCTAssertTrue(vm1.bundle.preferences.showInDock)
        XCTAssertEqual(try store1.load()?.preferences.showInDock, true)
        XCTAssertEqual(appliedPolicies1, [.regular, .accessory, .regular], "Toggling showInDock on must immediately switch to .regular")
        delegate1.tearDownForTesting()

        // 2. Launch with persisted showInDock=false stays menu-bar-only and responds to gquota://dashboard deep link
        let tempDir2 = try makeTempDir()
        let store2 = AppGroupSnapshotStore(overrideDirectoryURL: tempDir2)
        let now = Date()
        try store2.save(QuotaSnapshotBundle(
            gemini: makeHealthyGeminiOutcome(now: now).snapshot,
            antigravity: makeHealthyAntigravityOutcome(now: now).snapshot,
            preferences: WidgetPreferences(showInDock: false),
            isSignedIn: true,
            updatedAt: now
        ))

        let vm2 = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store2,
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir2.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )
        XCTAssertFalse(vm2.bundle.preferences.showInDock)

        var appliedPolicies2: [NSApplication.ActivationPolicy] = []
        let delegate2 = GQuotaAppDelegate(
            viewModel: vm2,
            updaterController: AppUpdaterController.unsupportedStub(),
            applyActivationPolicy: { appliedPolicies2.append($0) }
        )
        defer { delegate2.tearDownForTesting() }

        delegate2.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        XCTAssertEqual(appliedPolicies2, [.accessory])
        XCTAssertFalse(delegate2.isDashboardWindowVisible, "Launch with showInDock=false must stay menu-bar-only")

        // Deep link: non-matching URLs must be ignored; gquota://dashboard opens & focuses Dashboard
        XCTAssertFalse(GQuotaAppDelegate.isDashboardDeepLink(URL(string: "https://example.com")!))
        XCTAssertFalse(GQuotaAppDelegate.isDashboardDeepLink(URL(string: "gquota://settings")!))
        XCTAssertTrue(GQuotaAppDelegate.isDashboardDeepLink(URL(string: "gquota://dashboard")!))

        delegate2.application(NSApp, open: [URL(string: "https://example.com")!])
        XCTAssertFalse(delegate2.isDashboardWindowVisible)

        delegate2.application(NSApp, open: [URL(string: "gquota://dashboard")!])
        XCTAssertTrue(delegate2.isDashboardWindowVisible, "Widget deep link gquota://dashboard must open Dashboard window")
    }

    func testDockIconStyleSelectionPersistenceAndAppDelegateSync() throws {
        let suiteName = "GQuotaDockIconTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }

        // Verify all 7 Dock icon assets exist in the main bundle
        for style in DockIconStyle.allCases {
            XCTAssertNotNil(
                NSImage(named: NSImage.Name(style.assetName)),
                "Missing Dock icon asset \(style.assetName) in bundle"
            )
        }

        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm1 = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            userDefaults: defaults,
            startSideEffects: false
        )
        XCTAssertEqual(vm1.bundle.preferences.dockIconStyle, .classic)

        var appliedIcons: [DockIconStyle] = []
        let delegate1 = GQuotaAppDelegate(
            viewModel: vm1,
            updaterController: AppUpdaterController.unsupportedStub(),
            applyActivationPolicy: { _ in },
            applyDockIcon: { appliedIcons.append($0) }
        )
        defer { delegate1.tearDownForTesting() }

        delegate1.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        XCTAssertEqual(appliedIcons, [.classic])

        // Switching Dock icon persists to both UserDefaults and AppGroupSnapshotStore and applies immediately
        vm1.setDockIconStyle(.auroraRing)
        XCTAssertEqual(vm1.bundle.preferences.dockIconStyle, .auroraRing)
        XCTAssertEqual(defaults.string(forKey: QuotaAppViewModel.dockIconStyleDefaultsKey), DockIconStyle.auroraRing.rawValue)
        XCTAssertEqual(try store.load()?.preferences.dockIconStyle, .auroraRing)
        XCTAssertEqual(appliedIcons, [.classic, .auroraRing])

        // Toggling showInDock off and back on re-applies the active custom Dock icon
        vm1.setShowInDock(false)
        vm1.setShowInDock(true)
        XCTAssertEqual(appliedIcons, [.classic, .auroraRing, .auroraRing])
        delegate1.tearDownForTesting()

        // Relaunch restores persisted custom Dock icon from store/UserDefaults
        let vm2 = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            userDefaults: defaults,
            startSideEffects: false
        )
        XCTAssertEqual(vm2.bundle.preferences.dockIconStyle, .auroraRing)

        var appliedIcons2: [DockIconStyle] = []
        let delegate2 = GQuotaAppDelegate(
            viewModel: vm2,
            updaterController: AppUpdaterController.unsupportedStub(),
            applyActivationPolicy: { _ in },
            applyDockIcon: { appliedIcons2.append($0) }
        )
        defer { delegate2.tearDownForTesting() }

        delegate2.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        XCTAssertEqual(appliedIcons2, [.auroraRing])
    }

    func testOpenSettingsRoutesToDashboardSettingsPane() throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let vm = QuotaAppViewModel(
            sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
            snapshotStore: store,
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: StubGeminiFetcher(outcome: makeHealthyGeminiOutcome()),
            antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome()),
            startSideEffects: false
        )

        let delegate = GQuotaAppDelegate(
            viewModel: vm,
            updaterController: AppUpdaterController.unsupportedStub(),
            applyActivationPolicy: { _ in }
        )
        defer { delegate.tearDownForTesting() }

        delegate.openSettings()
        XCTAssertTrue(delegate.isDashboardWindowVisible)
        XCTAssertEqual(delegate.dashboardSelection, .settings)

        // Subsequent openDashboard() without initialTab keeps current window visible
        delegate.openDashboard()
        XCTAssertTrue(delegate.isDashboardWindowVisible)

        // DashboardSettingsView renders cleanly in Light & Dark
        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let hosting = NSHostingView(
                rootView: DashboardSettingsView(
                    viewModel: vm,
                    updater: AppUpdaterController.unsupportedStub(),
                    onOpenSignIn: {},
                    onSignOut: {}
                )
                .frame(width: 900)
                .environment(\.gquotaLanguage, .zhHant)
            )
            hosting.appearance = NSAppearance(named: appearanceName)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.height, 200)
        }
    }

    static func resolveSettingsPreviewsOutputDirectory() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("gquota-settings-previews", isDirectory: true)
    }

    func testRenderDashboardSettingsCloudSyncPreviews() throws {
        let shouldRender = ProcessInfo.processInfo.environment["GQUOTA_RENDER_SETTINGS_PREVIEWS"] == "1"
        guard shouldRender else { return }

        let previewsDir = Self.resolveSettingsPreviewsOutputDirectory()
        try FileManager.default.createDirectory(at: previewsDir, withIntermediateDirectories: true)
        print("DASHBOARD_SETTINGS_PREVIEW_DIR=\(previewsDir.path)")

        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:00:00Z")!
        let updater = AppUpdaterController(startUpdater: false, previewCanCheckForUpdates: true)
        let launchAtLogin = LaunchAtLoginController(manager: MockLaunchAtLoginManager(initialStatus: .enabled), observeAppActivation: false)

        func makeViewModel(
            isSignedIn: Bool,
            syncCloudQuotas: Bool,
            theme: ThemePreference,
            cloudEnabled: Bool
        ) throws -> QuotaAppViewModel {
            let tempDir = try makeTempDir()
            let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
            let vm = QuotaAppViewModel(
                sessionStore: GoogleSessionStore(websiteDataStore: .nonPersistent()),
                snapshotStore: store,
                geminiAdapter: SuspendingGeminiFetcher(),
                antigravityAdapter: StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(now: now)),
                startSideEffects: false
            )
            vm.applyBundleForTesting(
                QuotaSnapshotBundle(
                    gemini: makeHealthyGeminiOutcome(now: now).snapshot,
                    antigravity: makeHealthyAntigravityOutcome(now: now).snapshot,
                    preferences: WidgetPreferences(
                        style: .bars,
                        theme: theme,
                        displayMode: .remaining,
                        showLocalTokens: true,
                        syncCloudQuotas: syncCloudQuotas
                    ),
                    isSignedIn: isSignedIn,
                    isGeminiSignedIn: isSignedIn,
                    isAntigravitySignedIn: isSignedIn,
                    accountDisplayLabel: isSignedIn ? GQuotaL10n.string(.accountLocalSessionLabel, language: .zhHant) : nil,
                    updatedAt: now
                )
            )
            if cloudEnabled {
                vm.applyCloudSyncStateForTesting(
                    isEnabled: true,
                    folderDisplayPath: "iCloud Drive / GQuota",
                    lastSyncedAt: now.addingTimeInterval(-12 * 60),
                    errorMessage: nil
                )
            } else {
                vm.applyCloudSyncStateForTesting(isEnabled: false)
            }
            return vm
        }

        func renderDashboardSettings(
            vm: QuotaAppViewModel,
            appearanceName: NSAppearance.Name,
            colorScheme: ColorScheme,
            filename: String
        ) throws {
            let width: CGFloat = 960
            let rootView = DashboardSettingsView(
                viewModel: vm,
                updater: updater,
                launchAtLogin: launchAtLogin,
                onOpenSignIn: {},
                onSignOut: {}
            )
            .frame(width: width)
            .background(AuroraPalette.containerBackground(for: colorScheme))
            .environment(\.colorScheme, colorScheme)
            .environment(\.gquotaLanguage, .zhHant)
            .environment(\.dashboardScrollEnabled, false)

            let hosting = NSHostingView(rootView: rootView)
            hosting.appearance = NSAppearance(named: appearanceName)
            hosting.frame = NSRect(x: 0, y: 0, width: width, height: 1200)
            hosting.layoutSubtreeIfNeeded()
            let minHeight: CGFloat = (vm.bundle.isSignedIn && vm.bundle.preferences.syncCloudQuotas) ? 850 : 640
            let fitHeight = max(minHeight, ceil(hosting.fittingSize.height))
            hosting.frame = NSRect(x: 0, y: 0, width: width, height: fitHeight)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: width, height: fitHeight),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearanceName)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()

            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds),
                  let pngData = { () -> Data? in
                      hosting.cacheDisplay(in: hosting.bounds, to: rep)
                      return rep.representation(using: .png, properties: [:])
                  }() else {
                window.contentView = nil
                window.close()
                XCTFail("Failed to render \(filename)")
                return
            }

            let outURL = previewsDir.appendingPathComponent(filename)
            try pngData.write(to: outURL, options: .atomic)
            XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))
            window.contentView = nil
            window.close()
        }

        try renderDashboardSettings(
            vm: makeViewModel(isSignedIn: true, syncCloudQuotas: true, theme: .light, cloudEnabled: false),
            appearanceName: .aqua,
            colorScheme: .light,
            filename: "dashboard_settings_cloud_sync_off_light_zh_hant.png"
        )
        try renderDashboardSettings(
            vm: makeViewModel(isSignedIn: true, syncCloudQuotas: true, theme: .light, cloudEnabled: true),
            appearanceName: .aqua,
            colorScheme: .light,
            filename: "dashboard_settings_cloud_sync_on_light_zh_hant.png"
        )
        try renderDashboardSettings(
            vm: makeViewModel(isSignedIn: true, syncCloudQuotas: true, theme: .dark, cloudEnabled: true),
            appearanceName: .darkAqua,
            colorScheme: .dark,
            filename: "dashboard_settings_cloud_sync_on_dark_zh_hant.png"
        )
        try renderDashboardSettings(
            vm: makeViewModel(isSignedIn: false, syncCloudQuotas: false, theme: .light, cloudEnabled: false),
            appearanceName: .aqua,
            colorScheme: .light,
            filename: "dashboard_settings_local_mode_cloud_sync_light_zh_hant.png"
        )
    }

    func testLaunchAtLoginControllerSyncsStatusTogglesAndHandlesErrors() throws {
        let mock = MockLaunchAtLoginManager(initialStatus: .notRegistered)
        let controller = LaunchAtLoginController(manager: mock, observeAppActivation: false)

        XCTAssertEqual(controller.status, .notRegistered)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertNil(controller.errorMessage)

        // 1. Register transitioning to .enabled
        mock.registerHandler = { mock.status = .enabled }
        controller.setEnabled(true)
        XCTAssertEqual(mock.registerCalls, 1)
        XCTAssertEqual(controller.status, .enabled)
        XCTAssertTrue(controller.isEnabled)
        XCTAssertNil(controller.errorMessage)

        // 2. Register transitioning to .requiresApproval + openSystemSettings()
        mock.status = .notRegistered
        controller.refreshStatus()
        XCTAssertEqual(controller.status, .notRegistered)

        mock.registerHandler = { mock.status = .requiresApproval }
        controller.setEnabled(true)
        XCTAssertEqual(controller.status, .requiresApproval)
        XCTAssertTrue(controller.isEnabled)

        controller.openSystemSettings()
        XCTAssertEqual(mock.openSettingsCalls, 1)

        // Simulate user approving in System Settings and returning to app
        mock.status = .enabled
        controller.refreshStatus()
        XCTAssertEqual(controller.status, .enabled)

        // 3. Unregister transitioning back to .notRegistered
        mock.unregisterHandler = { mock.status = .notRegistered }
        controller.setEnabled(false)
        XCTAssertEqual(mock.unregisterCalls, 1)
        XCTAssertEqual(controller.status, .notRegistered)
        XCTAssertFalse(controller.isEnabled)

        // 4. Registration error preserves manager truth and exposes localized error
        struct FakeLoginItemError: LocalizedError {
            var errorDescription: String? { "Operation not permitted" }
        }
        mock.registerHandler = { throw FakeLoginItemError() }
        controller.setEnabled(true)
        XCTAssertEqual(controller.status, .notRegistered)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertEqual(controller.errorMessage, "Operation not permitted")
    }

    func testLocalTokenParserDoesNotResolveUnauthorizedDirectoryWithoutBookmark() {
        let previousBookmark = UserDefaults.standard.data(forKey: LocalTokenParser.bookmarkDefaultsKey)
        UserDefaults.standard.removeObject(forKey: LocalTokenParser.bookmarkDefaultsKey)
        defer {
            if let previousBookmark {
                UserDefaults.standard.set(previousBookmark, forKey: LocalTokenParser.bookmarkDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: LocalTokenParser.bookmarkDefaultsKey)
            }
        }

        let parser = LocalTokenParser()
        XCTAssertFalse(parser.hasAuthorizedBookmark)
        XCTAssertNil(parser.resolveAuthorizedDirectoryURL())
    }

    func testAutoDetectedSubscriptionPlanAndManualOverrideLockInViewModel() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GQuotaAutoPlan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let geminiFetcher = StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(detectedPlan: .googleAIPro))
        let agyFetcher = StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(detectedPlan: .googleAIUltra))

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: AppGroupSnapshotStore(overrideDirectoryURL: tempDir),
            historyStore: UsageHistoryStore(baseDirectoryURL: tempDir.appendingPathComponent("History", isDirectory: true)),
            geminiAdapter: geminiFetcher,
            antigravityAdapter: agyFetcher,
            startSideEffects: false
        )

        let baseNow = Date()

        // 1. Antigravity takes priority over Gemini when both detect a plan
        await vm.performRefresh(isManual: true, bypassCooldown: true, now: baseNow)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlanSource, .automatic)
        XCTAssertEqual(vm.bundle.preferences.detectedSubscriptionPlan, .googleAIUltra)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .googleAIUltra)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 249.99, accuracy: 1e-6)

        // 2. When Antigravity detects nil, Gemini fallback applies
        agyFetcher.outcome = makeHealthyAntigravityOutcome(detectedPlan: nil)
        geminiFetcher.outcome = makeHealthyGeminiOutcome(detectedPlan: .freeOrPromo)
        await vm.performRefresh(isManual: true, bypassCooldown: true, now: baseNow.addingTimeInterval(120))
        XCTAssertEqual(vm.bundle.preferences.detectedSubscriptionPlan, .freeOrPromo)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .freeOrPromo)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 0.0, accuracy: 1e-6)

        // 3. Manual selection locks out background refresh overwrite
        vm.setSubscriptionPlan(.googleAIPro)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlanSource, .manual)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .googleAIPro)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 19.99, accuracy: 1e-6)

        agyFetcher.outcome = makeHealthyAntigravityOutcome(detectedPlan: .googleAIUltra)
        await vm.performRefresh(isManual: false, bypassCooldown: true, now: baseNow.addingTimeInterval(600))
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .googleAIPro, "Manual plan must not be overwritten by refresh")
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 19.99, accuracy: 1e-6)
        XCTAssertEqual(vm.bundle.preferences.detectedSubscriptionPlan, .googleAIUltra)

        // 4. Custom cost also locks out overwrite; re-enabling auto-detect restores detected Ultra
        vm.setSubscriptionMonthlyFeeUSD(35.0)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .custom)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlanSource, .manual)

        await vm.performRefresh(isManual: false, bypassCooldown: true, now: baseNow.addingTimeInterval(1200))
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .custom)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 35.0, accuracy: 1e-6)

        vm.enableAutomaticSubscriptionPlanDetection()
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlanSource, .automatic)
        XCTAssertEqual(vm.bundle.preferences.subscriptionPlan, .googleAIUltra)
        XCTAssertEqual(vm.bundle.preferences.subscriptionMonthlyFeeUSD, 249.99, accuracy: 1e-6)
    }

    func testGeminiPlanBadgeExtractionScriptExcludesChatAndEmails() async throws {
        let html = """
        <!doctype html>
        <html>
          <body>
            <header>
              <span class="plan-badge">Google AI Ultra</span>
              <span>user@gmail.com</span>
            </header>
            <chat-window>
              <model-response><p>Upgrade to Google AI Ultra or Google AI Pro</p></model-response>
            </chat-window>
          </body>
        </html>
        """
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let delegate = NavigationWaiter()
        webView.navigationDelegate = delegate
        let loaded = XCTestExpectation(description: "Loaded Gemini plan badge fixture")
        delegate.onFinish = { loaded.fulfill() }
        webView.loadHTMLString(html, baseURL: URL(string: "https://gemini.google.com/usage"))
        await fulfillment(of: [loaded], timeout: 5.0)

        let snippets = try await webView.evaluateJavaScript(GeminiWebAdapterV1.planBadgeExtractionScript) as? [String] ?? []
        XCTAssertFalse(snippets.contains(where: { $0.contains("user@gmail.com") }))
        XCTAssertFalse(snippets.contains(where: { $0.contains("Upgrade") }))
        XCTAssertEqual(SubscriptionTierDetector.detectFromDOMBadgeSnippets(snippets), .googleAIUltra)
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

    private func makeHealthyGeminiOutcome(
        now: Date = Date(),
        detectedPlan: SubscriptionPlanPreset? = nil
    ) -> GeminiWebAdapterV1.FetchOutcome {
        let snap = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.8, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.6, resetAt: now.addingTimeInterval(86400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "TestMac"
        )
        return GeminiWebAdapterV1.FetchOutcome(
            snapshot: snap,
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: false,
            detectedPlan: detectedPlan
        )
    }

    private func makeHealthyAntigravityOutcome(
        now: Date = Date(),
        detectedPlan: SubscriptionPlanPreset? = nil
    ) -> AntigravityWebAdapterV1.FetchOutcome {
        let snap = QuotaSnapshot(
            service: .antigravity,
            fiveHour: QuotaWindow(remainingRatio: 0.45, resetAt: now.addingTimeInterval(3600), windowDuration: QuotaWindow.fiveHourDuration),
            weekly: QuotaWindow(remainingRatio: 0.75, resetAt: now.addingTimeInterval(86400), windowDuration: QuotaWindow.weeklyDuration),
            dataSource: .accountSession,
            syncedAt: now,
            sourceDevice: "TestMac"
        )
        return AntigravityWebAdapterV1.FetchOutcome(
            snapshot: snap,
            redactedDiagnostic: nil,
            errorDetail: nil,
            hitRateLimit: false,
            requiresAuth: false,
            detectedPlan: detectedPlan
        )
    }

    func testSignedInOfflineErrorPreservesCachedQuotaAndNormalizesErrorDetail() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let t0 = ISO8601DateFormatter().date(from: "2026-12-23T08:00:00Z")!
        let t1 = t0.addingTimeInterval(600)

        let geminiStub = StubGeminiFetcher(outcome: makeHealthyGeminiOutcome(now: t0))
        let agyStub = StubAntigravityFetcher(outcome: makeHealthyAntigravityOutcome(now: t0))

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: geminiStub,
            antigravityAdapter: agyStub,
            startSideEffects: false
        )

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: t0)
        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .accountSession)
        XCTAssertEqual(vm.bundle.gemini.fiveHour.remainingRatio, 0.8, accuracy: 1e-9)
        XCTAssertEqual(vm.bundle.antigravity.fiveHour.remainingRatio, 0.45, accuracy: 1e-9)

        // Simulate transient -1005 network disconnect on both pools
        geminiStub.outcome = GeminiWebAdapterV1.FetchOutcome(
            snapshot: .parseError(service: .gemini, now: t1, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: "WebKit NSURLErrorDomain (-1005)",
            hitRateLimit: false,
            requiresAuth: false
        )
        agyStub.outcome = AntigravityWebAdapterV1.FetchOutcome(
            snapshot: .parseError(service: .antigravity, now: t1, device: "TestMac"),
            redactedDiagnostic: nil,
            errorDetail: "WebKit NSURLErrorDomain (-1005)",
            hitRateLimit: false,
            requiresAuth: false
        )

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: t1)

        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertTrue(vm.bundle.isGeminiSignedIn)
        XCTAssertTrue(vm.bundle.isAntigravitySignedIn)
        XCTAssertFalse(vm.isLocalOnlyMode)

        // Cached quota percentages & original sync timestamp must be preserved as .stale
        XCTAssertEqual(vm.bundle.gemini.dataSource, .stale)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .stale)
        XCTAssertEqual(vm.bundle.gemini.fiveHour.remainingRatio, 0.8, accuracy: 1e-9)
        XCTAssertEqual(vm.bundle.antigravity.fiveHour.remainingRatio, 0.45, accuracy: 1e-9)
        XCTAssertEqual(vm.bundle.gemini.syncedAt, t0)
        XCTAssertEqual(vm.bundle.antigravity.syncedAt, t0)

        // Raw WebKit NSURLErrorDomain string must never surface in UI error fields
        XCTAssertEqual(vm.bundle.geminiErrorDetail, GQuotaL10n.string(.errorNetworkConnectionLost))
        XCTAssertEqual(vm.bundle.antigravityErrorDetail, GQuotaL10n.string(.errorNetworkConnectionLost))
        XCTAssertEqual(vm.statusMessage, GQuotaL10n.string(.errorNetworkConnectionLost))
        XCTAssertFalse(vm.statusMessage?.contains("NSURLErrorDomain") ?? true)
    }

    func testSignedInOfflineWithoutCacheKeepsSignedInAndNormalizesErrorDetail() async throws {
        let tempDir = try makeTempDir()
        let store = AppGroupSnapshotStore(overrideDirectoryURL: tempDir)
        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)

        let now = ISO8601DateFormatter().date(from: "2026-12-23T08:15:00Z")!
        let geminiStub = StubGeminiFetcher(
            outcome: GeminiWebAdapterV1.FetchOutcome(
                snapshot: .parseError(service: .gemini, now: now, device: "TestMac"),
                redactedDiagnostic: nil,
                errorDetail: "WebKit NSURLErrorDomain (-1005)",
                hitRateLimit: false,
                requiresAuth: false
            )
        )
        let agyStub = StubAntigravityFetcher(
            outcome: AntigravityWebAdapterV1.FetchOutcome(
                snapshot: .parseError(service: .antigravity, now: now, device: "TestMac"),
                redactedDiagnostic: nil,
                errorDetail: "WebKit NSURLErrorDomain (-1005)",
                hitRateLimit: false,
                requiresAuth: false
            )
        )

        let vm = QuotaAppViewModel(
            sessionStore: sessionStore,
            snapshotStore: store,
            geminiAdapter: geminiStub,
            antigravityAdapter: agyStub,
            startSideEffects: false
        )

        await vm.performRefresh(isManual: true, bypassCooldown: true, now: now)

        XCTAssertTrue(vm.bundle.isSignedIn)
        XCTAssertFalse(vm.isLocalOnlyMode)
        XCTAssertEqual(vm.bundle.gemini.dataSource, .parseError)
        XCTAssertEqual(vm.bundle.antigravity.dataSource, .parseError)
        XCTAssertFalse(vm.bundle.gemini.hasUsableQuota)
        XCTAssertFalse(vm.bundle.antigravity.hasUsableQuota)
        XCTAssertEqual(vm.bundle.geminiErrorDetail, GQuotaL10n.string(.errorNetworkConnectionLost))
        XCTAssertEqual(vm.bundle.antigravityErrorDetail, GQuotaL10n.string(.errorNetworkConnectionLost))
        XCTAssertFalse(vm.statusMessage?.contains("NSURLErrorDomain") ?? true)
    }

    func testAntigravityWebAdapterAutoTraversesMovedQuotaTabAndCachesSuccessfulTab() async throws {
        let suiteName = "com.gquota.tests.agy.adaptive.\(UUID().uuidString)"
        let testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gquota-agy-adaptive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock {
            testDefaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let rulesService = WebAdapterRulesService(
            cacheFileURL: tempDir.appendingPathComponent("rules_cache.json"),
            userDefaults: testDefaults,
            remoteURLProvider: { nil }
        )

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        await setDummyGoogleCookie(on: sessionStore)
        let fixedNow = ISO8601DateFormatter().date(from: "2026-12-23T02:00:00Z")!

        // Simulate Google moving quota panel out of "Usage" into "Billing", while keeping PII in sidebar
        let html = """
        <!doctype html>
        <html>
          <head><title>Antigravity Workspace</title></head>
          <body>
            <nav>
              <button type="button" onclick="window.__clicks = (window.__clicks || []).concat(['usage']); document.getElementById('panel').innerHTML = '<p>Empty renamed usage page</p>';">Usage</button>
              <button type="button" onclick="window.__clicks = (window.__clicks || []).concat(['billing']); document.getElementById('panel').innerHTML = '<section><h2>Models &amp; Usage</h2><div><h3>Gemini Models</h3><p>Weekly limit remaining</p><p>Refreshes in 2 days, 13 hours.</p><span>64%</span><p>Five hour limit remaining</p><span>92%</span></div><div><h3>Claude and GPT models</h3><p>Weekly limit remaining</p><p>Refreshes in 5 days, 15 hours.</p><span>51%</span><p>Five hour limit remaining</p><span>88%</span></div></section>';">Billing</button>
              <a href="/proj">TopSecretClientProject</a>
              <span>private.user@corp.example</span>
            </nav>
            <div id="panel"><p>Welcome home</p></div>
            <div class="chat-history"><p>confidential prompt text</p></div>
          </body>
        </html>
        """
        let stubServer = try LocalWebStubServer(
            htmlBody: html,
            apiPathSubstring: "unusedEndpoint",
            apiResponseBody: "{}"
        )
        addTeardownBlock { stubServer.stop() }
        let port = try await stubServer.start()
        let testURL = URL(string: "http://127.0.0.1:\(port)/")!

        let adapter = AntigravityWebAdapterV1(
            sessionStore: sessionStore,
            rulesService: rulesService,
            postFinishGraceSeconds: 6.0,
            homeWaitBeforeSettingsNavSeconds: 0.1,
            settingsNavWaitSeconds: 2.0,
            allowLoopbackSettingsNavigationForTesting: true
        )

        // First run: traverses Usage (empty) -> Billing (hits Models & Usage DOM), parses both pools, caches "billing"
        let firstOutcome = await adapter.fetchSnapshot(
            url: testURL,
            previous: .unauthenticated(service: .antigravity, now: fixedNow),
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(firstOutcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(firstOutcome.snapshot.weekly.remainingRatio, 0.64, accuracy: 1e-6)
        XCTAssertEqual(firstOutcome.snapshot.fiveHour.remainingRatio, 0.92, accuracy: 1e-6)
        XCTAssertEqual(firstOutcome.snapshot.secondaryPool?.weekly.remainingRatio ?? -1, 0.51, accuracy: 1e-6)
        XCTAssertEqual(firstOutcome.snapshot.secondaryPool?.fiveHour.remainingRatio ?? -1, 0.88, accuracy: 1e-6)
        XCTAssertEqual(rulesService.cachedRoute(for: .antigravity)?.tabKeyword, "billing")

        let firstSummary = try XCTUnwrap(adapter.lastInterceptSummary)
        XCTAssertTrue(firstSummary.contains("rules_version=\(rulesService.status.version)"))
        XCTAssertTrue(firstSummary.contains("cached_tab=billing"))
        XCTAssertFalse(firstSummary.contains("private.user@corp.example"))
        XCTAssertFalse(firstSummary.contains("TopSecretClientProject"))
        XCTAssertFalse(firstSummary.contains("confidential prompt text"))
        XCTAssertFalse((firstOutcome.redactedDiagnostic ?? "").contains("private.user@corp.example"))

        // Second run: cached tab "billing" is prioritized directly on the very first click
        let secondOutcome = await adapter.fetchSnapshot(
            url: testURL,
            previous: firstOutcome.snapshot,
            localTokens: .zero,
            deviceName: "TestMac",
            now: fixedNow
        )
        XCTAssertEqual(secondOutcome.snapshot.dataSource, .accountSession)
        XCTAssertEqual(secondOutcome.snapshot.weekly.remainingRatio, 0.64, accuracy: 1e-6)
        let secondSummary = try XCTUnwrap(adapter.lastInterceptSummary)
        XCTAssertTrue(secondSummary.contains("cached_tab=billing"))
        XCTAssertTrue(
            secondSummary.contains("mTab=billing") && secondSummary.contains("visited=0"),
            "Second run should select cached 'billing' tab directly on the first visit: \(secondSummary)"
        )
    }

    func testGeminiWebAdapterIncludesRulesVersionAndUsesCustomRuleAnchor() async throws {
        let suiteName = "com.gquota.tests.gemini.rules.\(UUID().uuidString)"
        let testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gquota-gemini-rules-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock {
            testDefaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let rulesService = WebAdapterRulesService(
            cacheFileURL: tempDir.appendingPathComponent("rules_cache.json"),
            userDefaults: testDefaults,
            remoteURLProvider: { nil }
        )
        let customRulesJSON = """
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-28",
          "gemini": {
            "candidateURLs": ["https://gemini.google.com/usage"],
            "navigationTabKeywords": ["usage"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["custom_gemini_anchor"],
            "rpcKeywords": ["customGeminiUsageRPC"]
          },
          "antigravity": {
            "candidateURLs": ["https://antigravity.google.com/remote"],
            "navigationTabKeywords": ["usage", "billing"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["models & usage"],
            "rpcKeywords": ["quota"]
          }
        }
        """
        try rulesService.applyRulesData(Data(customRulesJSON.utf8))

        let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
        let adapter = GeminiWebAdapterV1(
            sessionStore: sessionStore,
            rulesService: rulesService,
            postFinishGraceSeconds: 0.2
        )
        let outcome = await adapter.fetchSnapshot(
            previous: .unauthenticated(service: .gemini),
            localTokens: .zero,
            deviceName: "TestMac"
        )
        XCTAssertTrue(outcome.requiresAuth)
        XCTAssertTrue(adapter.lastGraphQLInterceptSummary?.contains("rules_version=v1-2026-12-28") == true)

        let generatedHook = GeminiWebAdapterV1.makeNetworkHookScript(rule: rulesService.currentRules.gemini)
        XCTAssertTrue(generatedHook.contains("customGeminiUsageRPC"))
        let generatedExtraction = GeminiWebAdapterV1.makeUsageExtractionScript(rule: rulesService.currentRules.gemini)
        XCTAssertTrue(generatedExtraction.contains("custom_gemini_anchor"))
    }
}

// MARK: - Test Doubles

private final class MockLaunchAtLoginManager: LaunchAtLoginManaging, @unchecked Sendable {
    private let lock = NSLock()
    private var _status: LaunchAtLoginStatus
    private var _registerCalls = 0
    private var _unregisterCalls = 0
    private var _openSettingsCalls = 0
    var registerHandler: (() throws -> Void)?
    var unregisterHandler: (() throws -> Void)?

    init(initialStatus: LaunchAtLoginStatus = .notRegistered) {
        self._status = initialStatus
    }

    var status: LaunchAtLoginStatus {
        get { lock.withLock { _status } }
        set { lock.withLock { _status = newValue } }
    }

    var currentStatus: LaunchAtLoginStatus { status }
    var registerCalls: Int { lock.withLock { _registerCalls } }
    var unregisterCalls: Int { lock.withLock { _unregisterCalls } }
    var openSettingsCalls: Int { lock.withLock { _openSettingsCalls } }

    func register() throws {
        lock.withLock { _registerCalls += 1 }
        try registerHandler?()
    }

    func unregister() throws {
        lock.withLock { _unregisterCalls += 1 }
        try unregisterHandler?()
    }

    func openSystemSettingsLoginItems() {
        lock.withLock { _openSettingsCalls += 1 }
    }
}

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
