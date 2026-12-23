import Foundation
import WebKit
import GQuotaCore

@MainActor
protocol AntigravityQuotaFetching: AnyObject {
    var lastRedactedStructure: String? { get }
    var lastInterceptSummary: String? { get }
    var lastObservedHTTPStatus: Int? { get }
    func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date,
        allowProbeWithoutCookies: Bool
    ) async -> AntigravityWebAdapterV1.FetchOutcome
}

/// Reads Antigravity 5H/Weekly quota via an isolated off-screen `WKWebView` loading
/// `https://antigravity.google.com` using the shared local `GoogleSessionStore`, passively
/// intercepting quota JSON responses (and performing a single-round Settings/Models navigation
/// fallback when the root page does not load quota) without reading prompts, code, emails, or cookies.
@MainActor
public final class AntigravityWebAdapterV1: NSObject, AntigravityQuotaFetching {
    public struct FetchOutcome: Sendable {
        public let snapshot: QuotaSnapshot
        public let redactedDiagnostic: String?
        public let errorDetail: String?
        public let hitRateLimit: Bool
        public let requiresAuth: Bool
        public let detectedPlan: SubscriptionPlanPreset?
        public let redactedPlanDiagnostic: String?

        public init(
            snapshot: QuotaSnapshot,
            redactedDiagnostic: String?,
            errorDetail: String?,
            hitRateLimit: Bool,
            requiresAuth: Bool,
            detectedPlan: SubscriptionPlanPreset? = nil,
            redactedPlanDiagnostic: String? = nil
        ) {
            self.snapshot = snapshot
            self.redactedDiagnostic = redactedDiagnostic
            self.errorDetail = errorDetail
            self.hitRateLimit = hitRateLimit
            self.requiresAuth = requiresAuth
            self.detectedPlan = detectedPlan
            self.redactedPlanDiagnostic = redactedPlanDiagnostic
        }
    }

    enum LoadCompletion {
        case quotaJSON(String)
        case authRequired(String)
        case rateLimited
        case noQuotaOnPage
    }

    static let messageHandlerName = "gquotaAntigravityUsage"
    static let webPageURL = URL(string: "https://antigravity.google.com/remote?settingsOpen=true&settingsScreen=Usage")!
    static let settingsFallbackURL = URL(string: "https://antigravity.google.com/remote?settingsOpen=true&settingsScreen=Usage")!

    static let quotaKeywords: [String] = WebAdapterRules.builtInDefault.antigravity.rpcKeywords

    private static func jsonStringArrayLiteral(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(values),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    private static func jsonStringLiteral(_ value: String?) -> String {
        guard let value,
              let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else {
            return "null"
        }
        return str
    }

    /// Injected at `atDocumentStart` to passively clone and inspect `fetch`/`XHR` responses
    /// containing rule-defined quota keywords or Antigravity `$rpc` endpoints without mutating page requests
    /// or reading conversations/code.
    static let networkHookScript: String = makeNetworkHookScript(rule: WebAdapterRules.builtInDefault.antigravity)

    static func makeNetworkHookScript(rule: WebServiceAdapterRule) -> String {
        let keywordsJSON = jsonStringArrayLiteral(rule.rpcKeywords.map { $0.lowercased() })
        let anchorsJSON = jsonStringArrayLiteral(rule.domAnchors.map { $0.lowercased() })
        return """
        (() => {
            if (window.__gquotaAntigravityHookInstalled) { return; }
            window.__gquotaAntigravityHookInstalled = true;

            const keywords = \(keywordsJSON);
            const domAnchors = \(anchorsJSON);

        const isExcludedSystemEndpoint = (url) => {
            const lower = String(url || '').toLowerCase();
            return lower.indexOf('accounts.google.com/rotatecookies') !== -1
                || lower.indexOf('accounts.google.com/listaccounts') !== -1
                || lower.indexOf('accounts.google.com/checkcookie') !== -1
                || lower.indexOf('accounts.google.com/o/oauth2/iframe') !== -1
                || lower.indexOf('play.google.com/log') !== -1
                || lower.indexOf('ogads-pa.clients6.google.com') !== -1
                || lower.indexOf('www.google.com/ccm/collect') !== -1
                || lower.indexOf('google.com/ccm/collect') !== -1
                || lower.indexOf('waa-pa.clients6.google.com') !== -1
                || lower.indexOf('signaler-pa.clients6.google.com') !== -1
                || lower.indexOf('peoplestack-pa.clients6.google.com') !== -1
                || lower.indexOf('notifications-pa.clients6.google.com') !== -1
                || lower.indexOf('jnn-pa.googleapis.com') !== -1
                || lower.indexOf('csp.withgoogle.com') !== -1
                || lower.indexOf('googletagmanager.com') !== -1
                || lower.indexOf('google-analytics.com') !== -1;
        };

        const isAntigravityRPCEndpoint = (url) => {
            const lower = String(url || '').toLowerCase();
            return lower.indexOf('aicode.clients6.google.com/$rpc/') !== -1
                || lower.indexOf('antigravity.google.com/$rpc/') !== -1
                || lower.indexOf('/$rpc/') !== -1
                || lower.indexOf('getuserprofile') !== -1
                || lower.indexOf('getuseraccountsettings') !== -1;
        };

        const matchesQuotaSignal = (url, body) => {
            const combined = (String(url || '') + '\\n' + String(body || '')).toLowerCase();
            for (let i = 0; i < keywords.length; i++) {
                if (combined.indexOf(keywords[i]) !== -1) {
                    return true;
                }
            }
            return false;
        };

        const postIntercepted = (url, status, body) => {
            try {
                const u = String(url || '');
                const strBody = typeof body === 'string' ? body : '';
                const numStatus = Number(status || 200);
                const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.gquotaAntigravityUsage;
                if (!handler) { return; }

                const isStaticAsset = /\\.(js|css|png|jpg|jpeg|svg|gif|webp|woff2?|ico)(\\?|$)/i.test(u);
                if (isExcludedSystemEndpoint(u)) {
                    if (!isStaticAsset && u) {
                        handler.postMessage({ kind: 'endpoint', url: u, status: numStatus });
                    }
                    return;
                }
                if (matchesQuotaSignal(u, strBody)) {
                    handler.postMessage({ kind: 'payload', url: u, status: numStatus, body: strBody });
                } else if (isAntigravityRPCEndpoint(u)) {
                    handler.postMessage({ kind: 'rpc_diagnostic', url: u, status: numStatus, body: strBody });
                } else if (!isStaticAsset && u) {
                    handler.postMessage({ kind: 'endpoint', url: u, status: numStatus });
                }
            } catch (_) {}
        };

        const origFetch = window.fetch;
        if (typeof origFetch === 'function') {
            window.fetch = async function(...args) {
                const response = await origFetch.apply(this, args);
                try {
                    const reqUrl = typeof args[0] === 'string'
                        ? args[0]
                        : (args[0] && typeof args[0].url === 'string' ? args[0].url : '');
                    const resUrl = response.url || reqUrl;
                    const status = response.status || 200;
                    const clone = response.clone();
                    clone.text().then(text => postIntercepted(resUrl, status, text)).catch(() => {});
                } catch (_) {}
                return response;
            };
        }

        const origOpen = XMLHttpRequest.prototype.open;
        const origSend = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.open = function(method, url, ...rest) {
            this.__gquotaAgyUrl = typeof url === 'string' ? url : String(url || '');
            return origOpen.apply(this, [method, url, ...rest]);
        };
        XMLHttpRequest.prototype.send = function(...args) {
            this.addEventListener('load', function() {
                try {
                    const resUrl = this.responseURL || this.__gquotaAgyUrl || '';
                    const rt = this.responseType;
                    let text = '';
                    if (!rt || rt === 'text') {
                        text = this.responseText || '';
                    } else if (rt === 'json' && this.response) {
                        text = JSON.stringify(this.response);
                    }
                    postIntercepted(resUrl, this.status || 200, text);
                } catch (_) {}
            });
            return origSend.apply(this, args);
        };

        // Cross-frame DOM observer: runs in every frame (including cross-origin iframes)
        const scanFrameForModelsUsage = () => {
            try {
                const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.gquotaAntigravityUsage;
                if (!handler || !document || !document.body) return false;
                const collectDeepRoots = (root, out) => {
                    if (!root) return;
                    out.push(root);
                    const all = root.querySelectorAll ? root.querySelectorAll('*') : [];
                    for (let i = 0; i < all.length; i++) {
                        if (all[i].shadowRoot) collectDeepRoots(all[i].shadowRoot, out);
                    }
                };
                const roots = [];
                collectDeepRoots(document, roots);
                let text = '';
                for (const r of roots) {
                    const target = r === document ? document.body : r;
                    if (target) text += ' ' + String(target.innerText || target.textContent || '');
                }
                const lower = text.toLowerCase();
                let anchorIdx = -1;
                for (let i = 0; i < domAnchors.length; i++) {
                    const idx = lower.indexOf(domAnchors[i]);
                    if (idx !== -1) { anchorIdx = idx; break; }
                }
                if (anchorIdx !== -1) {
                    const sliceStart = Math.max(0, anchorIdx - 160);
                    const sliced = text.slice(sliceStart, sliceStart + 2800);
                    if (/[0-9]{1,3}(?:\\.[0-9]+)?[ ]*%/.test(sliced)) {
                        handler.postMessage({ kind: 'dom_quota', url: String(location.href || ''), status: 200, body: sliced });
                        return true;
                    }
                }
            } catch (_) {}
            return false;
        };

        let frameScanAttempts = 0;
        const scheduleFrameScan = () => {
            const delay = frameScanAttempts < 10 ? 300 : 700;
            setTimeout(() => {
                frameScanAttempts++;
                if (!scanFrameForModelsUsage() && frameScanAttempts < 20) {
                    scheduleFrameScan();
                }
            }, delay);
        };
        scheduleFrameScan();
    })();
    """
    }

    /// Deep-traverses Light DOM + Shadow DOM to locate the quota panel using rule-defined
    /// `domAnchors` and multi-candidate sidebar tab traversal (`settingsButtonKeywords` -> `navigationTabKeywords`).
    static let settingsNavigationScript: String = makeSettingsNavigationScript(rule: WebAdapterRules.builtInDefault.antigravity)

    static func makeSettingsNavigationScript(
        rule: WebServiceAdapterRule,
        preferredTabKeyword: String? = nil
    ) -> String {
        var orderedTabs: [String] = []
        if let preferred = preferredTabKeyword?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !preferred.isEmpty {
            orderedTabs.append(preferred)
        }
        for kw in rule.navigationTabKeywords {
            let clean = kw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !clean.isEmpty && !orderedTabs.contains(clean) {
                orderedTabs.append(clean)
            }
        }
        let tabsJSON = jsonStringArrayLiteral(orderedTabs)
        let settingsJSON = jsonStringArrayLiteral(rule.settingsButtonKeywords.map { $0.lowercased() })
        let anchorsJSON = jsonStringArrayLiteral(rule.domAnchors.map { $0.lowercased() })
        return """
        (() => {
            const tabKeywords = \(tabsJSON);
            const settingsKeywords = \(settingsJSON);
            const domAnchors = \(anchorsJSON);
            const maxTabVisits = 5;
            const clickCooldownMs = 1200;

            const collectDeepRoots = (root, out) => {
                if (!root) return;
                out.push(root);
                const all = root.querySelectorAll ? root.querySelectorAll('*') : [];
                for (let i = 0; i < all.length; i++) {
                    if (all[i].shadowRoot) {
                        collectDeepRoots(all[i].shadowRoot, out);
                    }
                }
            };

            const roots = [];
            collectDeepRoots(document, roots);
            const iframes = Array.from(document.querySelectorAll('iframe'));
            let firstIfrSrc = '';
            for (const frame of iframes) {
                if (!firstIfrSrc && frame.src) {
                    try {
                        const u = new URL(frame.src, location.href);
                        firstIfrSrc = u.origin + u.pathname;
                    } catch (_) {
                        firstIfrSrc = String(frame.src).split('?')[0].slice(0, 80);
                    }
                }
                try {
                    if (frame.contentDocument) collectDeepRoots(frame.contentDocument, roots);
                } catch (_) {}
            }

            let combinedText = '';
            for (const r of roots) {
                const target = r === document ? document.body : r;
                if (!target) continue;
                combinedText += '\\n' + String(target.innerText || target.textContent || '');
            }
            const lowerText = combinedText.toLowerCase();
            let hasModelsUsage = false;
            for (let i = 0; i < domAnchors.length; i++) {
                if (lowerText.indexOf(domAnchors[i]) !== -1) {
                    hasModelsUsage = true;
                    break;
                }
            }
            const hasLimitWord = /(weekly|five hour|5-hour|5 hour|limit|refresh)/i.test(lowerText);
            const hasPct = /\\d{1,3}(?:\\.\\d+)?\\s*%/.test(combinedText);

            if ((hasModelsUsage || hasLimitWord) && hasPct && (hasModelsUsage || /(remaining|used|refresh|reset)/i.test(lowerText))) {
                return { action: 'already_open', matchedKeyword: window.__gquotaLastClickedTab || '', diag: 'ready(len=' + combinedText.length + ',ifr=' + iframes.length + ')' };
            }

            const isUsable = (el) => {
                if (!el || el.disabled) return false;
                const style = window.getComputedStyle ? window.getComputedStyle(el) : null;
                if (style && (style.display === 'none' || style.visibility === 'hidden')) return false;
                return true;
            };

            const findBestTarget = (matcher) => {
                const interactiveSel = 'button, a, [role="tab"], [role="menuitem"], [role="button"]';
                for (const r of roots) {
                    const found = r.querySelectorAll ? r.querySelectorAll(interactiveSel) : [];
                    for (let i = 0; i < found.length; i++) {
                        const el = found[i];
                        if (!isUsable(el) || (el.children && el.children.length > 5)) continue;
                        if (matcher(el)) return el;
                    }
                }
                let deepest = null;
                for (const r of roots) {
                    const found = r.querySelectorAll ? r.querySelectorAll('li, div, span') : [];
                    for (let i = 0; i < found.length; i++) {
                        const el = found[i];
                        if (!isUsable(el) || (el.children && el.children.length > 3)) continue;
                        if (matcher(el)) {
                            const interactiveAncestor = el.closest ? el.closest(interactiveSel) : null;
                            if (interactiveAncestor && isUsable(interactiveAncestor)) return interactiveAncestor;
                            deepest = el;
                        }
                    }
                }
                return deepest;
            };

            const getElLabel = (el) => String(el.innerText || el.textContent || '').trim().toLowerCase();
            const getElAria = (el) => String((el.getAttribute && el.getAttribute('aria-label')) || '').trim().toLowerCase();

            const findCandidateTab = (visited) => {
                for (let k = 0; k < tabKeywords.length; k++) {
                    const kw = tabKeywords[k];
                    if (visited.indexOf(kw) !== -1) continue;
                    const exact = findBestTarget((el) => {
                        const text = getElLabel(el);
                        const aria = getElAria(el);
                        return text === kw || aria === kw;
                    });
                    if (exact) return { el: exact, keyword: kw };
                }
                for (let k = 0; k < tabKeywords.length; k++) {
                    const kw = tabKeywords[k];
                    if (kw.length < 4 || visited.indexOf(kw) !== -1) continue;
                    const partial = findBestTarget((el) => {
                        const text = getElLabel(el);
                        const aria = getElAria(el);
                        if (text.length > 48 && aria.length > 48) return false;
                        return text.indexOf(kw) !== -1 || aria.indexOf(kw) !== -1;
                    });
                    if (partial) return { el: partial, keyword: kw };
                }
                return null;
            };

            const settingsEl = findBestTarget((el) => {
                const text = getElLabel(el);
                const aria = getElAria(el);
                return settingsKeywords.indexOf(text) !== -1 || settingsKeywords.indexOf(aria) !== -1;
            });

            const fireClick = (el) => {
                try {
                    el.scrollIntoView && el.scrollIntoView({ block: 'center' });
                    const opts = { bubbles: true, cancelable: true, view: window };
                    el.dispatchEvent(new PointerEvent('pointerdown', opts));
                    el.dispatchEvent(new MouseEvent('mousedown', opts));
                    el.dispatchEvent(new PointerEvent('pointerup', opts));
                    el.dispatchEvent(new MouseEvent('mouseup', opts));
                    el.dispatchEvent(new MouseEvent('click', opts));
                    el.click();
                } catch (_) {
                    try { el.click(); } catch (__) {}
                }
            };

            const visited = Array.isArray(window.__gquotaVisitedTabs) ? window.__gquotaVisitedTabs : [];
            const nextCandidate = visited.length < maxTabVisits ? findCandidateTab(visited) : null;

            const safeTitle = String(document.title || '')
                .replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}/gi, '<email>')
                .slice(0, 48);

            let diag = 'len=' + combinedText.length
                + ',mu=' + (hasModelsUsage ? 1 : 0)
                + ',pct=' + (hasPct ? 1 : 0)
                + ',mTab=' + (nextCandidate ? nextCandidate.keyword : 0)
                + ',sBtn=' + (settingsEl ? settingsEl.tagName.toLowerCase() : 0)
                + ',visited=' + visited.length
                + ',ifr=' + iframes.length;
            if (safeTitle) diag += ',title=' + safeTitle;
            if (firstIfrSrc) diag += ',ifrSrc=' + firstIfrSrc;

            const nowMs = Date.now();
            const lastTabClick = window.__gquotaLastTabClick || 0;
            if (nextCandidate && (nowMs - lastTabClick) >= clickCooldownMs) {
                visited.push(nextCandidate.keyword);
                window.__gquotaVisitedTabs = visited;
                window.__gquotaLastClickedTab = nextCandidate.keyword;
                window.__gquotaLastTabClick = nowMs;
                fireClick(nextCandidate.el);
                return { action: 'clicked', matchedKeyword: nextCandidate.keyword, diag };
            }

            const settingsAttempts = window.__gquotaSettingsAttempts || 0;
            const lastSettingsClick = window.__gquotaLastSettingsClick || 0;
            if (!nextCandidate && visited.length === 0 && settingsEl && settingsAttempts < 3 && (nowMs - lastSettingsClick) >= 1600) {
                window.__gquotaSettingsAttempts = settingsAttempts + 1;
                window.__gquotaLastSettingsClick = nowMs;
                fireClick(settingsEl);
                return { action: 'clicked_settings', matchedKeyword: 'settings', diag };
            }
            return { action: 'waiting', diag };
        })();
        """
    }

    /// Scans only quota/usage DOM blocks and SSR `<script>` tags for quota percentage / remaining
    /// fraction / reset time snippets (strictly excluding conversations, prompts, code editors, and PII),
    /// and collects allowlisted static UI navigation labels for redacted diagnostics.
    static let quotaDOMAndSSRScanScript: String = makeQuotaDOMAndSSRScanScript(rule: WebAdapterRules.builtInDefault.antigravity)

    static func makeQuotaDOMAndSSRScanScript(rule: WebServiceAdapterRule) -> String {
        let anchorsJSON = jsonStringArrayLiteral(rule.domAnchors.map { $0.lowercased() })
        let baseSSR = ["remainingFraction", "percentageUsed", "retrieveUserQuotaSummary", "retrieveUserQuota", "fetchAvailableModels", "listAvailableModels", "getUsageInfo", "modelQuota", "baselineQuota"]
        var mergedSSR: [String] = baseSSR
        for kw in rule.rpcKeywords where !mergedSSR.contains(where: { $0.caseInsensitiveCompare(kw) == .orderedSame }) {
            mergedSSR.append(kw)
        }
        let ssrKeywordsJSON = jsonStringArrayLiteral(mergedSSR)
        return """
        (() => {
            const domAnchors = \(anchorsJSON);
            const ssrKeywords = \(ssrKeywordsJSON);
        const excludedSelector = [
            'pre',
            'code',
            'textarea',
            'input',
            '[contenteditable="true"]',
            '[role="log"]',
            '[role="feed"]',
            '.monaco-editor',
            '.cm-editor',
            'chat-window',
            'conversation-container',
            'user-query',
            'model-response',
            '[data-message-id]',
            '.chat-history',
            '.conversation'
        ].join(', ');

        const isExcluded = (el) => {
            if (!el || !el.closest) return false;
            return Boolean(el.closest(excludedSelector));
        };

        const stripXSSIPrefix = (raw) => {
            let s = String(raw || '').trim();
            if (s.startsWith(")]}'")) {
                const nl = s.indexOf('\\n');
                s = (nl !== -1 ? s.slice(nl + 1) : s.slice(4)).trim();
            }
            return s;
        };

        const sliceBalancedJSON = (src, startIdx) => {
            const maxEnd = Math.min(src.length, startIdx + 65536);
            let depth = 0;
            let inStr = false;
            let escaped = false;
            for (let i = startIdx; i < maxEnd; i++) {
                const ch = src[i];
                if (inStr) {
                    if (escaped) { escaped = false; }
                    else if (ch === '\\\\') { escaped = true; }
                    else if (ch === '"') { inStr = false; }
                } else {
                    if (ch === '"') { inStr = true; }
                    else if (ch === '{') { depth++; }
                    else if (ch === '}') {
                        depth--;
                        if (depth === 0) {
                            return src.slice(startIdx, i + 1);
                        }
                    }
                }
            }
            return null;
        };

        const hasQuotaField = (node, depth = 0) => {
            if (!node || typeof node !== 'object' || depth > 8) return false;
            if (Array.isArray(node)) {
                return node.some(item => hasQuotaField(item, depth + 1));
            }
            if (node.remainingFraction !== undefined
                || node.percentageUsed !== undefined
                || node.modelQuota !== undefined
                || node.baselineQuota !== undefined
                || node.usageLimits !== undefined) {
                return true;
            }
            for (const key of Object.keys(node)) {
                const lk = key.toLowerCase();
                if (lk === 'email' || lk === 'cookie' || lk === 'cookies' || lk === 'token'
                    || lk === 'accesstoken' || lk === 'prompts' || lk === 'conversations'
                    || lk === 'messages' || lk === 'code' || lk === 'files') {
                    continue;
                }
                if (hasQuotaField(node[key], depth + 1)) return true;
            }
            return false;
        };

        const ssrPayloads = [];
        const scripts = Array.from(document.querySelectorAll('script')).filter(el => !isExcluded(el));
        for (const el of scripts) {
            const raw = stripXSSIPrefix(el.textContent || '');
            if (!raw) continue;
            const rawLower = raw.toLowerCase();
            const matchedKw = ssrKeywords.find(kw => rawLower.indexOf(kw.toLowerCase()) !== -1);
            if (!matchedKw) continue;

            if (raw.startsWith('{') || raw.startsWith('[')) {
                try {
                    const parsed = JSON.parse(raw);
                    if (hasQuotaField(parsed)) {
                        ssrPayloads.push(raw);
                        if (ssrPayloads.length >= 2) break;
                        continue;
                    }
                } catch (_) {}
            }

            let attempts = 0;
            const hit = raw.indexOf(matchedKw);
            for (let i = hit - 1; i >= 0 && attempts < 16; i--) {
                if (raw[i] !== '{') continue;
                attempts++;
                const slice = sliceBalancedJSON(raw, i);
                if (!slice || slice.indexOf(matchedKw) === -1) continue;
                try {
                    const parsed = JSON.parse(slice);
                    if (hasQuotaField(parsed)) {
                        ssrPayloads.push(slice);
                        break;
                    }
                } catch (_) {}
            }
            if (ssrPayloads.length >= 2) break;
        }

        const quotaContainers = Array.from(document.querySelectorAll([
            '[data-quota]',
            '[data-usage]',
            '[data-testid*="quota" i]',
            '[data-testid*="usage" i]',
            '[aria-label*="quota" i]',
            '[aria-label*="usage" i]',
            '[aria-label*="limit" i]',
            '[class*="quota" i]',
            '[class*="usage" i]',
            '[role="dialog"]'
        ].join(', '))).filter(el => !isExcluded(el));

        const quotaTextSnippets = [];
        for (const el of quotaContainers.slice(0, 8)) {
            const clone = el.cloneNode(true);
            clone.querySelectorAll(excludedSelector + ', script, style').forEach(n => n.remove());
            const txt = (clone.innerText || clone.textContent || '').trim();
            if (!txt) continue;
            if (/\\d{1,3}(?:\\.\\d+)?\\s*%/i.test(txt)
                && /(5h|5-hour|5 hour|five hour|weekly|week|remaining|used|reset|refresh|quota|credit|用量|配額|額度|剩餘|已用)/i.test(txt)) {
                quotaTextSnippets.push(txt.slice(0, 2800));
            }
        }

        // Deep fallback: walk Light DOM + open Shadow Roots + same-origin iframes for "Usage" / "Models & Usage"
        if (quotaTextSnippets.length === 0) {
            const collectText = (root) => {
                if (!root) return '';
                let out = '';
                if (root.nodeType === 1 || root.nodeType === 11) {
                    if (root.nodeType === 1 && isExcluded(root)) return '';
                    if (root.shadowRoot) out += '\\n' + collectText(root.shadowRoot);
                    const children = root.childNodes || [];
                    for (let i = 0; i < children.length; i++) {
                        const child = children[i];
                        if (child.nodeType === 3) {
                            const t = String(child.nodeValue || '').trim();
                            if (t) out += ' ' + t;
                        } else if (child.nodeType === 1) {
                            const tag = String(child.tagName || '').toLowerCase();
                            if (tag === 'script' || tag === 'style' || tag === 'noscript' || tag === 'svg') continue;
                            out += '\\n' + collectText(child);
                        }
                    }
                }
                return out;
            };
            let deepText = document.body ? collectText(document.body) : '';
            const frames = Array.from(document.querySelectorAll('iframe'));
            for (const f of frames) {
                try {
                    if (f.contentDocument && f.contentDocument.body) {
                        deepText += '\\n' + collectText(f.contentDocument.body);
                    }
                } catch (_) {}
            }
            const lowerDeep = deepText.toLowerCase();
            let fallbackIdx = -1;
            for (let i = 0; i < domAnchors.length; i++) {
                const idx = lowerDeep.indexOf(domAnchors[i]);
                if (idx !== -1) { fallbackIdx = idx; break; }
            }
            if (fallbackIdx !== -1) {
                const sliceStart = Math.max(0, fallbackIdx - 160);
                const sliced = deepText.slice(sliceStart, sliceStart + 2800);
                if (/\\d{1,3}(?:\\.\\d+)?\\s*%/i.test(sliced)) {
                    quotaTextSnippets.push(sliced);
                }
            }
        }

        // Collect strictly allowlisted static UI navigation labels (never project names or personal data)
        const staticNavAllowlist = [
            'home', 'dashboard', 'overview', 'workspace', 'workspaces', 'instances',
            'settings', 'preferences', 'models', 'usage', 'quota', 'credits',
            'billing', 'plan', 'plans', 'account', 'profile', 'extensions',
            'agents', 'docs', 'documentation', 'help', 'support',
            '首頁', '總覽', '工作區', '執行個體', '設定', '偏好設定', '模型', '用量', '配額', '額度', '帳單', '方案', '帳戶', '說明',
            '首页', '总览', '工作区', '实例', '设置', '偏好设置', '额度', '账单', '账户', '帮助'
        ];
        const staticNavItems = [];
        const navElements = Array.from(document.querySelectorAll('nav a, nav button, aside a, aside button, header a, header button, [role="navigation"] a, [role="navigation"] button, [role="tab"], [role="menuitem"]'));
        for (const el of navElements) {
            const rawLabel = String(el.innerText || el.textContent || el.getAttribute('aria-label') || '').trim();
            if (!rawLabel || rawLabel.length > 32) continue;
            const lower = rawLabel.toLowerCase();
            const matched = staticNavAllowlist.find(term => lower === term || lower.startsWith(term + ' ') || lower.endsWith(' ' + term));
            if (matched && staticNavItems.indexOf(matched) === -1) {
                staticNavItems.push(matched);
                if (staticNavItems.length >= 16) break;
            }
        }

        // Collect safe, non-PII subscription/plan badge snippets from allowlisted header/plan/quota containers
        const domPlanSnippets = [];
        const planContainers = Array.from(document.querySelectorAll([
            '[data-plan]',
            '[data-tier]',
            '[class*="plan" i]',
            '[class*="tier" i]',
            '[class*="subscription" i]',
            '[class*="badge" i]',
            '[class*="account" i]',
            '[data-quota]',
            '[data-usage]',
            'header',
            '[role="banner"]',
            '[role="dialog"]'
        ].join(', '))).filter(el => !isExcluded(el));
        for (const el of planContainers.slice(0, 20)) {
            let txt = '';
            if (el.querySelector && !el.querySelector(excludedSelector + ', script, style')) {
                txt = (el.innerText || el.textContent || '').trim();
            } else {
                const clone = el.cloneNode(true);
                clone.querySelectorAll(excludedSelector + ', script, style').forEach(n => n.remove());
                txt = (clone.innerText || clone.textContent || '').trim();
            }
            if (!txt) continue;
            const parts = txt.split(/[\\n\\r|·•]+/);
            for (const part of parts) {
                const clean = part.replace(/\\s+/g, ' ').trim();
                if (!clean || clean.length > 80) continue;
                if (/[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}/i.test(clean)) continue;
                if (/(ultra|pro|free|免費|免费)/i.test(clean) && domPlanSnippets.indexOf(clean) === -1) {
                    domPlanSnippets.push(clean);
                    if (domPlanSnippets.length >= 20) break;
                }
            }
            if (domPlanSnippets.length >= 20) break;
        }

        return {
            ssrPayloads,
            domQuotaText: quotaTextSnippets.join('\\n').slice(0, 3200),
            domPlanSnippets,
            staticNavItems
        };
    })();
    """
    }

    private let sessionStore: GoogleSessionStore
    private let rulesService: WebAdapterRulesService
    private let postFinishGraceSeconds: TimeInterval
    private let homeWaitBeforeSettingsNavSeconds: TimeInterval
    private let settingsNavWaitSeconds: TimeInterval
    private let allowLoopbackSettingsNavigationForTesting: Bool
    private var hiddenWebView: WKWebView?
    private var offscreenHostWindow: NSWindow?
    private var installedRulesVersion: String?
    private var activeRule: WebServiceAdapterRule = WebAdapterRules.builtInDefault.antigravity
    private var activeRulesVersion: String = WebAdapterRules.builtInDefault.versionLabel
    private var activePreferredTabKeyword: String?
    private var lastMatchedTabKeyword: String?
    private var pendingContinuation: CheckedContinuation<Result<LoadCompletion, Error>, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var postFinishTask: Task<Void, Never>?
    private var activeGeneration: UInt64 = 0
    private var activeNavigation: WKNavigation?
    private var cancelledNavigations: Set<ObjectIdentifier> = []
    private var capturedPayloads: [String] = []
    private var observedEndpoints: [String] = []
    private var observedStaticNavItems: [String] = []
    private var observedRPCSkeletons: [(endpoint: String, skeleton: String)] = []
    private var observedRPCTierResult: SubscriptionTierDetectionResult?
    private var observedDOMDetectedPlan: SubscriptionPlanPreset?
    private var lastTierRedactedStructure: String?
    private var lastLoadedURL: URL?
    private var lastDOMProbeDiag: String?
    private var didAttemptSettingsNavigation: Bool = false

    public private(set) var lastRedactedStructure: String?
    public private(set) var lastInterceptSummary: String?
    public private(set) var lastObservedHTTPStatus: Int?

    public convenience init(
        sessionStore: GoogleSessionStore,
        rulesService: WebAdapterRulesService = .shared,
        postFinishGraceSeconds: TimeInterval = 16.0
    ) {
        self.init(
            sessionStore: sessionStore,
            rulesService: rulesService,
            postFinishGraceSeconds: postFinishGraceSeconds,
            homeWaitBeforeSettingsNavSeconds: 1.0,
            settingsNavWaitSeconds: 10.0,
            allowLoopbackSettingsNavigationForTesting: false
        )
    }

    init(
        sessionStore: GoogleSessionStore,
        rulesService: WebAdapterRulesService = .shared,
        postFinishGraceSeconds: TimeInterval = 6.0,
        homeWaitBeforeSettingsNavSeconds: TimeInterval = 2.0,
        settingsNavWaitSeconds: TimeInterval = 3.5,
        allowLoopbackSettingsNavigationForTesting: Bool = false
    ) {
        self.sessionStore = sessionStore
        self.rulesService = rulesService
        self.postFinishGraceSeconds = postFinishGraceSeconds
        self.homeWaitBeforeSettingsNavSeconds = homeWaitBeforeSettingsNavSeconds
        self.settingsNavWaitSeconds = settingsNavWaitSeconds
        self.allowLoopbackSettingsNavigationForTesting = allowLoopbackSettingsNavigationForTesting
        super.init()
    }

    public func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date = Date(),
        allowProbeWithoutCookies: Bool = false
    ) async -> FetchOutcome {
        if !allowProbeWithoutCookies {
            let hasCookies = await sessionStore.hasActiveSessionCookies()
            guard hasCookies else {
                lastInterceptSummary = "not_signed_in rules_version=\(rulesService.status.version) cached_tab=\(rulesService.cachedRoute(for: .antigravity)?.tabKeyword ?? "<none>")"
                lastObservedHTTPStatus = nil
                return FetchOutcome(
                    snapshot: QuotaSnapshot.unauthenticated(service: .antigravity, now: now, device: deviceName)
                        .withLocalTokens(localTokens),
                    redactedDiagnostic: nil,
                    errorDetail: nil,
                    hitRateLimit: false,
                    requiresAuth: true
                )
            }
        }

        let candidates = rulesService.prioritizedCandidateURLs(for: .antigravity)
        let effectiveCandidates = candidates.isEmpty ? [Self.webPageURL] : Array(candidates.prefix(3))
        var lastOutcome: FetchOutcome?
        for candidateURL in effectiveCandidates {
            let outcome = await fetchSnapshot(
                url: candidateURL,
                previous: previous,
                localTokens: localTokens,
                deviceName: deviceName,
                now: now
            )
            lastOutcome = outcome
            if outcome.snapshot.dataSource.isHealthy || outcome.requiresAuth || outcome.hitRateLimit {
                return outcome
            }
        }
        if let lastOutcome {
            return lastOutcome
        }
        return await fetchSnapshot(
            url: Self.webPageURL,
            previous: previous,
            localTokens: localTokens,
            deviceName: deviceName,
            now: now
        )
    }

    func fetchSnapshot(
        url: URL,
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date = Date()
    ) async -> FetchOutcome {
        let loadResult = await loadWebPage(url: url, now: now)
        switch loadResult {
        case .failure(let error):
            let nsErr = error as NSError
            let detail = "WebKit \(nsErr.domain) (\(nsErr.code))"
            lastInterceptSummary = formattedEndpointSummary(prefix: "load_failed(\(nsErr.code))")
            return FetchOutcome(
                snapshot: QuotaSnapshot.parseError(service: .antigravity, localTokens: localTokens, now: now, device: deviceName),
                redactedDiagnostic: lastRedactedStructure,
                errorDetail: detail,
                hitRateLimit: false,
                requiresAuth: false
            )

        case .success(.authRequired(let reason)):
            return FetchOutcome(
                snapshot: QuotaSnapshot.unauthenticated(service: .antigravity, now: now, device: deviceName)
                    .withLocalTokens(localTokens),
                redactedDiagnostic: lastRedactedStructure,
                errorDetail: reason,
                hitRateLimit: false,
                requiresAuth: true
            )

        case .success(.rateLimited):
            let degraded = previous.dataSource.isHealthy
                ? previous.withDataSource(.stale).withLocalTokens(localTokens)
                : QuotaSnapshot.parseError(service: .antigravity, localTokens: localTokens, now: now, device: deviceName)
            return FetchOutcome(
                snapshot: degraded,
                redactedDiagnostic: lastRedactedStructure,
                errorDetail: "HTTP 429",
                hitRateLimit: true,
                requiresAuth: false
            )

        case .success(.quotaJSON(let rawBody)):
            if observedRPCTierResult == nil && observedDOMDetectedPlan == nil {
                await scanPageForPlanBadgeIfNeeded()
            }
            let data = Data(rawBody.utf8)
            lastRedactedStructure = AntigravityConnectRPCParser.redactedStructureSummary(from: data)
            let resolvedPlan = resolvedDetectedSubscriptionPlan()
            let resolvedPlanDiag = resolvedRedactedPlanDiagnostic()
            switch AntigravityConnectRPCParser.parseWebQuotaPayload(data: data, now: now) {
            case .parsed(let gemini, let antigravity):
                // Primary: Antigravity's Gemini Models pool; Secondary: Claude & GPT models pool
                if let primaryPool = gemini ?? antigravity {
                    let secondary: SecondaryPoolQuota? = if gemini != nil, let claudePool = antigravity {
                        SecondaryPoolQuota(
                            displayName: "Claude / GPT",
                            fiveHour: claudePool.fiveHour,
                            weekly: claudePool.weekly
                        )
                    } else {
                        nil
                    }
                    let snap = QuotaSnapshot(
                        service: .antigravity,
                        fiveHour: primaryPool.fiveHour,
                        weekly: primaryPool.weekly,
                        secondaryPool: secondary,
                        trendPoints: previous.trendPoints,
                        localTokens: localTokens,
                        dataSource: .accountSession,
                        syncedAt: now,
                        sourceDevice: deviceName
                    )
                    rulesService.recordSuccessfulRoute(
                        for: .antigravity,
                        url: lastLoadedURL ?? url,
                        tabKeyword: lastMatchedTabKeyword,
                        now: now
                    )
                    return FetchOutcome(
                        snapshot: snap,
                        redactedDiagnostic: lastRedactedStructure,
                        errorDetail: nil,
                        hitRateLimit: false,
                        requiresAuth: false,
                        detectedPlan: resolvedPlan,
                        redactedPlanDiagnostic: resolvedPlanDiag
                    )
                }
                return makeParseErrorOutcome(reason: "Missing Antigravity quota pool", localTokens: localTokens, now: now, deviceName: deviceName)

            case .parseError(let reason):
                return makeParseErrorOutcome(reason: reason, localTokens: localTokens, now: now, deviceName: deviceName)
            }

        case .success(.noQuotaOnPage):
            if observedRPCTierResult == nil && observedDOMDetectedPlan == nil {
                await scanPageForPlanBadgeIfNeeded()
            }
            lastRedactedStructure = buildNoQuotaRedactedDiagnostic()
            lastInterceptSummary = formattedEndpointSummary(prefix: "no_quota_intercepted")
            let httpNote = lastObservedHTTPStatus.flatMap { $0 != 200 ? "HTTP \($0)" : nil }
            return makeParseErrorOutcome(
                reason: httpNote ?? "No Antigravity quota response intercepted",
                localTokens: localTokens,
                now: now,
                deviceName: deviceName
            )
        }
    }

    func loadWebPage(url: URL, now: Date = Date()) async -> Result<LoadCompletion, Error> {
        activeRule = rulesService.currentRules.antigravity
        activeRulesVersion = rulesService.status.version
        activePreferredTabKeyword = rulesService.cachedRoute(for: .antigravity)?.tabKeyword
        lastMatchedTabKeyword = nil

        let webView = ensureHiddenWebView()

        cancelPendingLoad(with: CancellationError())
        capturedPayloads.removeAll()
        observedEndpoints.removeAll()
        observedStaticNavItems.removeAll()
        observedRPCSkeletons.removeAll()
        observedRPCTierResult = nil
        observedDOMDetectedPlan = nil
        lastTierRedactedStructure = nil
        lastObservedHTTPStatus = nil
        lastLoadedURL = nil
        lastDOMProbeDiag = nil
        lastRedactedStructure = nil
        didAttemptSettingsNavigation = false
        lastInterceptSummary = "loading"

        let generation = activeGeneration &+ 1
        activeGeneration = generation

        return await withCheckedContinuation { continuation in
            self.pendingContinuation = continuation
            self.timeoutTask?.cancel()
            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(24))
                guard let self, self.activeGeneration == generation else { return }
                self.cancelPendingLoad(with: NSError(domain: "GQuota.AntigravityAdapter", code: NSURLErrorTimedOut))
            }
            self.activeNavigation = webView.load(URLRequest(url: url))
        }
    }

    private func makeParseErrorOutcome(
        reason: String,
        localTokens: LocalTokens,
        now: Date,
        deviceName: String
    ) -> FetchOutcome {
        FetchOutcome(
            snapshot: QuotaSnapshot.parseError(service: .antigravity, localTokens: localTokens, now: now, device: deviceName),
            redactedDiagnostic: lastRedactedStructure,
            errorDetail: reason,
            hitRateLimit: false,
            requiresAuth: false,
            detectedPlan: resolvedDetectedSubscriptionPlan(),
            redactedPlanDiagnostic: resolvedRedactedPlanDiagnostic()
        )
    }

    private func ensureHiddenWebView() -> WKWebView {
        if let existing = hiddenWebView, installedRulesVersion == activeRulesVersion {
            return existing
        }
        if let existing = hiddenWebView {
            existing.stopLoading()
            existing.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
            hiddenWebView = nil
            offscreenHostWindow?.contentView = nil
            offscreenHostWindow?.close()
            offscreenHostWindow = nil
        }
        let config = sessionStore.makeWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let hookScript = WKUserScript(
            source: Self.makeNetworkHookScript(rule: activeRule),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(hookScript)
        config.userContentController.add(WeakAntigravityMessageHandler(delegate: self), name: Self.messageHandlerName)

        let frame = NSRect(x: 0, y: 0, width: 1280, height: 840)
        let webView = WKWebView(frame: frame, configuration: config)
        webView.customUserAgent = GoogleSessionStore.safariUserAgent
        webView.navigationDelegate = self

        // Attach to an onscreen, near-zero-alpha, click-through NSWindow ordered behind all apps
        // so macOS WindowServer/WebKit treats the WKWebView as non-occluded and hydrates the SPA.
        let hostWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 840),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        hostWindow.alphaValue = 0.01
        hostWindow.ignoresMouseEvents = true
        hostWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hostWindow.contentView = webView
        hostWindow.orderBack(nil)

        installedRulesVersion = activeRulesVersion
        offscreenHostWindow = hostWindow
        hiddenWebView = webView
        return webView
    }

    private func completePendingLoad(with result: Result<LoadCompletion, Error>, generation: UInt64) {
        guard activeGeneration == generation, let pending = pendingContinuation else { return }
        timeoutTask?.cancel()
        timeoutTask = nil
        postFinishTask?.cancel()
        postFinishTask = nil
        activeNavigation = nil
        pendingContinuation = nil
        pending.resume(returning: result)
    }

    private func cancelPendingLoad(with error: Error) {
        timeoutTask?.cancel()
        timeoutTask = nil
        postFinishTask?.cancel()
        postFinishTask = nil
        if let nav = activeNavigation {
            if cancelledNavigations.count > 16 {
                cancelledNavigations.removeAll()
            }
            cancelledNavigations.insert(ObjectIdentifier(nav))
            activeNavigation = nil
        }
        hiddenWebView?.stopLoading()
        if let pending = pendingContinuation {
            pendingContinuation = nil
            pending.resume(returning: .failure(error))
        }
    }

    static func isExcludedSystemEndpoint(_ rawURL: String) -> Bool {
        if let components = URLComponents(string: rawURL), let host = components.host?.lowercased() {
            let path = components.path.lowercased()
            if host == "accounts.google.com" && (
                path.hasPrefix("/rotatecookies")
                    || path.hasPrefix("/listaccounts")
                    || path.hasPrefix("/checkcookie")
                    || path.hasPrefix("/o/oauth2/iframe")
            ) {
                return true
            }
            if host == "play.google.com" && path.hasPrefix("/log") {
                return true
            }
            if (host == "www.google.com" || host == "google.com") && path.hasPrefix("/ccm/collect") {
                return true
            }
            let excludedHosts: Set<String> = [
                "ogads-pa.clients6.google.com",
                "waa-pa.clients6.google.com",
                "signaler-pa.clients6.google.com",
                "peoplestack-pa.clients6.google.com",
                "notifications-pa.clients6.google.com",
                "jnn-pa.googleapis.com",
                "csp.withgoogle.com",
                "www.googletagmanager.com",
                "www.google-analytics.com"
            ]
            if excludedHosts.contains(host) {
                return true
            }
        }
        let lower = rawURL.lowercased()
        return lower.contains("accounts.google.com/rotatecookies")
            || lower.contains("play.google.com/log")
            || lower.contains("ogads-pa.clients6.google.com")
            || lower.contains("www.google.com/ccm/collect")
            || lower.contains("waa-pa.clients6.google.com")
            || lower.contains("signaler-pa.clients6.google.com")
    }

    static func isAntigravityRPCEndpoint(_ rawURL: String) -> Bool {
        let lower = rawURL.lowercased()
        return lower.contains("aicode.clients6.google.com/$rpc/")
            || lower.contains("antigravity.google.com/$rpc/")
            || lower.contains("/$rpc/")
            || isTierProfileEndpoint(lower)
    }

    static func isTierProfileEndpoint(_ rawURL: String) -> Bool {
        let lower = rawURL.lowercased()
        return lower.contains("getuserprofile")
            || lower.contains("getuseraccountsettings")
            || lower.contains("getuserstatus")
    }

    static func matchesQuotaSignal(url: String, body: String, keywords: [String] = quotaKeywords) -> Bool {
        let combined = "\(url)\n\(body)".lowercased()
        return keywords.contains { combined.contains($0.lowercased()) }
    }

    private func shouldAttemptSettingsNavigation(for url: URL?) -> Bool {
        guard let url, let host = url.host?.lowercased() else { return false }
        let path = url.path.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isLandingPath = path.isEmpty || path == "/" || path == "/remote" || path == "/remote/"
        guard isLandingPath else { return false }
        if host == "antigravity.google.com" {
            return true
        }
        if allowLoopbackSettingsNavigationForTesting && (host == "127.0.0.1" || host == "localhost") {
            return true
        }
        return false
    }

    private func resolvedSettingsFallbackURL(from currentURL: URL?) -> URL {
        guard allowLoopbackSettingsNavigationForTesting,
              let currentURL,
              let host = currentURL.host?.lowercased(),
              host == "127.0.0.1" || host == "localhost",
              var components = URLComponents(url: currentURL, resolvingAgainstBaseURL: false) else {
            return Self.settingsFallbackURL
        }
        components.path = "/settings"
        components.query = nil
        components.fragment = nil
        return components.url ?? Self.settingsFallbackURL
    }

    private static func redactedURLDescription(_ rawURL: String) -> String {
        guard let components = URLComponents(string: rawURL) else {
            return "<unknown-url>"
        }
        if components.scheme?.lowercased() == "file" {
            return "file://\(components.path)"
        }
        guard let host = components.host else {
            return "<unknown-url>"
        }
        let portSuffix = components.port.map { ":\($0)" } ?? ""
        return "\(components.scheme ?? "https")://\(host)\(portSuffix)\(components.path)"
    }

    private var redactedLandingURLDescription: String {
        guard let lastLoadedURL else { return "<none>" }
        return Self.redactedURLDescription(lastLoadedURL.absoluteString)
    }

    private func recordObservedEndpoint(_ redactedEndpoint: String, status: Int) {
        let entry = "\(redactedEndpoint) [\(status)]"
        if !observedEndpoints.contains(entry), observedEndpoints.count < 30 {
            observedEndpoints.append(entry)
        }
    }

    private func recordObservedRPCSkeleton(endpoint: String, body: String) {
        let lower = endpoint.lowercased()
        let isPriorityEndpoint = lower.contains("quota") || Self.isTierProfileEndpoint(lower)
        guard !observedRPCSkeletons.contains(where: { $0.endpoint == endpoint }),
              (isPriorityEndpoint || observedRPCSkeletons.count < 6),
              let skeleton = Self.redactedJSONKeySkeleton(from: body, expandArrays: isPriorityEndpoint) else {
            return
        }
        if isPriorityEndpoint {
            observedRPCSkeletons.insert((endpoint: endpoint, skeleton: skeleton), at: 0)
            if observedRPCSkeletons.count > 7 {
                observedRPCSkeletons.removeLast()
            }
        } else {
            observedRPCSkeletons.append((endpoint: endpoint, skeleton: skeleton))
        }
    }

    private func inspectRPCBodyForSubscriptionTier(endpoint: String, body: String) {
        let data = Data(body.utf8)
        let isTierEndpoint = Self.isTierProfileEndpoint(endpoint)
        if let jsonResult = SubscriptionTierDetector.detectFromJSON(data: data, endpointHint: endpoint) {
            if observedRPCTierResult == nil || isTierEndpoint {
                observedRPCTierResult = jsonResult
            }
            if isTierEndpoint, let skeleton = Self.redactedJSONKeySkeleton(from: body, expandArrays: true) {
                lastTierRedactedStructure = "// \(endpoint)\n\(skeleton)"
            }
        } else if isTierEndpoint {
            if let skeleton = Self.redactedJSONKeySkeleton(from: body, expandArrays: true) {
                lastTierRedactedStructure = "// \(endpoint)\n\(skeleton)"
            } else {
                let binaryResult = SubscriptionTierDetector.detectFromBinaryRPC(data: data, endpointHint: endpoint)
                if let binaryResult {
                    observedRPCTierResult = observedRPCTierResult ?? binaryResult
                }
                let hintLine = binaryResult?.redactedTierFieldSummary ?? "<non-json payload bytes=\(data.count)>"
                lastTierRedactedStructure = "// \(endpoint)\n\(hintLine)"
            }
        }
    }

    private func resolvedDetectedSubscriptionPlan() -> SubscriptionPlanPreset? {
        observedRPCTierResult?.plan ?? observedDOMDetectedPlan
    }

    private func resolvedRedactedPlanDiagnostic() -> String? {
        if let lastTierRedactedStructure {
            return lastTierRedactedStructure
        }
        if let summary = observedRPCTierResult?.redactedTierFieldSummary {
            return summary
        }
        if let domPlan = observedDOMDetectedPlan {
            return "dom_badge -> \(domPlan.rawValue)"
        }
        return nil
    }

    private func recordStaticNavItems(_ items: [String]) {
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !observedStaticNavItems.contains(trimmed), observedStaticNavItems.count < 16 {
                observedStaticNavItems.append(trimmed)
            }
        }
    }

    /// Pure JSON-key-only redactor stripping all string values, numbers, code, prompts, emails, cookies, and tokens.
    static func redactedJSONKeySkeleton(from rawBody: String, expandArrays: Bool = false) -> String? {
        var trimmed = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix(")]}'") {
            if let nl = trimmed.range(of: "\n") {
                trimmed = String(trimmed[nl.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                trimmed = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard let data = trimmed.data(using: .utf8),
              let jsonObject = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        let redacted = redactJSONValue(jsonObject, depth: 0, expandArrays: expandArrays)
        guard let out = try? JSONSerialization.data(withJSONObject: redacted, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: out, encoding: .utf8) else {
            return nil
        }
        return str
    }

    private static func redactJSONValue(_ object: Any, depth: Int, expandArrays: Bool = false) -> Any {
        let maxDepth = expandArrays ? 6 : 4
        if depth > maxDepth { return "<nested>" }
        if let dict = object as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                out[k] = redactJSONValue(v, depth: depth + 1, expandArrays: expandArrays)
            }
            return out
        }
        if let array = object as? [Any] {
            if expandArrays {
                return array.prefix(10).map { redactJSONValue($0, depth: depth + 1, expandArrays: true) }
            }
            guard let first = array.first else { return [] }
            return [redactJSONValue(first, depth: depth + 1, expandArrays: false)]
        }
        if let num = object as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return "<bool>" }
            if expandArrays {
                let d = num.doubleValue
                if d > 0.0 && d < 1.0 { return "<float:0..1>" }
                return floor(d) == d ? "<int>" : "<float>"
            }
            return "<number>"
        }
        if object is String { return "<string>" }
        if object is NSNull { return "<null>" }
        return "<value>"
    }

    private func buildNoQuotaRedactedDiagnostic() -> String {
        var sections: [String] = []
        if let lastCaptured = capturedPayloads.last {
            sections.append(AntigravityConnectRPCParser.redactedStructureSummary(from: Data(lastCaptured.utf8)))
        }
        if !observedRPCSkeletons.isEmpty {
            let rpcSummary = observedRPCSkeletons
                .map { "// \($0.endpoint)\n\($0.skeleton)" }
                .joined(separator: "\n")
            sections.append(rpcSummary)
        }
        if sections.isEmpty {
            return "<no quota JSON intercepted>"
        }
        return sections.joined(separator: "\n\n")
    }

    private func formattedEndpointSummary(prefix: String) -> String {
        let effectiveCachedTab = lastMatchedTabKeyword ?? activePreferredTabKeyword ?? "<none>"
        var parts = [
            "\(prefix) rules_version=\(activeRulesVersion) cached_tab=\(effectiveCachedTab) landing=\(redactedLandingURLDescription)"
        ]
        if let diag = lastDOMProbeDiag, !diag.isEmpty {
            parts.append("dom_probe=\(diag)")
        }
        if !observedStaticNavItems.isEmpty {
            parts.append("nav=[\(observedStaticNavItems.joined(separator: ", "))]")
        }
        if !observedEndpoints.isEmpty {
            parts.append("endpoints=[\(observedEndpoints.joined(separator: ", "))]")
        }
        return parts.joined(separator: " ")
    }

    private static func isUnauthenticatedJSONBody(_ body: String) -> Bool {
        let lower = body.lowercased()
        return lower.contains("\"unauthenticated\"")
            || lower.contains("\"authenticated\":false")
            || lower.contains("\"isauthenticated\":false")
            || (lower.contains("\"code\"") && lower.contains("401") && lower.contains("unauth"))
    }

    private func scanPageForQuotaAndNav(on webView: WKWebView) async -> String? {
        let script = Self.makeQuotaDOMAndSSRScanScript(rule: activeRule)
        guard let raw = try? await webView.evaluateJavaScript(script),
              let dict = raw as? [String: Any] else {
            return nil
        }
        if let navItems = dict["staticNavItems"] as? [String] {
            recordStaticNavItems(navItems)
        }
        if let planSnippets = dict["domPlanSnippets"] as? [String],
           let domPlan = SubscriptionTierDetector.detectFromDOMBadgeSnippets(planSnippets) {
            observedDOMDetectedPlan = observedDOMDetectedPlan ?? domPlan
        }
        if let ssrPayloads = dict["ssrPayloads"] as? [String] {
            for candidate in ssrPayloads {
                if observedRPCTierResult == nil,
                   let tierResult = SubscriptionTierDetector.detectFromJSON(data: Data(candidate.utf8), endpointHint: "ssr") {
                    observedRPCTierResult = tierResult
                }
                if case .parsed = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(candidate.utf8)) {
                    return candidate
                }
            }
        }
        if let domQuotaText = dict["domQuotaText"] as? String,
           !domQuotaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if observedDOMDetectedPlan == nil,
               let domPlan = SubscriptionTierDetector.detectFromDOMText(domQuotaText) {
                observedDOMDetectedPlan = domPlan
            }
            if case .parsed = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(domQuotaText.utf8)) {
                return domQuotaText
            }
        }
        return nil
    }

    private func scanPageForPlanBadgeIfNeeded() async {
        guard let webView = hiddenWebView else { return }
        if let host = webView.url?.host?.lowercased(),
           host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
            return
        }
        _ = await scanPageForQuotaAndNav(on: webView)
    }

    private func triggerSingleSettingsNavigation(on webView: WKWebView, currentURL: URL?) async {
        let script = Self.makeSettingsNavigationScript(
            rule: activeRule,
            preferredTabKeyword: activePreferredTabKeyword
        )
        guard let raw = try? await webView.evaluateJavaScript(script),
              let dict = raw as? [String: Any],
              let action = dict["action"] as? String else {
            return
        }
        if let diag = dict["diag"] as? String {
            lastDOMProbeDiag = diag
        }
        if let matchedKeyword = dict["matchedKeyword"] as? String, !matchedKeyword.isEmpty {
            recordStaticNavItems([matchedKeyword])
            if action == "clicked" || (action == "already_open" && lastMatchedTabKeyword == nil) {
                lastMatchedTabKeyword = matchedKeyword.lowercased()
            }
        }
        if let updatedURL = webView.url {
            lastLoadedURL = updatedURL
        }
        if action == "navigate_settings", allowLoopbackSettingsNavigationForTesting {
            let fallbackURL = resolvedSettingsFallbackURL(from: currentURL)
            activeNavigation = webView.load(URLRequest(url: fallbackURL))
        }
    }
}

extension AntigravityWebAdapterV1: WKScriptMessageHandler {
    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard pendingContinuation != nil,
              message.name == Self.messageHandlerName,
              let dict = message.body as? [String: Any] else {
            return
        }

        let kind = (dict["kind"] as? String) ?? "payload"
        let status = (dict["status"] as? NSNumber)?.intValue ?? 200
        let urlString = (dict["url"] as? String) ?? ""
        let redactedEndpoint = Self.redactedURLDescription(urlString)
        let generation = activeGeneration

        recordObservedEndpoint(redactedEndpoint, status: status)

        if Self.isExcludedSystemEndpoint(urlString) {
            return
        }

        if kind == "dom_quota" {
            if let body = dict["body"] as? String,
               !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if observedDOMDetectedPlan == nil {
                    observedDOMDetectedPlan = SubscriptionTierDetector.detectFromDOMText(body)
                }
                if case .parsed = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(body.utf8)) {
                    lastObservedHTTPStatus = 200
                    lastInterceptSummary = formattedEndpointSummary(prefix: "frame_dom_parsed(\(redactedEndpoint))")
                    completePendingLoad(with: .success(.quotaJSON(body)), generation: generation)
                }
            }
            return
        }

        if kind == "rpc_diagnostic" {
            if let body = dict["body"] as? String, !body.isEmpty, Self.isAntigravityRPCEndpoint(urlString) {
                recordObservedRPCSkeleton(endpoint: redactedEndpoint, body: body)
                inspectRPCBodyForSubscriptionTier(endpoint: redactedEndpoint, body: body)
            }
            return
        }

        guard kind == "payload", let body = dict["body"] as? String else {
            return
        }

        guard Self.matchesQuotaSignal(url: urlString, body: body, keywords: activeRule.rpcKeywords) else {
            if !body.isEmpty, Self.isAntigravityRPCEndpoint(urlString) {
                recordObservedRPCSkeleton(endpoint: redactedEndpoint, body: body)
                inspectRPCBodyForSubscriptionTier(endpoint: redactedEndpoint, body: body)
            }
            return
        }

        if status == 429 {
            lastObservedHTTPStatus = 429
            lastInterceptSummary = formattedEndpointSummary(prefix: "intercepted_429(\(redactedEndpoint))")
            completePendingLoad(with: .success(.rateLimited), generation: generation)
            return
        }

        if status == 401 || Self.isUnauthenticatedJSONBody(body) {
            lastObservedHTTPStatus = status == 401 ? 401 : status
            if !body.isEmpty {
                lastRedactedStructure = AntigravityConnectRPCParser.redactedStructureSummary(from: Data(body.utf8))
            }
            lastInterceptSummary = formattedEndpointSummary(prefix: "intercepted_401(\(redactedEndpoint))")
            completePendingLoad(with: .success(.authRequired("HTTP \(status) (\(redactedEndpoint))")), generation: generation)
            return
        }

        if !body.isEmpty {
            capturedPayloads.append(body)
            if Self.isAntigravityRPCEndpoint(urlString) {
                recordObservedRPCSkeleton(endpoint: redactedEndpoint, body: body)
                inspectRPCBodyForSubscriptionTier(endpoint: redactedEndpoint, body: body)
            }
        }

        if case .parsed = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(body.utf8)) {
            lastObservedHTTPStatus = status
            lastInterceptSummary = formattedEndpointSummary(prefix: "intercepted_parsed(\(redactedEndpoint), status=\(status))")
            completePendingLoad(with: .success(.quotaJSON(body)), generation: generation)
        } else {
            lastInterceptSummary = formattedEndpointSummary(prefix: "intercepted_other(\(redactedEndpoint), status=\(status))")
        }
    }
}

extension AntigravityWebAdapterV1: WKNavigationDelegate {
    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame {
            lastLoadedURL = navigationResponse.response.url
            if let http = navigationResponse.response as? HTTPURLResponse {
                lastObservedHTTPStatus = http.statusCode
                if http.statusCode == 429 {
                    let generation = activeGeneration
                    decisionHandler(.cancel)
                    lastInterceptSummary = formattedEndpointSummary(prefix: "http_429")
                    completePendingLoad(with: .success(.rateLimited), generation: generation)
                    return
                }
                if http.statusCode == 401 {
                    let generation = activeGeneration
                    decisionHandler(.cancel)
                    lastInterceptSummary = formattedEndpointSummary(prefix: "http_401")
                    completePendingLoad(with: .success(.authRequired("HTTP 401 (main frame)")), generation: generation)
                    return
                }
            }
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let navigation, cancelledNavigations.remove(ObjectIdentifier(navigation)) != nil {
            return
        }
        let generation = activeGeneration
        let currentURL = webView.url
        lastLoadedURL = currentURL

        if let host = currentURL?.host?.lowercased(),
           host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
            lastInterceptSummary = formattedEndpointSummary(prefix: "redirected_to_accounts")
            completePendingLoad(with: .success(.authRequired("Redirected to accounts.google.com")), generation: generation)
            return
        }

        if let validPayload = capturedPayloads.last(where: { payload in
            if case .parsed = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(payload.utf8)) {
                return true
            }
            return false
        }) {
            completePendingLoad(with: .success(.quotaJSON(validPayload)), generation: generation)
            return
        }

        postFinishTask?.cancel()
        postFinishTask = Task { @MainActor [weak self, weak webView] in
            guard let self, let webView,
                  self.activeGeneration == generation,
                  self.pendingContinuation != nil else { return }

            // Immediate DOM/SSR quota scan + static nav discovery
            if let scannedQuota = await self.scanPageForQuotaAndNav(on: webView) {
                guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }
                self.lastInterceptSummary = self.formattedEndpointSummary(prefix: "ssr_or_dom_parsed")
                self.completePendingLoad(with: .success(.quotaJSON(scannedQuota)), generation: generation)
                return
            }

            guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }
            if currentURL?.isFileURL == true || self.postFinishGraceSeconds <= 0 {
                self.completePendingLoad(with: .success(.noQuotaOnPage), generation: generation)
                return
            }

            // Poll in-place without reloading the SPA: as soon as Settings/Models mounts,
            // click Settings -> Models and return immediately the moment RPC or DOM quota appears.
            let pollStart = Date()
            let deadline = pollStart.addingTimeInterval(self.postFinishGraceSeconds)
            while Date() < deadline {
                guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }

                if let updatedURL = webView.url {
                    self.lastLoadedURL = updatedURL
                }
                if let validPayload = self.capturedPayloads.last(where: { payload in
                    if case .parsed = AntigravityConnectRPCParser.parseWebQuotaPayload(data: Data(payload.utf8)) {
                        return true
                    }
                    return false
                }) {
                    self.completePendingLoad(with: .success(.quotaJSON(validPayload)), generation: generation)
                    return
                }

                if self.shouldAttemptSettingsNavigation(for: webView.url ?? currentURL) {
                    await self.triggerSingleSettingsNavigation(on: webView, currentURL: webView.url ?? currentURL)
                    guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }
                }

                if let scannedQuota = await self.scanPageForQuotaAndNav(on: webView) {
                    guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }
                    self.lastInterceptSummary = self.formattedEndpointSummary(prefix: "ssr_or_dom_parsed_after_nav")
                    self.completePendingLoad(with: .success(.quotaJSON(scannedQuota)), generation: generation)
                    return
                }

                let sleepMs = Date().timeIntervalSince(pollStart) < 3.0 ? 250 : 600
                try? await Task.sleep(for: .milliseconds(sleepMs))
            }

            guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }
            self.completePendingLoad(with: .success(.noQuotaOnPage), generation: generation)
        }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let navigation, cancelledNavigations.remove(ObjectIdentifier(navigation)) != nil {
            return
        }
        completePendingLoad(with: .failure(error), generation: activeGeneration)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let navigation, cancelledNavigations.remove(ObjectIdentifier(navigation)) != nil {
            return
        }
        completePendingLoad(with: .failure(error), generation: activeGeneration)
    }
}

private final class WeakAntigravityMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: (any WKScriptMessageHandler)?

    init(delegate: any WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
