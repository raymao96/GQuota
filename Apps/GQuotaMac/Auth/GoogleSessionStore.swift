import Foundation
import WebKit

/// Manages GQuota's isolated, local-only `WKWebsiteDataStore` for Google Sign-In.
/// Cookies stay strictly inside this Mac's WebKit container — never exported, logged, or synced.
@MainActor
public final class GoogleSessionStore: ObservableObject {
    public static let storeIdentifier = UUID(uuidString: "A4B7C9D1-82E4-4F10-9B3C-6D8E2A1F04C9")!
    public static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15"

    public let websiteDataStore: WKWebsiteDataStore

    public init(
        websiteDataStore: WKWebsiteDataStore = WKWebsiteDataStore(forIdentifier: GoogleSessionStore.storeIdentifier)
    ) {
        self.websiteDataStore = websiteDataStore
    }

    public func makeWebViewConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = websiteDataStore
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        return config
    }

    private static let authCookieNames: Set<String> = [
        "SID", "HSID", "SSID", "APISID", "SAPISID", "__Secure-1PSID", "__Secure-3PSID"
    ]

    private func hasGoogleAuthCookieInStore() async -> Bool {
        let cookies = await websiteDataStore.httpCookieStore.allCookies()
        return cookies.contains { cookie in
            cookie.domain.contains("google.com") && Self.authCookieNames.contains(cookie.name) && !cookie.value.isEmpty
        }
    }

    /// Checks whether authenticated Google session cookies exist locally without reading or exposing cookie values.
    /// On cold launch, macOS WebKit Networking Process may not load persisted cookies for a custom
    /// `WKWebsiteDataStore(forIdentifier:)` until a `WKWebView` using that store wakes it up.
    public func hasActiveSessionCookies() async -> Bool {
        if await hasGoogleAuthCookieInStore() {
            return true
        }
        guard websiteDataStore.isPersistent else {
            return false
        }
        let wakeUpWebView = WKWebView(frame: .zero, configuration: makeWebViewConfiguration())
        wakeUpWebView.loadHTMLString("", baseURL: nil)
        for _ in 0..<3 {
            try? await Task.sleep(for: .milliseconds(150))
            if await hasGoogleAuthCookieInStore() {
                _ = wakeUpWebView
                return true
            }
        }
        _ = wakeUpWebView
        return false
    }

    /// Clears all local Google cookies and WebKit website data from this device.
    public func signOutAndClearSession() async {
        let cookies = await websiteDataStore.httpCookieStore.allCookies()
        for cookie in cookies {
            await websiteDataStore.httpCookieStore.deleteCookie(cookie)
        }
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        await websiteDataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast)
    }
}
