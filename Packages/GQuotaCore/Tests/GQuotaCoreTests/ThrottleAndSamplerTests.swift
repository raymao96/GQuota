import XCTest
@testable import GQuotaCore

final class ThrottleAndSamplerTests: XCTestCase {
    private func assertAllowed(_ result: Result<Void, RefreshThrottleGuard.BlockReason>, file: StaticString = #filePath, line: UInt = #line) {
        if case .failure(let reason) = result {
            XCTFail("Expected success, got \(reason)", file: file, line: line)
        }
    }

    private func assertBlocked(
        _ result: Result<Void, RefreshThrottleGuard.BlockReason>,
        expected: RefreshThrottleGuard.BlockReason,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch result {
        case .success:
            XCTFail("Expected failure \(expected), got success", file: file, line: line)
        case .failure(let actual):
            XCTAssertEqual(actual, expected, file: file, line: line)
        }
    }

    func testManualCooldownAndRateLimitHalt() {
        var guardState = RefreshThrottleGuard()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        assertAllowed(guardState.canPerformManualRefresh(at: t0))
        guardState.recordManualRefreshStarted(at: t0)

        // Within 60s cooldown -> blocked
        let t30 = t0.addingTimeInterval(30)
        assertBlocked(
            guardState.canPerformManualRefresh(at: t30),
            expected: .manualCooldown(remainingSeconds: 30)
        )

        // At 60s -> allowed
        let t60 = t0.addingTimeInterval(60)
        assertAllowed(guardState.canPerformManualRefresh(at: t60))

        // Background interval default is 5 min (300s), min is 5 min (300s)
        XCTAssertEqual(RefreshThrottleGuard.defaultBackgroundInterval, 300)
        XCTAssertEqual(RefreshThrottleGuard.minBackgroundInterval, 300)
        XCTAssertEqual(RefreshThrottleGuard.maxBackgroundInterval, 3600)
        XCTAssertEqual(RefreshThrottleGuard.clampBackgroundInterval(60), 300)
        assertBlocked(
            guardState.canPerformBackgroundRefresh(at: t0.addingTimeInterval(120)),
            expected: .backgroundIntervalNotElapsed(remainingSeconds: 180)
        )
        assertAllowed(guardState.canPerformBackgroundRefresh(at: t0.addingTimeInterval(300)))

        // HTTP 429 immediately halts background refreshes
        guardState.recordRateLimited()
        assertBlocked(
            guardState.canPerformBackgroundRefresh(at: t0.addingTimeInterval(5000)),
            expected: .rateLimitedHalted
        )

        // Auth required immediately halts background refreshes
        guardState.clearHalt()
        guardState.recordAuthRequired()
        assertBlocked(
            guardState.canPerformBackgroundRefresh(at: t0.addingTimeInterval(5000)),
            expected: .authRequiredHalted
        )

        // Recovery restores background eligibility
        guardState.clearHalt()
        assertAllowed(guardState.canPerformBackgroundRefresh(at: t0.addingTimeInterval(5000)))
    }

    func testRollingTrendSamplerWindowAndCap() {
        var sampler = RollingTrendSampler()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Record 25 samples 10 minutes apart (total 4h 10m)
        for i in 0..<25 {
            let ratio = max(0.0, 1.0 - Double(i) * 0.02)
            sampler.record(remainingRatio: ratio, at: t0.addingTimeInterval(TimeInterval(i * 600)))
        }

        XCTAssertEqual(sampler.remainingTrendPoints.count, 20)
        XCTAssertEqual(sampler.remainingTrendPoints.last ?? -1, 1.0 - 24 * 0.02, accuracy: 1e-9)

        let usedPoints = RollingTrendSampler.displayPoints(from: sampler.remainingTrendPoints, mode: .used)
        XCTAssertEqual(usedPoints.last ?? -1, 24 * 0.02, accuracy: 1e-9)
    }

    func testStaleEvaluatorAndFormatters() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let fresh = QuotaSnapshot(
            service: .gemini,
            fiveHour: QuotaWindow(remainingRatio: 0.8, resetAt: t0.addingTimeInterval(3600), windowDuration: 18_000),
            weekly: QuotaWindow(remainingRatio: 0.6, resetAt: t0.addingTimeInterval(86_400), windowDuration: 604_800),
            dataSource: .accountSession,
            syncedAt: t0,
            sourceDevice: "Mac"
        )

        XCTAssertEqual(StaleEvaluator.applyingStaleIfNeeded(fresh, at: t0.addingTimeInterval(600)).dataSource, .accountSession)
        XCTAssertEqual(StaleEvaluator.applyingStaleIfNeeded(fresh, at: t0.addingTimeInterval(3000)).dataSource, .stale)

        XCTAssertEqual(TokenFormatter.formatCompactCount(142_000), "142K")
        XCTAssertEqual(TokenFormatter.formatCompactCount(1_800_000), "1.8M")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 2 * 3600 + 14 * 60, language: .en), "2h 14m")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 4 * 86_400 + 11 * 3600, language: .en), "4d 11h")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 2 * 3600 + 14 * 60, language: .zhHant), "2時 14分")
        XCTAssertEqual(TokenFormatter.formatCountdown(remainingSeconds: 4 * 86_400 + 11 * 3600, language: .zhHans), "4天 11时")
    }
}
