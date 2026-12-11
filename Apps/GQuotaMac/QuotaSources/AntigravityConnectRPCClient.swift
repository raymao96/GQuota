import Foundation
import GQuotaCore

/// Discovered local Antigravity Language Server endpoint from `~/.gemini/antigravity/daemon/{hub,ls}_*.json`.
public struct AntigravityDaemonEndpoint: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let fileURL: URL
    public let modificationDate: Date
    public let httpPort: Int
    public let httpsPort: Int?
    public let pid: Int?
    public let lsVersion: String?
    let csrfToken: String

    public init(
        fileURL: URL,
        modificationDate: Date,
        httpPort: Int,
        httpsPort: Int? = nil,
        pid: Int? = nil,
        lsVersion: String? = nil,
        csrfToken: String
    ) {
        self.fileURL = fileURL
        self.modificationDate = modificationDate
        self.httpPort = httpPort
        self.httpsPort = httpsPort
        self.pid = pid
        self.lsVersion = lsVersion
        self.csrfToken = csrfToken
    }

    public var description: String {
        "AntigravityDaemonEndpoint(file=\(fileURL.lastPathComponent), httpPort=\(httpPort), lsVersion=\(lsVersion ?? "unknown"), csrf=<REDACTED>)"
    }

    public var debugDescription: String { description }
}

public protocol ConnectRPCTransporting: Sendable {
    func postJSON(
        url: URL,
        headers: [String: String],
        body: Data,
        timeout: TimeInterval
    ) async throws -> (statusCode: Int, data: Data)
}

public struct URLSessionConnectRPCTransport: ConnectRPCTransporting {
    private let session: URLSession
    private let delegate: LoopbackSelfSignedTrustDelegate

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        let trustDelegate = LoopbackSelfSignedTrustDelegate()
        self.delegate = trustDelegate
        self.session = URLSession(configuration: config, delegate: trustDelegate, delegateQueue: nil)
    }

    public func postJSON(
        url: URL,
        headers: [String: String],
        body: Data,
        timeout: TimeInterval
    ) async throws -> (statusCode: Int, data: Data) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = body
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (http.statusCode, data)
    }
}

private final class LoopbackSelfSignedTrustDelegate: NSObject, URLSessionDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host.lowercased()
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           (host == "127.0.0.1" || host == "localhost"),
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}

public enum AntigravityConnectRPCOutcome: Equatable, Sendable {
    case success(
        gemini: AntigravityPoolQuota?,
        antigravity: AntigravityPoolQuota?,
        endpointFilename: String,
        redactedStructure: String
    )
    case permissionDenied
    case notRunning
    case parseError(reason: String, redactedStructure: String?)
}

protocol AntigravityConnectRPCFetching: Sendable {
    func fetchQuota(
        directoryURL: URL,
        previousGemini: QuotaSnapshot,
        previousAntigravity: QuotaSnapshot,
        now: Date
    ) async -> AntigravityConnectRPCOutcome
}

/// Discovers local Antigravity Language Server instances in `~/.gemini/antigravity/daemon/`
/// and invokes loopback (`127.0.0.1`) Connect-RPC endpoints without exporting any tokens or PII.
public final class AntigravityConnectRPCClient: AntigravityConnectRPCFetching, Sendable {
    public enum DiscoveryResult: Equatable, Sendable {
        case endpoints([AntigravityDaemonEndpoint])
        case permissionDenied
        case unavailable
    }

    private struct DiscoveryFilePayload: Decodable {
        let httpPort: Int?
        let httpsPort: Int?
        let pid: Int?
        let lsVersion: String?
        let csrfToken: String?
    }

    private let transport: any ConnectRPCTransporting
    private let probeTimeout: TimeInterval

    public init(
        transport: any ConnectRPCTransporting = URLSessionConnectRPCTransport(),
        probeTimeout: TimeInterval = 2.5
    ) {
        self.transport = transport
        self.probeTimeout = probeTimeout
    }

    /// Discovers `hub_*.json` and `ls_*.json` files sorted by modification time (newest first).
    public func discoverEndpoints(in directoryURL: URL) -> DiscoveryResult {
        let fm = FileManager.default
        let daemonDir: URL = directoryURL.lastPathComponent == "daemon"
            ? directoryURL
            : directoryURL.appendingPathComponent("daemon", isDirectory: true)

        let entries: [URL]
        do {
            entries = try fm.contentsOfDirectory(
                at: daemonDir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        } catch let error where Self.isPermissionError(error) {
            return .permissionDenied
        } catch {
            // Check parent directory too: under App Sandbox an unauthorized folder may fail when probing child path
            do {
                _ = try fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            } catch let parentError where Self.isPermissionError(parentError) {
                return .permissionDenied
            } catch {
                return .unavailable
            }
            return .unavailable
        }

        var discovered: [AntigravityDaemonEndpoint] = []
        for url in entries {
            let name = url.lastPathComponent
            guard (name.hasPrefix("hub_") || name.hasPrefix("ls_")) && name.hasSuffix(".json") else {
                continue
            }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            if values?.isRegularFile == false {
                continue
            }
            guard let data = try? Data(contentsOf: url),
                  let payload = try? JSONDecoder().decode(DiscoveryFilePayload.self, from: data),
                  let port = payload.httpPort,
                  (1...65535).contains(port),
                  let token = payload.csrfToken,
                  !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }

            let mtime = values?.contentModificationDate ?? .distantPast
            discovered.append(
                AntigravityDaemonEndpoint(
                    fileURL: url,
                    modificationDate: mtime,
                    httpPort: port,
                    httpsPort: payload.httpsPort,
                    pid: payload.pid,
                    lsVersion: payload.lsVersion,
                    csrfToken: token
                )
            )
        }

        guard !discovered.isEmpty else {
            return .unavailable
        }

        discovered.sort { lhs, rhs in
            if lhs.modificationDate != rhs.modificationDate {
                return lhs.modificationDate > rhs.modificationDate
            }
            return lhs.fileURL.lastPathComponent > rhs.fileURL.lastPathComponent
        }
        return .endpoints(discovered)
    }

    public func fetchQuota(
        directoryURL: URL,
        previousGemini: QuotaSnapshot,
        previousAntigravity: QuotaSnapshot,
        now: Date = Date()
    ) async -> AntigravityConnectRPCOutcome {
        let endpoints: [AntigravityDaemonEndpoint]
        switch discoverEndpoints(in: directoryURL) {
        case .permissionDenied:
            return .permissionDenied
        case .unavailable:
            return .notRunning
        case .endpoints(let found):
            endpoints = found
        }

        var lastParseError: (reason: String, structure: String?)?

        for endpoint in endpoints {
            let headers = [
                "Content-Type": "application/json",
                "Connect-Protocol-Version": "1",
                "X-Codeium-Csrf-Token": endpoint.csrfToken
            ]

            for baseURLString in candidateBaseURLs(for: endpoint) {
                guard let primaryURL = URL(string: "\(baseURLString)/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary") else {
                    continue
                }
                do {
                    let (status, data) = try await transport.postJSON(
                        url: primaryURL,
                        headers: headers,
                        body: Data("{}".utf8),
                        timeout: probeTimeout
                    )

                    if status == 200 {
                        let structure = AntigravityConnectRPCParser.redactedStructureSummary(from: data)
                        switch AntigravityConnectRPCParser.parseRetrieveUserQuotaSummary(data: data, now: now) {
                        case .parsed(let gemini, let antigravity):
                            return .success(
                                gemini: gemini,
                                antigravity: antigravity,
                                endpointFilename: endpoint.fileURL.lastPathComponent,
                                redactedStructure: structure
                            )
                        case .parseError(let reason):
                            lastParseError = (reason, structure)
                        }
                    } else if status == 404 || status == 501 || Self.isUnimplementedConnectError(data) {
                        if let fallbackOutcome = await tryGetUserStatusFallback(
                            baseURLString: baseURLString,
                            endpoint: endpoint,
                            headers: headers,
                            previousGemini: previousGemini,
                            previousAntigravity: previousAntigravity
                        ) {
                            return fallbackOutcome
                        }
                    }
                } catch {
                    // Connection refused / TLS mismatch / timeout -> try next scheme or next older daemon file
                    continue
                }
            }
        }

        if let lastParseError {
            return .parseError(reason: lastParseError.reason, redactedStructure: lastParseError.structure)
        }
        return .notRunning
    }

    private func candidateBaseURLs(for endpoint: AntigravityDaemonEndpoint) -> [String] {
        var bases: [String] = []
        if let httpsPort = endpoint.httpsPort, (1...65535).contains(httpsPort) {
            bases.append("https://127.0.0.1:\(httpsPort)")
        }
        bases.append("http://127.0.0.1:\(endpoint.httpPort)")
        return bases
    }

    private func tryGetUserStatusFallback(
        baseURLString: String,
        endpoint: AntigravityDaemonEndpoint,
        headers: [String: String],
        previousGemini: QuotaSnapshot,
        previousAntigravity: QuotaSnapshot
    ) async -> AntigravityConnectRPCOutcome? {
        guard let url = URL(string: "\(baseURLString)/exa.language_server_pb.LanguageServerService/GetUserStatus") else {
            return nil
        }
        let body = Data(#"{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en"}}"#.utf8)
        guard let (status, data) = try? await transport.postJSON(url: url, headers: headers, body: body, timeout: probeTimeout),
              status == 200,
              let fiveHour = AntigravityConnectRPCParser.parseGetUserStatusFiveHourOnly(data: data) else {
            return nil
        }

        // Only construct dual-window pool quotas when a genuine prior weekly window exists (never fabricate fake weekly ratios)
        let geminiPool: AntigravityPoolQuota? = if let fh = fiveHour.gemini,
                                                   previousGemini.dataSource.isHealthy || previousGemini.dataSource == .stale {
            AntigravityPoolQuota(pool: .gemini, fiveHour: fh, weekly: previousGemini.weekly, groupDisplayName: "Gemini (GetUserStatus)")
        } else {
            nil
        }

        let agyPool: AntigravityPoolQuota? = if let fh = fiveHour.antigravity,
                                                previousAntigravity.dataSource.isHealthy || previousAntigravity.dataSource == .stale {
            AntigravityPoolQuota(pool: .antigravity, fiveHour: fh, weekly: previousAntigravity.weekly, groupDisplayName: "Antigravity (GetUserStatus)")
        } else {
            nil
        }

        guard geminiPool != nil || agyPool != nil else {
            return nil
        }

        return .success(
            gemini: geminiPool,
            antigravity: agyPool,
            endpointFilename: endpoint.fileURL.lastPathComponent,
            redactedStructure: "GetUserStatus(5h-only fallback)"
        )
    }

    private static func isUnimplementedConnectError(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8)?.lowercased() else { return false }
        return text.contains("unimplemented")
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoPermissionError {
            return true
        }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EPERM) || ns.code == Int(EACCES)) {
            return true
        }
        return false
    }
}

/// Test-only placeholder Connect-RPC client that always reports `.notRunning` so unit tests
/// exercising `GeminiWebAdapterV1` are not affected by an Antigravity daemon running on the host machine.
final class UnavailableConnectRPCClient: AntigravityConnectRPCFetching, Sendable {
    func fetchQuota(
        directoryURL: URL,
        previousGemini: QuotaSnapshot,
        previousAntigravity: QuotaSnapshot,
        now: Date
    ) async -> AntigravityConnectRPCOutcome {
        .notRunning
    }
}
