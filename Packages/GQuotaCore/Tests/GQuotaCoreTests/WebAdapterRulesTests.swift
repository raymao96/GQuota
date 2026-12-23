import XCTest
@testable import GQuotaCore

final class WebAdapterRulesTests: XCTestCase {
    private var tempDir: URL!
    private var suiteName: String!
    private var testDefaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gquota-rules-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        suiteName = "com.gquota.tests.rules.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDownWithError() throws {
        if let suiteName {
            testDefaults?.removePersistentDomain(forName: suiteName)
        }
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    private func makeService(
        remoteURL: URL? = nil,
        urlSession: URLSession = .shared
    ) -> WebAdapterRulesService {
        let cacheURL = tempDir.appendingPathComponent("web_adapter_rules_cache.json")
        return WebAdapterRulesService(
            cacheFileURL: cacheURL,
            userDefaults: testDefaults,
            remoteURLProvider: { remoteURL },
            urlSession: urlSession
        )
    }

    func testBuiltInDefaultIsValidAndRoundTripsCodable() throws {
        let rules = WebAdapterRules.builtInDefault
        XCTAssertTrue(rules.isValid)
        XCTAssertEqual(rules.schemaVersion, 1)

        let data = try JSONEncoder().encode(rules)
        let decoded = try JSONDecoder().decode(WebAdapterRules.self, from: data)
        XCTAssertEqual(decoded, rules)
    }

    func testApplyRulesDataUpdatesAndPersistsCache() throws {
        let service = makeService()
        let payload = """
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-30",
          "gemini": {
            "candidateURLs": ["https://gemini.google.com/usage-v2"],
            "navigationTabKeywords": ["usage", "quota"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["usage limits"],
            "rpcKeywords": ["getUsageInfo"]
          },
          "antigravity": {
            "candidateURLs": ["https://antigravity.google.com/remote?settingsScreen=Quota"],
            "navigationTabKeywords": ["quota", "billing", "models"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["models & usage", "weekly limit remaining"],
            "rpcKeywords": ["retrieveuserquotasummary"]
          }
        }
        """
        let status = try service.applyRulesData(
            Data(payload.utf8),
            remoteURLString: "https://raw.githubusercontent.com/example/GQuota/main/docs/adapter_rules_v1.json",
            etag: "\"abc123\""
        )
        XCTAssertEqual(status.source, .remoteCached)
        XCTAssertEqual(status.version, "v1-2026-12-30")
        XCTAssertEqual(status.etag, "\"abc123\"")
        XCTAssertEqual(service.currentRules.gemini.candidateURLs, ["https://gemini.google.com/usage-v2"])
        XCTAssertEqual(service.currentRules.antigravity.navigationTabKeywords, ["quota", "billing", "models"])

        // Reloading a fresh service instance picks up the persisted cache
        let reloaded = makeService()
        XCTAssertEqual(reloaded.status.source, .remoteCached)
        XCTAssertEqual(reloaded.status.version, "v1-2026-12-30")
        XCTAssertEqual(reloaded.status.etag, "\"abc123\"")
    }

    func testRejectsDisallowedHostAndNonHTTPSURLs() {
        let service = makeService()
        let badHostJSON = """
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-30",
          "gemini": {
            "candidateURLs": ["https://evil.example.com/usage"],
            "navigationTabKeywords": ["usage"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["usage"],
            "rpcKeywords": ["getUsageInfo"]
          },
          "antigravity": {
            "candidateURLs": ["https://antigravity.google.com/remote"],
            "navigationTabKeywords": ["quota"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["models & usage"],
            "rpcKeywords": ["quota"]
          }
        }
        """
        XCTAssertThrowsError(try service.applyRulesData(Data(badHostJSON.utf8))) { error in
            XCTAssertEqual(error as? WebAdapterRulesError, .disallowedCandidateHost)
        }
        XCTAssertEqual(service.status.source, .builtIn)

        let httpJSON = """
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-30",
          "gemini": {
            "candidateURLs": ["https://gemini.google.com/usage"],
            "navigationTabKeywords": ["usage"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["usage"],
            "rpcKeywords": ["getUsageInfo"]
          },
          "antigravity": {
            "candidateURLs": ["http://antigravity.google.com/remote"],
            "navigationTabKeywords": ["quota"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["models & usage"],
            "rpcKeywords": ["quota"]
          }
        }
        """
        XCTAssertThrowsError(try service.applyRulesData(Data(httpJSON.utf8))) { error in
            XCTAssertEqual(error as? WebAdapterRulesError, .disallowedCandidateHost)
        }
        XCTAssertEqual(service.status.source, .builtIn)
    }

    func testRejectsOversizedPayloadAndBadSchemaVersion() {
        let service = makeService()
        let oversized = Data(repeating: 0x20, count: WebAdapterRulesService.maxPayloadBytes + 1)
        XCTAssertThrowsError(try service.applyRulesData(oversized)) { error in
            XCTAssertEqual(error as? WebAdapterRulesError, .payloadTooLarge)
        }

        let badSchemaJSON = """
        {
          "schemaVersion": 99,
          "updatedAt": "2026-12-30",
          "gemini": {
            "candidateURLs": ["https://gemini.google.com/usage"],
            "navigationTabKeywords": ["usage"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["usage"],
            "rpcKeywords": ["getUsageInfo"]
          },
          "antigravity": {
            "candidateURLs": ["https://antigravity.google.com/remote"],
            "navigationTabKeywords": ["quota"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["models & usage"],
            "rpcKeywords": ["quota"]
          }
        }
        """
        XCTAssertThrowsError(try service.applyRulesData(Data(badSchemaJSON.utf8))) { error in
            XCTAssertEqual(error as? WebAdapterRulesError, .invalidRulesPayload)
        }
    }

    func testOfflineFallbackAndETag304AndTTLCaching() async throws {
        let remoteURL = URL(string: "https://rules.example.com/adapter_rules_v1.json")!
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockRulesURLProtocol.self]
        let session = URLSession(configuration: config)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        // 1. Offline failure falls back cleanly to builtInDefault
        MockRulesURLProtocol.requestHandler = { _ in
            throw URLError(.notConnectedToInternet)
        }
        let service = makeService(remoteURL: remoteURL, urlSession: session)
        let offlineStatus = await service.refreshFromRemoteIfNeeded(now: t0)
        XCTAssertEqual(offlineStatus.source, .builtIn)
        XCTAssertEqual(offlineStatus.version, WebAdapterRules.builtInDefault.versionLabel)

        // 2. Online fetch after retry cooldown succeeds and stores ETag
        let remoteJSON = """
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-25",
          "gemini": {
            "candidateURLs": ["https://gemini.google.com/usage"],
            "navigationTabKeywords": ["usage"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["five hour"],
            "rpcKeywords": ["getUsageInfo"]
          },
          "antigravity": {
            "candidateURLs": ["https://antigravity.google.com/remote?settingsScreen=Billing"],
            "navigationTabKeywords": ["billing", "quota"],
            "settingsButtonKeywords": ["settings"],
            "domAnchors": ["models & usage"],
            "rpcKeywords": ["quota"]
          }
        }
        """
        final class RequestRecorder: @unchecked Sendable {
            private let lock = NSLock()
            var etags: [String?] = []
            var hitCount: Int = 0
            func record(etag: String?, countHit: Bool) {
                lock.lock()
                defer { lock.unlock() }
                etags.append(etag)
                if countHit { hitCount += 1 }
            }
            var snapshot: (etags: [String?], hitCount: Int) {
                lock.lock()
                defer { lock.unlock() }
                return (etags, hitCount)
            }
        }
        let recorder = RequestRecorder()
        MockRulesURLProtocol.requestHandler = { request in
            recorder.record(etag: request.value(forHTTPHeaderField: "If-None-Match"), countHit: false)
            let response = HTTPURLResponse(
                url: remoteURL,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["ETag": "\"etag-v1\""]
            )!
            return (response, Data(remoteJSON.utf8))
        }
        let onlineStatus = await service.refreshFromRemoteIfNeeded(now: t0.addingTimeInterval(600))
        XCTAssertEqual(onlineStatus.source, .remoteCached)
        XCTAssertEqual(onlineStatus.version, "v1-2026-12-25")
        XCTAssertEqual(onlineStatus.etag, "\"etag-v1\"")

        // 3. Within 6h TTL, does not trigger another network request
        MockRulesURLProtocol.requestHandler = { request in
            recorder.record(etag: request.value(forHTTPHeaderField: "If-None-Match"), countHit: true)
            let response = HTTPURLResponse(url: remoteURL, statusCode: 304, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        let cachedStatus = await service.refreshFromRemoteIfNeeded(now: t0.addingTimeInterval(1200))
        XCTAssertEqual(recorder.snapshot.hitCount, 0)
        XCTAssertEqual(cachedStatus.version, "v1-2026-12-25")

        // 4. After TTL expires, sends If-None-Match and keeps cached rules on 304
        let afterTTL = t0.addingTimeInterval(600 + WebAdapterRulesService.cacheTTL + 10)
        let notModifiedStatus = await service.refreshFromRemoteIfNeeded(now: afterTTL)
        XCTAssertEqual(recorder.snapshot.hitCount, 1)
        XCTAssertEqual(recorder.snapshot.etags.last ?? nil, "\"etag-v1\"")
        XCTAssertEqual(notModifiedStatus.source, .remoteCached)
        XCTAssertEqual(notModifiedStatus.version, "v1-2026-12-25")
    }

    func testCachedRouteReadWriteAndPrioritization() {
        let service = makeService()
        let billingURL = URL(string: "https://antigravity.google.com/remote?settingsScreen=Billing")!

        service.recordSuccessfulRoute(for: .antigravity, url: billingURL, tabKeyword: "Billing")
        let route = service.cachedRoute(for: .antigravity)
        XCTAssertEqual(route?.url, billingURL.absoluteString)
        XCTAssertEqual(route?.tabKeyword, "billing")

        let orderedURLs = service.prioritizedCandidateURLs(for: .antigravity)
        XCTAssertEqual(orderedURLs.first, billingURL)

        let orderedTabs = service.prioritizedNavigationTabKeywords(for: .antigravity)
        XCTAssertEqual(orderedTabs.first, "billing")

        // Disallowed loopback URL is ignored while valid tab keyword is preserved
        service.recordSuccessfulRoute(
            for: .antigravity,
            url: URL(string: "http://127.0.0.1:8080/evil")!,
            tabKeyword: "quota"
        )
        XCTAssertEqual(service.cachedRoute(for: .antigravity)?.url, billingURL.absoluteString)
        XCTAssertEqual(service.cachedRoute(for: .antigravity)?.tabKeyword, "quota")

        service.clearCachedRoute(for: .antigravity)
        XCTAssertNil(service.cachedRoute(for: .antigravity))
    }
}

private final class MockRulesURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _requestHandler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?
    static var requestHandler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _requestHandler
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _requestHandler = newValue
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !data.isEmpty {
                client?.urlProtocol(self, didLoad: data)
            }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
