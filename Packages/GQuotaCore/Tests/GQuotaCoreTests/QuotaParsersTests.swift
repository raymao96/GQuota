import XCTest
@testable import GQuotaCore

final class QuotaParsersTests: XCTestCase {
    func testGeminiStructuredJSONAndUsedPercent() {
        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:00:00Z")!
        let json = """
        {
          "fiveHourUsedPercent": 18,
          "fiveHourResetSeconds": 7500,
          "weeklyRemainingPercent": 58,
          "weeklyResetSeconds": 385200
        }
        """

        let result = GeminiQuotaParser.parse(payload: json, now: now)
        guard case .parsed(let fh, let wk) = result else {
            return XCTFail("Expected parsed Gemini result, got \(result)")
        }
        XCTAssertEqual(fh.remainingRatio, 0.82, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.58, accuracy: 1e-9)
        XCTAssertEqual(fh.resetAt.timeIntervalSince(now), 7500, accuracy: 1e-6)
    }

    func testGeminiGraphQLGetUsageInfoPoolsParsing() {
        let now = ISO8601DateFormatter().date(from: "2026-12-09T08:00:00Z")!

        // 1. Standard data.viewer.rpcs.getUsageInfo.pools with percentageUsed 0.71 and 0
        let standardGraphQL = """
        )]}'
        {
          "data": {
            "viewer": {
              "rpcs": {
                "getUsageInfo": {
                  "pools": [
                    {
                      "budgetPoolType": "GXU_FIVE_HOURLY",
                      "percentageUsed": 0.71,
                      "gxu": {
                        "windowRefreshesAt": "2026-12-09T11:30:00.500Z"
                      }
                    },
                    {
                      "budgetPoolType": "GXU_WEEKLY",
                      "percentageUsed": 0,
                      "gxu": {
                        "windowRefreshesAt": "2026-12-14T00:00:00Z"
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: standardGraphQL, now: now) else {
            return XCTFail("Expected parsed GraphQL getUsageInfo pools")
        }
        XCTAssertEqual(fh.remainingRatio, 0.29, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(fh.resetAt.timeIntervalSince1970, ISO8601DateFormatter().date(from: "2026-12-09T11:30:00Z")!.timeIntervalSince1970 + 0.5, accuracy: 0.01)
        XCTAssertEqual(wk.resetAt, ISO8601DateFormatter().date(from: "2026-12-14T00:00:00Z"))

        // 2. Top-level viewer fallback, poolType/type, percentageUsed == 1.0 (exhausted -> 0% remaining) and 0..100 scaling
        let topLevelViewerGraphQL = """
        {
          "viewer": {
            "rpcs": {
              "getUsageInfo": {
                "pools": [
                  {
                    "poolType": "GXU_FIVE_HOURLY",
                    "percentageUsed": 1.0,
                    "windowRefreshesAt": "2026-12-09T13:00:00Z"
                  },
                  {
                    "type": "GXU_WEEKLY",
                    "percentageUsed": 25.0,
                    "gxu": {
                      "windowRefreshesAt": "2026-12-15T06:00:00Z"
                    }
                  }
                ]
              }
            }
          }
        }
        """
        guard case .parsed(let fh2, let wk2) = GeminiQuotaParser.parse(payload: topLevelViewerGraphQL, now: now) else {
            return XCTFail("Expected parsed top-level viewer GraphQL pools")
        }
        XCTAssertEqual(fh2.remainingRatio, 0.0, accuracy: 1e-9)
        XCTAssertEqual(wk2.remainingRatio, 0.75, accuracy: 1e-9)

        // 3. GraphQL unauthenticated error
        let unauthGraphQL = """
        {
          "data": { "viewer": null },
          "errors": [{ "message": "UNAUTHENTICATED", "extensions": { "httpStatus": 401 } }]
        }
        """
        XCTAssertEqual(GeminiQuotaParser.parse(payload: unauthGraphQL, now: now), .authRequired)
    }

    func testGeminiHTMLFixtureAndDegradation() {
        let now = Date()
        let html = """
        <html><body>
          <div class="usage-panel">
            <p>5H limit: 78% remaining · resets in 2h 14m</p>
            <p>Weekly limit: 64% remaining · resets in 3d 8h</p>
          </div>
        </body></html>
        """
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: html, now: now) else {
            return XCTFail("Expected parsed HTML usage")
        }
        XCTAssertEqual(fh.remainingRatio, 0.78, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.64, accuracy: 1e-9)
        XCTAssertEqual(fh.resetAt.timeIntervalSince(now), 2 * 3600 + 14 * 60, accuracy: 1)

        // Auth required redirect detection
        let loginHTML = "<html><title>Sign in - Google Accounts</title><form action='https://accounts.google.com/v3/signin'></form></html>"
        XCTAssertEqual(GeminiQuotaParser.parse(payload: loginHTML, now: now), .authRequired)

        // Rate limit detection
        XCTAssertEqual(GeminiQuotaParser.parse(payload: "HTTP 429 Too Many Requests", now: now), .rateLimited)

        // Unrecognized HTML degrades cleanly to parseError
        if case .parseError = GeminiQuotaParser.parse(payload: "<div>Unexpected layout</div>", now: now) {
            // pass
        } else {
            XCTFail("Expected parseError for unknown markup")
        }

        // Redacted summary must strip secret values/emails
        let secretJSON = """
        {"email":"private@example.com","token":"secret_value_123","nested":{"fiveHour":82}}
        """
        let redacted = GeminiQuotaParser.redactedStructureSummary(from: secretJSON)
        XCTAssertFalse(redacted.contains("private@example.com"))
        XCTAssertFalse(redacted.contains("secret_value_123"))
        XCTAssertFalse(redacted.contains("82"))
        XCTAssertTrue(redacted.contains("fiveHour"))
    }

    func testGeminiParserIgnoresSidebarAndChatFalsePositives() {
        let now = Date()
        let chatAndSidebarHTML = """
        <html><body>
          <bard-sidenav>
            <nav>
              <a href="/app/1">5h 50% remaining and week 80% remaining</a>
            </nav>
          </bard-sidenav>
          <aside>5H limit: 12% remaining · Weekly limit: 34% remaining</aside>
          <chat-window>
            <user-query><p>Can you check 5h 50% and week 80%?</p></user-query>
            <model-response><p>5H limit: 50% remaining, Weekly limit: 80% remaining. Also session expired.</p></model-response>
          </chat-window>
          <textarea>5h 99% week 99%</textarea>
        </body></html>
        """

        if case .parseError = GeminiQuotaParser.parse(payload: chatAndSidebarHTML, now: now) {
            // Expected: sidebar and chat text must not be misparsed as quota or auth failure
        } else {
            XCTFail("Expected parseError when only sidebar/chat containers mention 5h/week percentages")
        }

        let mixedHTMLWithRealPanel = """
        <html><body>
          <bard-sidenav><nav>5h 10% remaining · week 10% remaining</nav></bard-sidenav>
          <model-response><p>5h 20% remaining · week 20% remaining</p></model-response>
          <div class="usage-panel" data-usage="true">
            <p>5H limit: 78% remaining · resets in 2h 14m</p>
            <p>Weekly limit: 64% remaining · resets in 3d 8h</p>
          </div>
        </body></html>
        """

        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: mixedHTMLWithRealPanel, now: now) else {
            return XCTFail("Expected real usage-panel to parse after stripping sidebar/chat containers")
        }
        XCTAssertEqual(fh.remainingRatio, 0.78, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.64, accuracy: 1e-9)
    }

    func testGeminiParserDoesNotMisclassifySignedInPageWithAccountsLinksAsAuthRequired() {
        let now = Date()
        let signedInHTMLWithAccountsLinks = """
        https://gemini.google.com/usage
        Gemini
        <html><body>
          <header>
            <a href="https://accounts.google.com/SignOutOptions?hl=en&continue=https://gemini.google.com/usage">Account</a>
            <a href="https://accounts.google.com/ServiceLogin?continue=https://gemini.google.com/usage">Add account</a>
          </header>
          <main><div>Usage view loading asynchronously...</div></main>
        </body></html>
        """
        let result = GeminiQuotaParser.parse(payload: signedInHTMLWithAccountsLinks, now: now)
        if case .parseError = result {
            // Expected: presence of accounts.google.com/ links inside signed-in page must NOT return .authRequired
        } else {
            XCTFail("Signed-in page containing accounts.google.com links must not be misclassified as .authRequired, got \(result)")
        }

        // Redirected first-line URL to accounts.google.com MUST still return .authRequired
        let redirectedPayload = """
        https://accounts.google.com/v3/signin/identifier?continue=https://gemini.google.com/usage
        Sign in - Google Accounts
        """
        XCTAssertEqual(GeminiQuotaParser.parse(payload: redirectedPayload, now: now), .authRequired)
    }

    func testGeminiParserExcludesPreloadedExpectedQueryDefinitionAndParsesSSRScripts() {
        let now = ISO8601DateFormatter().date(from: "2026-12-09T10:00:00Z")!

        // 1. Preloaded expected + querySignature JSON must be excluded (never treated as quota or diagnostic structure)
        let queryDefJSON = """
        {
          "expected": {
            "queryName": "UsagePageQuery",
            "surface": "GEMINI_USAGE_SETTINGS_UPGRADE_BANNER"
          },
          "querySignature": "sig_abc123",
          "variables": {
            "includeUsageLimits": true
          }
        }
        """
        XCTAssertTrue(GeminiQuotaParser.isPreloadedQueryDefinitionJSON(queryDefJSON))
        if case .parseError = GeminiQuotaParser.parse(payload: queryDefJSON, now: now) {
            // Expected
        } else {
            XCTFail("Expected parseError for preloaded query definition JSON")
        }
        let redactedDef = GeminiQuotaParser.redactedStructureSummary(from: queryDefJSON)
        XCTAssertFalse(redactedDef.contains("includeUsageLimits"))
        XCTAssertEqual(redactedDef, "<ignored preloaded query definition>")

        // 1b. Nested expected + querySignature across child objects must also be excluded recursively
        let nestedQueryDefJSON = """
        {
          "wrapper": {
            "expected": {
              "queryName": "UsageLimitsQuery"
            }
          },
          "metadata": {
            "querySignature": "sig_nested_abc"
          },
          "variables": {
            "includeUsageLimits": true
          }
        }
        """
        XCTAssertTrue(GeminiQuotaParser.isPreloadedQueryDefinitionJSON(nestedQueryDefJSON))
        XCTAssertEqual(GeminiQuotaParser.redactedStructureSummary(from: nestedQueryDefJSON), "<ignored preloaded query definition>")

        // 2. HTML containing preloaded expected query definition script PLUS non-JSON SSR <script> with getUsageInfo / GXU_FIVE_HOURLY
        let htmlWithQueryDefAndSSRScript = """
        <!doctype html>
        <html>
          <head><title>Gemini Usage</title></head>
          <body>
            <script type="application/json">\(queryDefJSON)</script>
            <script>
              AF_initDataCallback({
                key: 'ds:usage',
                data: {
                  "user": { "email": "user@example.com", "cookie": "SID=secret" },
                  "viewer": {
                    "rpcs": {
                      "getUsageInfo": {
                        "pools": [
                          {
                            "budgetPoolType": "GXU_FIVE_HOURLY",
                            "percentageUsed": 0.42,
                            "gxu": { "windowRefreshesAt": "2026-12-09T14:00:00Z" }
                          },
                          {
                            "budgetPoolType": "GXU_WEEKLY",
                            "percentageUsed": 0.15,
                            "gxu": { "windowRefreshesAt": "2026-12-16T00:00:00Z" }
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
        """
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: htmlWithQueryDefAndSSRScript, now: now) else {
            return XCTFail("Expected parsed quota from SSR <script> while skipping query definition JSON")
        }
        XCTAssertEqual(fh.remainingRatio, 0.58, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.85, accuracy: 1e-9)

        // 3. Escaped JSON inside SSR <script>
        let escapedSSRHTML = """
        <html><body>
          <script>
            window.__DATA__ = JSON.parse("{\\"getUsageInfo\\":{\\"pools\\":[{\\"budgetPoolType\\":\\"GXU_FIVE_HOURLY\\",\\"percentageUsed\\":0.2,\\"windowRefreshesAt\\":\\"2026-12-09T15:00:00Z\\"},{\\"budgetPoolType\\":\\"GXU_WEEKLY\\",\\"percentageUsed\\":0.1,\\"windowRefreshesAt\\":\\"2026-12-16T00:00:00Z\\"}]}}");
          </script>
        </body></html>
        """
        guard case .parsed(let fhEsc, let wkEsc) = GeminiQuotaParser.parse(payload: escapedSSRHTML, now: now) else {
            return XCTFail("Expected parsed quota from escaped SSR <script>")
        }
        XCTAssertEqual(fhEsc.remainingRatio, 0.80, accuracy: 1e-9)
        XCTAssertEqual(wkEsc.remainingRatio, 0.90, accuracy: 1e-9)
    }

    func testAntigravityArchiveParserRejectsCreditsOnlyFallbackAndParsesFullQuota() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-08T18:00:00Z")!
        let realSchemaFixture = """
        {
          "version": "2.0.0",
          "updatedAt": "2026-12-08 20:42:53",
          "planStatus": {
            "tierKey": "pro",
            "promptCredits": { "available": 500, "monthly": 50000 },
            "flowCredits": { "available": 100, "monthly": 150000 },
            "quotaPoolDisplay": { "subGroupLabel": "Google AI Pro · 1x" },
            "updatedAt": "2026-12-08T12:42:53Z"
          }
        }
        """.data(using: .utf8)!

        let res = AntigravityArchiveParser.parse(data: realSchemaFixture, now: now)
        XCTAssertEqual(res, .parseError(reason: AntigravityArchiveParser.creditsOnlyErrorReason))

        // Explicit payload missing reset timestamps must also degrade to parseError (never synthesize +5H/+7D)
        let missingResetFixture = """
        {
          "fiveHourRemainingRatio": 0.42,
          "weeklyRemainingRatio": 0.85
        }
        """.data(using: .utf8)!
        if case .parseError = AntigravityArchiveParser.parse(data: missingResetFixture, now: now) {
            // pass
        } else {
            XCTFail("Expected parseError when reset timestamps are missing")
        }

        let explicitFixture = """
        {
          "fiveHourRemainingRatio": 0.42,
          "weeklyRemainingRatio": 0.85,
          "fiveHourResetAt": "2026-12-08T22:00:00Z",
          "weeklyResetAt": "2026-12-12T04:00:00Z",
          "tierLabel": "Antigravity Pro"
        }
        """.data(using: .utf8)!

        guard case .fullQuota(let fh, let wk, _, let tier2) = AntigravityArchiveParser.parse(data: explicitFixture, now: now) else {
            return XCTFail("Expected fullQuota")
        }
        XCTAssertEqual(fh.remainingRatio, 0.42, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.85, accuracy: 1e-9)
        XCTAssertEqual(tier2, "Antigravity Pro")
    }

    func testLocalTokenArchiveParserV2AndV1() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let refDate = ISO8601DateFormatter().date(from: "2026-12-08T15:00:00Z")!

        let v2Fixture = """
        {
          "dailyMapBySource": {
            "all": {
              "2026-11-28": { "total": 999999 },
              "2026-12-02": { "total": 100000 },
              "2026-12-07": { "total": 200000 },
              "2026-12-08": { "total": 142000 }
            },
            "cli": {
              "2026-12-08": { "total": 42000 }
            },
            "desktop": {
              "2026-12-08": { "total": 100000 }
            }
          }
        }
        """.data(using: .utf8)!

        let breakdown = try XCTUnwrap(LocalTokenArchiveParser.parse(data: v2Fixture, referenceDate: refDate, calendar: cal))
        XCTAssertEqual(breakdown.combined.todayTokens, 142_000)
        // 2026-12-02..2026-12-08 inclusive (7 days): 100k + 200k + 142k = 442k (2026-11-28 excluded)
        XCTAssertEqual(breakdown.combined.weekTokens, 442_000)
        XCTAssertEqual(breakdown.cliOnly.todayTokens, 42_000)
        XCTAssertEqual(breakdown.desktopOnly.todayTokens, 100_000)
    }

    func testGeminiParserWordBoundaryPrevents15HoursFalseMatch() {
        let now = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!

        let fifteenHoursText = "Claude and GPT models Weekly limit remaining Refreshes in 5 days, 15 hours. 52%"
        if case .parseError = GeminiQuotaParser.parse(payload: fifteenHoursText, now: now) {
            // Expected: "15 hours" must NOT match "5 hour" label
        } else {
            XCTFail("Expected parseError; '15 hours. 52%' must not be misparsed as 5H 52%")
        }

        let twentyFiveHoursText = "Weekly limit: 60% remaining · resets in 25 hours. 40%"
        if case .parseError = GeminiQuotaParser.parse(payload: twentyFiveHoursText, now: now) {
            // Expected: "25 hours" must NOT match "5 hour" label
        } else {
            XCTFail("Expected parseError; '25 hours. 40%' must not be misparsed as 5H 40%")
        }

        let validSpaceLabelText = "5 hour limit: 88% remaining · resets in 3h 15m\nWeekly limit: 64% remaining · resets in 2d 13h"
        guard case .parsed(let fh, let wk) = GeminiQuotaParser.parse(payload: validSpaceLabelText, now: now) else {
            return XCTFail("Expected valid '5 hour' label with word boundary to parse")
        }
        XCTAssertEqual(fh.remainingRatio, 0.88, accuracy: 1e-9)
        XCTAssertEqual(wk.remainingRatio, 0.64, accuracy: 1e-9)
        XCTAssertEqual(fh.resetAt.timeIntervalSince(now), 3 * 3600 + 15 * 60, accuracy: 1.0)
        XCTAssertEqual(wk.resetAt.timeIntervalSince(now), 2 * 86_400 + 13 * 3600, accuracy: 1.0)
    }
}
