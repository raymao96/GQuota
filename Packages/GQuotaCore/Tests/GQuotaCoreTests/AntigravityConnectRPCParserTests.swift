import XCTest
@testable import GQuotaCore

final class AntigravityConnectRPCParserTests: XCTestCase {
    func testParseRetrieveUserQuotaSummaryNormalDualPoolResponse() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-09T06:45:00Z")!
        let json = """
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  {
                    "bucketId": "gemini-weekly",
                    "window": "weekly",
                    "remainingFraction": 0.7089333,
                    "resetTime": "2026-12-13T02:00:18Z"
                  },
                  {
                    "bucketId": "gemini-5h",
                    "window": "5h",
                    "remainingFraction": 0.85812575,
                    "resetTime": "2026-12-09T09:17:54Z"
                  }
                ]
              },
              {
                "displayName": "Claude and GPT models",
                "buckets": [
                  {
                    "bucketId": "3p-weekly",
                    "window": "weekly",
                    "remainingFraction": 0.51609194,
                    "resetTime": "2026-12-16T04:21:29Z"
                  },
                  {
                    "bucketId": "3p-5h",
                    "window": "5h",
                    "remainingFraction": 0.03218396,
                    "resetTime": "2026-12-09T09:21:29Z"
                  }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let result = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: json, now: now)
        guard case .parsed(let gemini, let antigravity) = result else {
            return XCTFail("Expected .parsed result, got \(result)")
        }

        let g = try XCTUnwrap(gemini)
        XCTAssertEqual(g.pool, .gemini)
        XCTAssertEqual(g.fiveHour.remainingRatio, 0.85812575, accuracy: 1e-7)
        XCTAssertEqual(g.weekly.remainingRatio, 0.7089333, accuracy: 1e-7)
        XCTAssertEqual(g.fiveHour.resetAt, ISO8601DateFormatter().date(from: "2026-12-09T09:17:54Z"))
        XCTAssertEqual(g.weekly.resetAt, ISO8601DateFormatter().date(from: "2026-12-13T02:00:18Z"))

        let a = try XCTUnwrap(antigravity)
        XCTAssertEqual(a.pool, .antigravity)
        XCTAssertEqual(a.fiveHour.remainingRatio, 0.03218396, accuracy: 1e-7)
        XCTAssertEqual(a.weekly.remainingRatio, 0.51609194, accuracy: 1e-7)
        XCTAssertEqual(a.fiveHour.resetAt, ISO8601DateFormatter().date(from: "2026-12-09T09:21:29Z"))
        XCTAssertEqual(a.weekly.resetAt, ISO8601DateFormatter().date(from: "2026-12-16T04:21:29Z"))
    }

    func testProto3OmittedRemainingFractionTreatedAsZeroPercentNotDropped() throws {
        // Also tests top-level `groups` envelope without `response` wrapper
        let json = """
        {
          "groups": [
            {
              "displayName": "Gemini Models",
              "buckets": [
                {
                  "bucketId": "gemini-5h",
                  "window": "5h",
                  "resetTime": "2026-12-09T09:17:54Z"
                },
                {
                  "bucketId": "gemini-weekly",
                  "window": "weekly",
                  "remainingFraction": 0.42,
                  "resetTime": "2026-12-13T02:00:18Z"
                }
              ]
            },
            {
              "displayName": "Claude and GPT models",
              "buckets": [
                {
                  "bucketId": "3p-5h",
                  "window": "5h",
                  "resetTime": "2026-12-09T09:21:29Z"
                },
                {
                  "bucketId": "3p-weekly",
                  "window": "weekly",
                  "resetTime": "2026-12-16T04:21:29Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8)!

        let result = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: json)
        guard case .parsed(let gemini, let antigravity) = result else {
            return XCTFail("Expected .parsed even when proto3 omits zero remainingFraction, got \(result)")
        }

        let g = try XCTUnwrap(gemini)
        XCTAssertEqual(g.fiveHour.remainingRatio, 0.0, accuracy: 1e-9)
        XCTAssertEqual(g.weekly.remainingRatio, 0.42, accuracy: 1e-9)

        let a = try XCTUnwrap(antigravity)
        XCTAssertEqual(a.fiveHour.remainingRatio, 0.0, accuracy: 1e-9)
        XCTAssertEqual(a.weekly.remainingRatio, 0.0, accuracy: 1e-9)
    }

    func testDisabledBucketsAndGroupsAreFiltered() throws {
        let json = """
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  {
                    "bucketId": "gemini-5h-disabled",
                    "window": "5h",
                    "remainingFraction": 0.99,
                    "resetTime": "2026-12-09T09:17:54Z",
                    "disabled": true
                  },
                  {
                    "bucketId": "gemini-5h-active",
                    "window": "5h",
                    "remainingFraction": 0.25,
                    "resetTime": "2026-12-09T09:17:54Z",
                    "disabled": false
                  },
                  {
                    "bucketId": "gemini-weekly",
                    "window": "weekly",
                    "remainingFraction": 0.60,
                    "resetTime": "2026-12-13T02:00:18Z"
                  }
                ]
              },
              {
                "displayName": "Claude and GPT models",
                "disabled": true,
                "buckets": [
                  {
                    "bucketId": "3p-5h",
                    "window": "5h",
                    "remainingFraction": 0.80,
                    "resetTime": "2026-12-09T09:21:29Z"
                  },
                  {
                    "bucketId": "3p-weekly",
                    "window": "weekly",
                    "remainingFraction": 0.80,
                    "resetTime": "2026-12-16T04:21:29Z"
                  }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let result = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: json)
        guard case .parsed(let gemini, let antigravity) = result else {
            return XCTFail("Expected .parsed with disabled items filtered")
        }

        let g = try XCTUnwrap(gemini)
        XCTAssertEqual(g.fiveHour.remainingRatio, 0.25, accuracy: 1e-9)
        XCTAssertEqual(g.weekly.remainingRatio, 0.60, accuracy: 1e-9)
        XCTAssertNil(antigravity, "Disabled group must be skipped")
    }

    func testInvalidJSONDegradesToParseError() {
        let garbage = Data("not-json".utf8)
        if case .parseError = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: garbage) {
            // pass
        } else {
            XCTFail("Expected parseError for invalid JSON")
        }

        let empty = Data()
        if case .parseError = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: empty) {
            // pass
        } else {
            XCTFail("Expected parseError for empty payload")
        }

        let emptyGroups = Data(#"{"response":{"groups":[]}}"#.utf8)
        if case .parseError = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: emptyGroups) {
            // pass
        } else {
            XCTFail("Expected parseError for empty groups")
        }
    }

    func testParseRetrieveUserQuotaSummaryWithNestedRemainingObject() throws {
        let json = """
        {
          "response": {
            "groups": [
              {
                "displayName": "Gemini Models",
                "buckets": [
                  {
                    "bucketId": "gemini-5h",
                    "window": "5h",
                    "remaining": {
                      "remainingFraction": 0.64,
                      "resetTime": "2026-12-09T12:00:00Z"
                    }
                  },
                  {
                    "bucketId": "gemini-weekly",
                    "window": "weekly",
                    "remaining": {
                      "remainingFraction": "0.82",
                      "windowRefreshesAt": "2026-12-14T00:00:00Z"
                    }
                  }
                ]
              },
              {
                "displayName": "Claude and GPT models",
                "buckets": [
                  {
                    "bucketId": "3p-5h",
                    "window": "5h",
                    "remaining": {
                      "remainingFraction": 0.37,
                      "resetTime": "2026-12-09T11:15:00Z"
                    }
                  },
                  {
                    "bucketId": "3p-weekly",
                    "window": "weekly",
                    "remaining": {
                      "remainingFraction": 0.71,
                      "resetTime": "2026-12-16T04:00:00Z"
                    }
                  }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let result = AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: json)
        guard case .parsed(let gemini, let antigravity) = result else {
            return XCTFail("Expected .parsed with nested remaining object, got \(result)")
        }

        let g = try XCTUnwrap(gemini)
        XCTAssertEqual(g.fiveHour.remainingRatio, 0.64, accuracy: 1e-9)
        XCTAssertEqual(g.weekly.remainingRatio, 0.82, accuracy: 1e-9)

        let a = try XCTUnwrap(antigravity)
        XCTAssertEqual(a.fiveHour.remainingRatio, 0.37, accuracy: 1e-9)
        XCTAssertEqual(a.weekly.remainingRatio, 0.71, accuracy: 1e-9)
        XCTAssertEqual(a.fiveHour.resetAt, ISO8601DateFormatter().date(from: "2026-12-09T11:15:00Z"))
    }

    func testParseRetrieveUserQuotaFallbackBuckets() throws {
        let json = """
        {
          "buckets": [
            {
              "modelId": "claude-sonnet-4-5",
              "remainingFraction": 0.44,
              "resetTime": "2026-12-09T12:30:00Z"
            },
            {
              "modelId": "gpt-4o",
              "remaining": {
                "remainingFraction": 0.68,
                "resetTime": "2026-12-09T13:00:00Z"
              }
            },
            {
              "modelId": "gemini-2.5-pro",
              "remainingFraction": 0.91,
              "resetTime": "2026-12-09T14:00:00Z"
            }
          ]
        }
        """.data(using: .utf8)!

        let result = AntigravityConnectRPCParser.parseRetrieveUserQuota(data: json)
        guard case .parsed(let gemini, let antigravity) = result else {
            return XCTFail("Expected .parsed for fallback retrieveUserQuota, got \(result)")
        }

        let a = try XCTUnwrap(antigravity)
        XCTAssertEqual(a.fiveHour.remainingRatio, 0.44, accuracy: 1e-9)
        XCTAssertEqual(a.fiveHour.resetAt, ISO8601DateFormatter().date(from: "2026-12-09T12:30:00Z"))

        let g = try XCTUnwrap(gemini)
        XCTAssertEqual(g.fiveHour.remainingRatio, 0.91, accuracy: 1e-9)
    }

    func testParseWebQuotaPayloadFetchAvailableModelsAndRedactedSkeleton() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-09T09:00:00Z")!
        let modelsPayload = """
        )]}'
        {
          "models": {
            "claude-sonnet-4": {
              "quotaInfo": {
                "remainingFraction": 0.41,
                "resetTime": "2026-12-09T13:00:00Z"
              }
            }
          }
        }
        """.data(using: .utf8)!

        guard case .parsed(_, let antigravity) = AntigravityConnectRPCParser.parseWebQuotaPayload(data: modelsPayload, now: now) else {
            return XCTFail("Expected .parsed from fetchAvailableModels web payload")
        }
        let agy = try XCTUnwrap(antigravity)
        XCTAssertEqual(agy.fiveHour.remainingRatio, 0.41, accuracy: 1e-9)

        let unknownWithPII = """
        )]}'
        {"email":"alice@example.com","token":"tok_123","quota":{"windowRefreshesAt":"2026-12-09T12:00:00Z"}}
        """.data(using: .utf8)!
        let redacted = AntigravityConnectRPCParser.redactedStructureSummary(from: unknownWithPII)
        XCTAssertFalse(redacted.contains("alice@example.com"))
        XCTAssertFalse(redacted.contains("tok_123"))
        XCTAssertTrue(redacted.contains("windowRefreshesAt"))
    }

    func testParseWebQuotaPayloadModelsAndUsageDOMDualPoolSingleLineAndMultiline() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-10T12:00:00Z")!

        let singleLineDOM = "Models & Usage Gemini Models Weekly limit remaining Refreshes in 2 days, 13 hours. 62% Five hour limit remaining 100% Claude and GPT models Weekly limit remaining Refreshes in 5 days, 15 hours. 52% Five hour limit remaining 100%"
        let multiLineDOM = """
        Models & Usage
        Gemini Models
        Weekly limit remaining
        Refreshes in 2 days, 13 hours.
        62%
        Five hour limit remaining
        100%
        Claude and GPT models
        Weekly limit remaining
        Refreshes in 5 days, 15 hours.
        52%
        Five hour limit remaining
        100%
        """

        for (label, domText) in [("single-line", singleLineDOM), ("multi-line", multiLineDOM)] {
            let result = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(domText.utf8), now: now)
            guard case .parsed(let gemini, let antigravity) = result else {
                return XCTFail("Expected .parsed for \(label) Models & Usage DOM, got \(result)")
            }

            let g = try XCTUnwrap(gemini, "Expected primary Gemini Models pool for \(label)")
            XCTAssertEqual(g.pool, .gemini)
            XCTAssertEqual(g.fiveHour.remainingRatio, 1.0, accuracy: 1e-9)
            XCTAssertEqual(g.weekly.remainingRatio, 0.62, accuracy: 1e-9)
            XCTAssertEqual(g.weekly.resetAt.timeIntervalSince(now), 2 * 86_400 + 13 * 3_600, accuracy: 1.0)

            let a = try XCTUnwrap(antigravity, "Expected secondary Claude and GPT models pool for \(label)")
            XCTAssertEqual(a.pool, .antigravity)
            XCTAssertEqual(a.fiveHour.remainingRatio, 1.0, accuracy: 1e-9)
            XCTAssertEqual(a.weekly.remainingRatio, 0.52, accuracy: 1e-9)
            XCTAssertEqual(a.weekly.resetAt.timeIntervalSince(now), 5 * 86_400 + 15 * 3_600, accuracy: 1.0)
        }

        // Plain text missing 5H window must NOT fall back to parseGetUsageInfoPools and misparse "15 hours. 52%" as 5H
        let incompletePlainText = "Weekly limit remaining Refreshes in 5 days, 15 hours. 52%"
        if case .parseError = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(incompletePlainText.utf8), now: now) {
            // Expected
        } else {
            XCTFail("Expected .parseError when non-JSON plain text lacks 5H window")
        }
    }
}
