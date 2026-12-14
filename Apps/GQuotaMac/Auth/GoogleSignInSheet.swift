import SwiftUI
import WebKit
import GQuotaCore
import GQuotaUI

/// Native macOS `WKWebView` Google Sign-In window supporting 2FA & Passkeys.
/// The underlying `WKWebView` is owned by `Coordinator` and never reloaded on SwiftUI state updates
/// or window focus switches, ensuring 2FA/Passkey flows remain uninterrupted.
struct GoogleSignInWindowView: View {
    @ObservedObject var sessionStore: GoogleSessionStore
    var onSessionEstablished: () -> Void
    var onClose: () -> Void

    @Environment(\.gquotaLanguage) private var explicitLanguage
    @Environment(\.locale) private var environmentLocale

    @State private var currentURLString: String = "https://accounts.google.com"
    @State private var isLoading: Bool = true
    @State private var reloadTrigger: Int = 0
    @State private var signInCompleted: Bool = false
    @State private var autoCloseTask: Task<Void, Never>?
    @State private var webViewSessionID: UUID = UUID()

    private var lang: AppLanguage {
        GQuotaL10n.resolveViewLanguage(explicitLanguage: explicitLanguage, environmentLocale: environmentLocale)
    }

    static func isGeminiLandingURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        return host == "gemini.google.com"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: signInCompleted ? "checkmark.shield.fill" : "lock.shield.fill")
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text(GQuotaL10n.string(.signInHeaderTitle, language: lang))
                        .font(.headline)
                    Text(signInCompleted
                        ? GQuotaL10n.string(.signInCompleteTitle, language: lang)
                        : currentURLString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if isLoading && !signInCompleted {
                    ProgressView()
                        .controlSize(.small)
                }

                if !signInCompleted {
                    Button {
                        reloadTrigger += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help(GQuotaL10n.string(.signInReload, language: lang))
                    .accessibilityLabel(GQuotaL10n.string(.signInReload, language: lang))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            if signInCompleted {
                signInCompletedView
            } else {
                PersistentGoogleWebView(
                    sessionStore: sessionStore,
                    language: lang,
                    reloadTrigger: reloadTrigger,
                    onURLChange: { url in
                        currentURLString = url.absoluteString
                    },
                    onLoadingChange: { loading in
                        isLoading = loading
                    },
                    onDetectedSignedIn: {
                        handleSignInCompleted()
                    }
                )
                .id(webViewSessionID)
            }
        }
        .frame(minWidth: 520, minHeight: 680)
        .background(PopoverDockedWindowPositioner())
        .onAppear {
            if signInCompleted {
                signInCompleted = false
                isLoading = true
                currentURLString = "https://accounts.google.com"
                webViewSessionID = UUID()
            }
        }
        .onDisappear {
            autoCloseTask?.cancel()
            autoCloseTask = nil
        }
    }

    private var signInCompletedView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)

            Text(GQuotaL10n.string(.signInCompleteTitle, language: lang))
                .font(.title2.bold())

            Text(GQuotaL10n.string(.signInCompleteSubtitle, language: lang))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func handleSignInCompleted() {
        guard !signInCompleted else { return }
        signInCompleted = true
        isLoading = false
        onSessionEstablished()

        autoCloseTask?.cancel()
        autoCloseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            onClose()
        }
    }
}

/// Dynamically docks a companion window (Settings or Google Sign-In) side-by-side
/// to the left of the visible MenuBarExtra popover (with a 10 pt gap and aligned top edges),
/// automatically re-docking whenever the popover opens, moves, or resizes.
struct PopoverDockedWindowPositioner: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.attach(to: nsView)
    }

    @MainActor
    final class Coordinator: NSObject {
        private weak var targetWindow: NSWindow?
        private var isObserving: Bool = false
        private var isApplyingDock: Bool = false

        private var dockTask: Task<Void, Never>?

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func attach(to view: NSView) {
            dockTask?.cancel()
            dockTask = Task { @MainActor [weak self, weak view] in
                await Task.yield()
                guard let self, let window = view?.window else { return }
                self.targetWindow = window
                if !self.isObserving {
                    self.installObservers()
                }
                self.dockIfPossible()
                // Re-dock after SwiftUI finishes initial window layout sizing
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { return }
                self.dockIfPossible()
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
                self.dockIfPossible()
            }
        }

        private func installObservers() {
            isObserving = true
            let nc = NotificationCenter.default
            let names: [Notification.Name] = [
                NSWindow.didBecomeKeyNotification,
                NSWindow.didMoveNotification,
                NSWindow.didResizeNotification,
                NSWindow.didChangeScreenNotification
            ]
            for name in names {
                nc.addObserver(self, selector: #selector(handleWindowNotification(_:)), name: name, object: nil)
            }
        }

        @objc private func handleWindowNotification(_ note: Notification) {
            guard let target = self.targetWindow, !self.isApplyingDock else { return }
            guard let sender = note.object as? NSWindow else { return }
            if sender === target {
                if note.name == NSWindow.didBecomeKeyNotification || note.name == NSWindow.didResizeNotification {
                    self.dockIfPossible()
                }
            } else if Self.isMenuBarPopoverWindow(sender, excluding: target) {
                self.dockIfPossible()
            }
        }

        private static func isMenuBarPopoverWindow(_ candidate: NSWindow, excluding ownWindow: NSWindow) -> Bool {
            guard candidate !== ownWindow,
                  candidate.isVisible,
                  candidate.alphaValue > 0.1,
                  candidate.frame.height > 120,
                  candidate.frame.width > 180 else {
                return false
            }
            let className = String(describing: type(of: candidate))
            if className.contains("MenuBarExtra") || className.contains("Popover") {
                return true
            }
            return candidate.level == .popUpMenu
        }

        static let horizontalGap: CGFloat = 10

        static func dockedOrigin(
            windowSize: CGSize,
            popoverFrame: NSRect,
            screenFrame: NSRect,
            gap: CGFloat = horizontalGap
        ) -> NSPoint {
            var originX = popoverFrame.minX - gap - windowSize.width
            if originX < screenFrame.minX + 8 {
                let rightX = popoverFrame.maxX + gap
                if rightX + windowSize.width <= screenFrame.maxX - 8 {
                    originX = rightX
                } else {
                    originX = max(screenFrame.minX + 8, screenFrame.maxX - windowSize.width - 8)
                }
            }

            var originY = popoverFrame.maxY - windowSize.height
            originY = max(screenFrame.minY + 8, min(originY, screenFrame.maxY - windowSize.height))

            return NSPoint(x: round(originX), y: round(originY))
        }

        private func dockIfPossible() {
            guard let window = targetWindow, window.isVisible else { return }
            guard let popoverWindow = NSApp.windows.first(where: { Self.isMenuBarPopoverWindow($0, excluding: window) }) else {
                return
            }

            let screenFrame = (popoverWindow.screen ?? window.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let popoverFrame = popoverWindow.frame
            let winSize = window.frame.size
            let gap: CGFloat = Self.horizontalGap

            let targetOrigin = Self.dockedOrigin(
                windowSize: winSize,
                popoverFrame: popoverFrame,
                screenFrame: screenFrame,
                gap: gap
            )
            if abs(window.frame.origin.x - targetOrigin.x) > 1
                || abs(window.frame.origin.y - targetOrigin.y) > 1 {
                isApplyingDock = true
                window.setFrameOrigin(targetOrigin)
                isApplyingDock = false
            }
        }
    }
}

struct PersistentGoogleWebView: NSViewRepresentable {
    let sessionStore: GoogleSessionStore
    let language: AppLanguage
    let reloadTrigger: Int
    let onURLChange: (URL) -> Void
    let onLoadingChange: (Bool) -> Void
    let onDetectedSignedIn: () -> Void

    private static func googleLocaleParameters(for language: AppLanguage) -> (hl: String, acceptLanguage: String) {
        switch language {
        case .en:
            return ("en", "en-US,en;q=0.9")
        case .zhHant:
            return ("zh-TW", "zh-TW,zh-Hant;q=0.9,en;q=0.8")
        case .zhHans:
            return ("zh-CN", "zh-CN,zh-Hans;q=0.9,en;q=0.8")
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            sessionStore: sessionStore,
            onURLChange: onURLChange,
            onLoadingChange: onLoadingChange,
            onDetectedSignedIn: onDetectedSignedIn
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = sessionStore.makeWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = GoogleSessionStore.safariUserAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        context.coordinator.webView = webView
        context.coordinator.lastReloadTrigger = reloadTrigger

        let localeParams = Self.googleLocaleParameters(for: language)
        var components = URLComponents(string: "https://accounts.google.com/ServiceLogin")
        components?.queryItems = [
            URLQueryItem(name: "continue", value: "https://gemini.google.com/usage"),
            URLQueryItem(name: "hl", value: localeParams.hl)
        ]
        if let url = components?.url {
            var request = URLRequest(url: url)
            request.setValue(localeParams.acceptLanguage, forHTTPHeaderField: "Accept-Language")
            webView.load(request)
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // Deliberately DO NOT reload on view/window updates so 2FA & Passkey prompts stay intact.
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            nsView.reload()
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        static let geminiUsageURL = URL(string: "https://gemini.google.com/usage")!
        static let maxInterstitialRedirects = 2

        weak var webView: WKWebView?
        let sessionStore: GoogleSessionStore
        let cookieSettleDelaySeconds: TimeInterval
        var lastReloadTrigger: Int = 0
        var hasCompletedSignIn: Bool = false
        private(set) var interstitialRedirectCount: Int = 0
        private var completionTask: Task<Void, Never>?
        private var interstitialTask: Task<Void, Never>?

        let onURLChange: (URL) -> Void
        let onLoadingChange: (Bool) -> Void
        let onDetectedSignedIn: () -> Void
        let onRedirectToGeminiUsage: ((URL) -> Void)?

        init(
            sessionStore: GoogleSessionStore,
            cookieSettleDelaySeconds: TimeInterval = 0.15,
            onURLChange: @escaping (URL) -> Void,
            onLoadingChange: @escaping (Bool) -> Void,
            onDetectedSignedIn: @escaping () -> Void,
            onRedirectToGeminiUsage: ((URL) -> Void)? = nil
        ) {
            self.sessionStore = sessionStore
            self.cookieSettleDelaySeconds = cookieSettleDelaySeconds
            self.onURLChange = onURLChange
            self.onLoadingChange = onLoadingChange
            self.onDetectedSignedIn = onDetectedSignedIn
            self.onRedirectToGeminiUsage = onRedirectToGeminiUsage
        }

        static func isPostSignInInterstitialURL(_ url: URL) -> Bool {
            guard let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host?.lowercased(),
                  !host.isEmpty else {
                return false
            }
            let path = url.path.lowercased()
            if host == "gds.google.com" {
                return true
            }
            if host == "myaccount.google.com" && path.contains("/interstitial") {
                return true
            }
            if host == "accounts.google.com" && (
                path.contains("/interstitial")
                    || path.contains("/addrecovery")
                    || path.contains("/recoveryoptions")
                    || path.contains("/speedbump")
            ) {
                return true
            }
            return false
        }

        func resetCompletionState() {
            completionTask?.cancel()
            completionTask = nil
            interstitialTask?.cancel()
            interstitialTask = nil
            hasCompletedSignIn = false
            interstitialRedirectCount = 0
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            onLoadingChange(true)
            if let url = webView.url {
                onURLChange(url)
            }
        }

        func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
            if let url = webView.url {
                onURLChange(url)
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            guard let url = webView.url else { return }
            onURLChange(url)
            if Self.isPostSignInInterstitialURL(url) {
                skipPostSignInInterstitialIfNeeded(webView: webView, url: url)
                return
            }
            evaluateSignInCompletionIfNeeded(webView: webView, url: url)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoadingChange(false)
            guard let url = webView.url else { return }
            onURLChange(url)
            if Self.isPostSignInInterstitialURL(url) {
                skipPostSignInInterstitialIfNeeded(webView: webView, url: url)
                return
            }
            evaluateSignInCompletionIfNeeded(webView: webView, url: url)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onLoadingChange(false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onLoadingChange(false)
        }

        private func skipPostSignInInterstitialIfNeeded(webView: WKWebView, url: URL) {
            guard !hasCompletedSignIn,
                  Self.isPostSignInInterstitialURL(url),
                  interstitialRedirectCount < Self.maxInterstitialRedirects else {
                return
            }
            interstitialTask?.cancel()
            interstitialTask = Task { @MainActor [weak self, weak webView] in
                guard let self,
                      !self.hasCompletedSignIn,
                      self.interstitialRedirectCount < Self.maxInterstitialRedirects else {
                    return
                }
                let hasCookies = await self.sessionStore.hasActiveSessionCookies()
                guard hasCookies,
                      !Task.isCancelled,
                      !self.hasCompletedSignIn,
                      self.interstitialRedirectCount < Self.maxInterstitialRedirects else {
                    return
                }
                self.interstitialRedirectCount += 1
                let target = Self.geminiUsageURL
                if let customRedirect = self.onRedirectToGeminiUsage {
                    customRedirect(target)
                } else {
                    webView?.load(URLRequest(url: target))
                }
            }
        }

        private func evaluateSignInCompletionIfNeeded(webView: WKWebView, url: URL) {
            guard !hasCompletedSignIn,
                  GoogleSignInWindowView.isGeminiLandingURL(url) else {
                return
            }
            completionTask?.cancel()
            completionTask = Task { @MainActor [weak self, weak webView] in
                guard let self, !self.hasCompletedSignIn else { return }
                let hasCookies = await self.sessionStore.hasActiveSessionCookies()
                guard hasCookies, !Task.isCancelled, !self.hasCompletedSignIn else { return }

                if self.cookieSettleDelaySeconds > 0 {
                    try? await Task.sleep(for: .seconds(self.cookieSettleDelaySeconds))
                }
                guard !Task.isCancelled, !self.hasCompletedSignIn else { return }
                guard let latestURL = webView?.url,
                      GoogleSignInWindowView.isGeminiLandingURL(latestURL),
                      await self.sessionStore.hasActiveSessionCookies() else {
                    return
                }

                self.hasCompletedSignIn = true
                webView?.stopLoading()
                self.onLoadingChange(false)
                self.onDetectedSignedIn()
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            // Handle target=_blank OAuth/Passkey links inside the same persistent WebView
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
