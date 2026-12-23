import Foundation
import WebKit
import GQuotaCore

@MainActor
protocol GeminiQuotaFetching {
    var lastRedactedStructure: String? { get }
    var lastGraphQLInterceptSummary: String? { get }
    func fetchSnapshot(
        previous: QuotaSnapshot,
        localTokens: LocalTokens,
        deviceName: String,
        now: Date,
        allowProbeWithoutCookies: Bool
    ) async -> GeminiWebAdapterV1.FetchOutcome
}

/// Reads official `gemini.google.com/usage` limits via an isolated off-screen `WKWebView`
/// sharing the user's local `GoogleSessionStore`, intercepting `GEMINI_WEB_GRAPHQL/executeQuery`
/// (`getUsageInfo` / `GXU_FIVE_HOURLY`) responses without reading chat history or PII.
@MainActor
public final class GeminiWebAdapterV1: NSObject, GeminiQuotaFetching {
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

    static let messageHandlerName = "gquotaUsage"
    static let usagePageURL = URL(string: "https://gemini.google.com/usage")!

    private static func jsonStringArrayLiteral(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(values),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    /// Injected at `atDocumentStart` to passively clone and inspect `fetch`/`XHR` responses
    /// matching rule-defined `rpcKeywords` (e.g. `GEMINI_WEB_GRAPHQL/executeQuery`, `getUsageInfo`,
    /// `GXU_FIVE_HOURLY`), strictly excluding Google background/telemetry/login-helper endpoints.
    static let networkHookScript: String = makeNetworkHookScript(rule: WebAdapterRules.builtInDefault.gemini)

    static func makeNetworkHookScript(rule: WebServiceAdapterRule) -> String {
        let rpcKeywordsJSON = jsonStringArrayLiteral(rule.rpcKeywords)
        return """
        (() => {
            if (window.__gquotaNetworkHookInstalled) { return; }
            window.__gquotaNetworkHookInstalled = true;

            const rpcKeywords = \(rpcKeywordsJSON);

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

        const postIntercepted = (url, status, body) => {
            try {
                const u = String(url || '');
                const strBody = typeof body === 'string' ? body : '';
                const numStatus = Number(status || 200);
                const isStaticAsset = /\\.(js|css|png|jpg|jpeg|svg|gif|webp|woff2?|ico)(\\?|$)/i.test(u);
                const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.gquotaUsage;
                if (!handler) { return; }

                if (isExcludedSystemEndpoint(u)) {
                    if (!isStaticAsset && u) {
                        handler.postMessage({ kind: 'endpoint', url: u, status: numStatus });
                    }
                    return;
                }

                if (window.__gquotaActiveFetchInFlight && u.indexOf('GEMINI_WEB_GRAPHQL/executeQuery') !== -1) {
                    if (u) {
                        handler.postMessage({ kind: 'endpoint', url: u, status: numStatus });
                    }
                    return;
                }

                const uLower = u.toLowerCase();
                const bodyLower = strBody.toLowerCase();
                let matchesUrl = u.indexOf('GEMINI_WEB_GRAPHQL/executeQuery') !== -1;
                let matchesBody = strBody.indexOf('getUsageInfo') !== -1 || strBody.indexOf('GXU_FIVE_HOURLY') !== -1;
                if (!matchesUrl && !matchesBody) {
                    for (let i = 0; i < rpcKeywords.length; i++) {
                        const kw = String(rpcKeywords[i] || '').toLowerCase();
                        if (!kw) continue;
                        if (uLower.indexOf(kw) !== -1) { matchesUrl = true; break; }
                        if (bodyLower.indexOf(kw) !== -1) { matchesBody = true; break; }
                    }
                }
                const isQuotaPayload = (matchesUrl || matchesBody) && (strBody.length > 0 || numStatus === 401 || numStatus === 429);
                if (isQuotaPayload) {
                    handler.postMessage({ kind: 'payload', url: u, status: numStatus, body: strBody });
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
            this.__gquotaUrl = typeof url === 'string' ? url : String(url || '');
            return origOpen.apply(this, [method, url, ...rest]);
        };
        XMLHttpRequest.prototype.send = function(...args) {
            this.addEventListener('load', function() {
                try {
                    const resUrl = this.responseURL || this.__gquotaUrl || '';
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
    })();
    """
    }

    static let usageExtractionScript: String = makeUsageExtractionScript(rule: WebAdapterRules.builtInDefault.gemini)

    static func makeUsageExtractionScript(rule: WebServiceAdapterRule) -> String {
        let anchorsJSON = jsonStringArrayLiteral(rule.domAnchors.map { $0.lowercased() })
        let rpcKeywordsJSON = jsonStringArrayLiteral(rule.rpcKeywords)
        return """
        (() => {
            const domAnchors = \(anchorsJSON);
            const rpcKeywords = \(rpcKeywordsJSON);
        const url = window.location.href || '';
        const title = document.title || '';
        const excludedSelector = [
            'nav',
            'aside',
            '[role="navigation"]',
            '[role="log"]',
            '[role="feed"]',
            'bard-sidenav',
            'side-nav',
            'chat-window',
            'conversation-container',
            'infinite-scroller',
            'user-query',
            'model-response',
            '[data-message-id]',
            '.sidebar',
            '.side-nav',
            '.chat-history',
            '.conversation',
            '[contenteditable="true"]',
            'textarea',
            'input'
        ].join(', ');

        const isExcluded = (el) => {
            if (!el || !el.closest) return false;
            return Boolean(el.closest(excludedSelector));
        };

        const extractCleanText = (el) => {
            if (!el) return '';
            const clone = el.cloneNode(true);
            clone.querySelectorAll(excludedSelector + ', script, style').forEach(node => node.remove());
            return (clone.innerText || clone.textContent || '').trim();
        };

        const usageSelectors = [
            '[data-usage]',
            '[data-quota]',
            '[data-testid*="usage" i]',
            '[data-testid*="quota" i]',
            '[aria-label*="limit" i]',
            '[aria-label*="quota" i]',
            '[aria-label*="usage" i]',
            '.usage-panel',
            '.quota-panel',
            '[class*="usage" i]',
            '[class*="quota" i]',
            '[role="dialog"]',
            'mat-dialog-container'
        ].join(', ');

        const usageContainers = Array.from(document.querySelectorAll(usageSelectors))
            .filter(el => !isExcluded(el));

        const usageNodes = Array.from(document.querySelectorAll('[data-usage], [data-quota], [aria-label*="limit" i], [aria-label*="quota" i], [aria-label*="usage" i]'))
            .filter(el => !isExcluded(el))
            .slice(0, 8)
            .map(el => el.outerHTML.slice(0, 1000));

        const stripXSSIPrefix = (raw) => {
            let s = String(raw || '').trim();
            if (s.startsWith(")]}'")) {
                const nl = s.indexOf('\\n');
                s = (nl !== -1 ? s.slice(nl + 1) : s.slice(4)).trim();
            }
            return s;
        };

        const containsQuotaData = (node, depth = 0) => {
            if (!node || typeof node !== 'object' || depth > 6) return false;
            if (Array.isArray(node)) {
                return node.some(item => containsQuotaData(item, depth + 1));
            }
            if (node.getUsageInfo || node.percentageUsed !== undefined
                || node.fiveHourRemainingRatio !== undefined
                || node.fiveHourRemainingPercent !== undefined
                || node.fiveHourUsedPercent !== undefined) {
                return true;
            }
            if (Array.isArray(node.pools) && node.pools.length > 0) {
                return true;
            }
            for (const key of Object.keys(node)) {
                const val = node[key];
                if (typeof val === 'string') {
                    const upper = val.toUpperCase();
                    if (upper === 'GXU_FIVE_HOURLY' || upper === 'GXU_WEEKLY') return true;
                } else if (containsQuotaData(val, depth + 1)) {
                    return true;
                }
            }
            return false;
        };

        const isQueryDefinitionObject = (node, depth = 0) => {
            if (!node || typeof node !== 'object' || depth > 5) return false;
            if (containsQuotaData(node, 0)) return false;
            let sawExpected = false;
            let sawQuerySignature = false;
            const walk = (curr, d) => {
                if (!curr || typeof curr !== 'object' || d > 5) return;
                if (Array.isArray(curr)) {
                    for (const item of curr) {
                        walk(item, d + 1);
                    }
                    return;
                }
                if (Object.prototype.hasOwnProperty.call(curr, 'expected')) {
                    sawExpected = true;
                }
                if (typeof curr.querySignature === 'string') {
                    sawQuerySignature = true;
                }
                for (const key of Object.keys(curr)) {
                    walk(curr[key], d + 1);
                }
            };
            walk(node, depth);
            return sawExpected && sawQuerySignature;
        };

        const extractMinimalUsageSubtree = (node, depth = 0) => {
            if (!node || typeof node !== 'object' || depth > 10) return null;
            if (Array.isArray(node)) {
                for (const item of node) {
                    const found = extractMinimalUsageSubtree(item, depth + 1);
                    if (found) return found;
                }
                return null;
            }
            if (node.getUsageInfo && typeof node.getUsageInfo === 'object' && Array.isArray(node.getUsageInfo.pools)) {
                return { data: { viewer: { rpcs: { getUsageInfo: { pools: node.getUsageInfo.pools } } } } };
            }
            if (Array.isArray(node.pools)) {
                const hasGxu = node.pools.some(p => p && typeof p === 'object' && (
                    String(p.budgetPoolType || p.poolType || p.type || '').toUpperCase().indexOf('GXU_') !== -1
                    || String(p.budgetPoolType || p.poolType || p.type || '').toUpperCase().indexOf('FIVE_HOUR') !== -1
                ));
                if (hasGxu) {
                    return { data: { viewer: { rpcs: { getUsageInfo: { pools: node.pools } } } } };
                }
            }
            for (const key of Object.keys(node)) {
                const lowerKey = key.toLowerCase();
                if (lowerKey === 'email' || lowerKey === 'cookie' || lowerKey === 'cookies'
                    || lowerKey === 'token' || lowerKey === 'accesstoken'
                    || lowerKey === 'prompts' || lowerKey === 'conversations' || lowerKey === 'messages') {
                    continue;
                }
                const found = extractMinimalUsageSubtree(node[key], depth + 1);
                if (found) return found;
            }
            return null;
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

        const extractSSRQuotaPayloads = () => {
            const results = [];
            const scripts = Array.from(document.querySelectorAll('script')).filter(el => !isExcluded(el));
            for (const el of scripts) {
                const raw = stripXSSIPrefix(el.textContent || '');
                if (!raw) continue;
                if (raw.indexOf('getUsageInfo') === -1 && raw.indexOf('GXU_FIVE_HOURLY') === -1) {
                    continue;
                }
                if (raw.startsWith('{') || raw.startsWith('[')) {
                    try {
                        const parsed = JSON.parse(raw);
                        if (isQueryDefinitionObject(parsed)) continue;
                        const sub = extractMinimalUsageSubtree(parsed);
                        if (sub) {
                            results.push(JSON.stringify(sub));
                            if (results.length >= 2) break;
                            continue;
                        }
                    } catch (_) {}
                }
                const variants = [raw];
                if (raw.indexOf('\\\\"getUsageInfo\\\\"') !== -1 || raw.indexOf('\\\\"GXU_FIVE_HOURLY\\\\"') !== -1) {
                    variants.push(raw.replace(/\\\\"/g, '"').replace(/\\\\\\\\/g, '\\\\'));
                }
                for (const src of variants) {
                    const keywords = ['getUsageInfo', 'GXU_FIVE_HOURLY'];
                    let matched = false;
                    for (const kw of keywords) {
                        const hit = src.indexOf(kw);
                        if (hit === -1) continue;
                        let attempts = 0;
                        for (let i = hit - 1; i >= 0 && attempts < 20; i--) {
                            if (src[i] !== '{') continue;
                            attempts++;
                            const slice = sliceBalancedJSON(src, i);
                            if (!slice || slice.indexOf(kw) === -1) continue;
                            try {
                                const parsed = JSON.parse(slice);
                                if (isQueryDefinitionObject(parsed)) continue;
                                const sub = extractMinimalUsageSubtree(parsed);
                                if (sub) {
                                    results.push(JSON.stringify(sub));
                                    matched = true;
                                    break;
                                }
                            } catch (_) {}
                        }
                        if (matched) break;
                    }
                    if (matched) break;
                }
                if (results.length >= 2) break;
            }
            return results;
        };

        const hasRuleAnchor = (text) => {
            const lower = String(text || '').toLowerCase();
            for (let i = 0; i < domAnchors.length; i++) {
                if (domAnchors[i] && lower.indexOf(domAnchors[i]) !== -1) return true;
            }
            for (let i = 0; i < rpcKeywords.length; i++) {
                const kw = String(rpcKeywords[i] || '').toLowerCase();
                if (kw && lower.indexOf(kw) !== -1) return true;
            }
            return false;
        };

        const jsonNodes = Array.from(document.querySelectorAll('script[type="application/json"]'))
            .filter(el => !isExcluded(el))
            .filter(el => {
                const txt = el.textContent || '';
                return /fiveHour|weekly|usageLimits|quota|getUsageInfo|GXU_FIVE_HOURLY/i.test(txt) || hasRuleAnchor(txt);
            })
            .filter(el => {
                const raw = stripXSSIPrefix(el.textContent || '');
                if (raw.startsWith('{') || raw.startsWith('[')) {
                    try {
                        const parsed = JSON.parse(raw);
                        if (isQueryDefinitionObject(parsed)) return false;
                    } catch (_) {}
                }
                return true;
            })
            .slice(0, 4)
            .map(el => el.outerHTML.slice(0, 1500));

        const ssrPayloads = extractSSRQuotaPayloads();

        const scopedText = usageContainers
            .slice(0, 8)
            .map(extractCleanText)
            .filter(Boolean)
            .join('\\n')
            .slice(0, 4000);

        const hasChatContainers = Boolean(document.querySelector('main, [role="main"], bard-sidenav, chat-window, user-query, model-response, [data-message-id]'));
        const isAuthOrErrorPage = /accounts\\.google\\.com|servicelogin/i.test(url)
            || /sign in - google accounts|too many requests|429/i.test(title)
            || Boolean(document.querySelector('form[action*="signin"], input[type="password"]'));

        let fallbackText = '';
        if (!scopedText && (!hasChatContainers || isAuthOrErrorPage) && document.body) {
            fallbackText = extractCleanText(document.body).slice(0, 2000);
        }

        return [url, title, ...ssrPayloads, ...usageNodes, ...jsonNodes, scopedText || fallbackText]
            .filter(Boolean)
            .join('\\n');
    })();
    """
    }

    /// Extracts short, sanitized plan/tier badge snippets from header, account, and quota containers,
    /// strictly excluding chat messages, sidebars, editors, and email addresses.
    static let planBadgeExtractionScript = """
    (() => {
        const excludedSelector = [
            'nav',
            'aside',
            '[role="navigation"]',
            '[role="log"]',
            '[role="feed"]',
            'bard-sidenav',
            'side-nav',
            'chat-window',
            'conversation-container',
            'infinite-scroller',
            'user-query',
            'model-response',
            '[data-message-id]',
            '.sidebar',
            '.side-nav',
            '.chat-history',
            '.conversation',
            '[contenteditable="true"]',
            'textarea',
            'input',
            'pre',
            'code',
            '.monaco-editor',
            '.cm-editor'
        ].join(', ');

        const isExcluded = (el) => {
            if (!el || !el.closest) return false;
            return Boolean(el.closest(excludedSelector));
        };

        const planSelectors = [
            'header',
            '[role="banner"]',
            '[data-plan]',
            '[data-tier]',
            '[data-usage]',
            '[data-quota]',
            '[class*="plan" i]',
            '[class*="tier" i]',
            '[class*="subscription" i]',
            '[class*="badge" i]',
            '[class*="usage" i]',
            '[class*="quota" i]',
            '[role="dialog"]',
            'mat-dialog-container'
        ].join(', ');

        const snippets = [];
        const containers = Array.from(document.querySelectorAll(planSelectors))
            .filter(el => !isExcluded(el))
            .slice(0, 24);

        for (const el of containers) {
            const clone = el.cloneNode(true);
            clone.querySelectorAll(excludedSelector + ', script, style').forEach(n => n.remove());
            const txt = (clone.innerText || clone.textContent || '').trim();
            if (!txt) continue;
            const parts = txt.split(/[\\n\\r|·•]+/);
            for (const part of parts) {
                const clean = part.replace(/\\s+/g, ' ').trim();
                if (!clean || clean.length > 80) continue;
                if (/[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}/i.test(clean)) continue;
                if (/(ultra|pro|free|免費|免费)/i.test(clean) && snippets.indexOf(clean) === -1) {
                    snippets.push(clean);
                    if (snippets.length >= 24) break;
                }
            }
            if (snippets.length >= 24) break;
        }
        return snippets;
    })();
    """

    /// Single-shot same-origin `GET /_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery`
    /// fallback reading `querySignature` & `variables` from preloaded `expected` JSON scripts.
    static let activeExecuteQueryScript = """
    const stripXSSIPrefix = (raw) => {
        let s = String(raw || '').trim();
        if (s.startsWith(")]}'")) {
            const nl = s.indexOf('\\n');
            s = (nl !== -1 ? s.slice(nl + 1) : s.slice(4)).trim();
        }
        return s;
    };

    const parseVariables = (rawVars) => {
        if (!rawVars) return null;
        if (typeof rawVars === 'object' && !Array.isArray(rawVars)) return rawVars;
        if (typeof rawVars === 'string') {
            try {
                const parsed = JSON.parse(rawVars);
                if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) return parsed;
            } catch (_) {}
        }
        return null;
    };

    const findBestQueryParams = () => {
        let best = null;
        let bestScore = -1;
        const scripts = Array.from(document.querySelectorAll('script[type="application/json"]'));

        const scoreNode = (node, rawTextLower) => {
            let textLower = rawTextLower;
            try { textLower = JSON.stringify(node).toLowerCase(); } catch (_) {}
            let score = 0;
            if (textLower.indexOf('includeusagelimits') !== -1) score += 100;
            if (textLower.indexOf('gemini_usage_settings_upgrade_banner') !== -1) score += 80;
            if (textLower.indexOf('usagepagequery') !== -1) score += 60;
            if (textLower.indexOf('getusageinfo') !== -1) score += 50;
            if (Object.prototype.hasOwnProperty.call(node, 'expected')) score += 10;
            return score;
        };

        const walk = (node, rawTextLower, inheritedVars, depth) => {
            if (!node || typeof node !== 'object' || depth > 8) return;
            if (Array.isArray(node)) {
                for (const item of node) walk(item, rawTextLower, inheritedVars, depth + 1);
                return;
            }
            const ownVars = parseVariables(node.variables) || inheritedVars;
            if (typeof node.querySignature === 'string' && node.querySignature.length > 0) {
                const sc = scoreNode(node, rawTextLower);
                if (sc >= 50 && sc > bestScore) {
                    bestScore = sc;
                    best = {
                        querySignature: node.querySignature,
                        variables: ownVars || { includeUsageLimits: true }
                    };
                }
            }
            for (const key of Object.keys(node)) {
                walk(node[key], rawTextLower, ownVars, depth + 1);
            }
        };

        for (const el of scripts) {
            const raw = stripXSSIPrefix(el.textContent || '');
            if (!raw || raw.indexOf('querySignature') === -1) continue;
            if (raw.indexOf('expected') === -1 && raw.indexOf('includeUsageLimits') === -1 && raw.indexOf('GEMINI_USAGE_SETTINGS_UPGRADE_BANNER') === -1) {
                continue;
            }
            try {
                const parsed = JSON.parse(raw);
                walk(parsed, raw.toLowerCase(), null, 0);
            } catch (_) {}
        }

        if (best) {
            return {
                querySignature: best.querySignature,
                variables: best.variables,
                source: 'expected'
            };
        }
        return {
            querySignature: 'UsagePageQuery',
            variables: { includeUsageLimits: true },
            source: 'fallback'
        };
    };

    const params = findBestQueryParams();
    const endpointUrl = new URL('/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery', window.location.origin);
    endpointUrl.searchParams.set('querySignature', params.querySignature);
    endpointUrl.searchParams.set('variables', JSON.stringify(params.variables || { includeUsageLimits: true }));

    window.__gquotaActiveFetchInFlight = true;
    try {
        const response = await fetch(endpointUrl.toString(), {
            method: 'GET',
            credentials: 'include',
            headers: { 'Accept': 'application/json, text/plain, */*' }
        });
        const body = await response.text();
        return {
            status: Number(response.status || 200),
            url: response.url || endpointUrl.toString(),
            body: typeof body === 'string' ? body : '',
            source: params.source
        };
    } finally {
        window.__gquotaActiveFetchInFlight = false;
    }
    """

    private let sessionStore: GoogleSessionStore
    private let rulesService: WebAdapterRulesService
    private let postFinishGraceSeconds: TimeInterval
    private let activeFallbackWaitSeconds: TimeInterval
    private let allowLoopbackFallbackForTesting: Bool
    private var hiddenWebView: WKWebView?
    private var installedRulesVersion: String?
    private var activeRule: WebServiceAdapterRule = WebAdapterRules.builtInDefault.gemini
    private var activeRulesVersion: String = WebAdapterRules.builtInDefault.versionLabel
    private var pendingContinuation: CheckedContinuation<Result<String, Error>, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var postFinishTask: Task<Void, Never>?
    private var activeGeneration: UInt64 = 0
    private var activeNavigation: WKNavigation?
    private var cancelledNavigations: Set<ObjectIdentifier> = []
    private var capturedGraphQLPayloads: [String] = []
    private var observedEndpoints: [String] = []
    private var lastObservedHTTPStatus: Int?
    private var lastLoadedURL: URL?
    private var didRedirectToAccounts: Bool = false
    private var didReceiveAuthErrorFromGraphQL: Bool = false
    private var didInterceptExecuteQuery: Bool = false
    private var didAttemptActiveExecuteQuery: Bool = false

    public private(set) var lastRedactedStructure: String?
    public private(set) var lastGraphQLInterceptSummary: String?

    public convenience init(
        sessionStore: GoogleSessionStore,
        rulesService: WebAdapterRulesService = .shared,
        postFinishGraceSeconds: TimeInterval = 6.0
    ) {
        self.init(
            sessionStore: sessionStore,
            rulesService: rulesService,
            postFinishGraceSeconds: postFinishGraceSeconds,
            activeFallbackWaitSeconds: 2.5,
            allowLoopbackFallbackForTesting: false
        )
    }

    init(
        sessionStore: GoogleSessionStore,
        rulesService: WebAdapterRulesService = .shared,
        postFinishGraceSeconds: TimeInterval = 6.0,
        activeFallbackWaitSeconds: TimeInterval = 2.5,
        allowLoopbackFallbackForTesting: Bool = false
    ) {
        self.sessionStore = sessionStore
        self.rulesService = rulesService
        self.postFinishGraceSeconds = postFinishGraceSeconds
        self.activeFallbackWaitSeconds = activeFallbackWaitSeconds
        self.allowLoopbackFallbackForTesting = allowLoopbackFallbackForTesting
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
                lastGraphQLInterceptSummary = "not_signed_in rules_version=\(rulesService.status.version)"
                return FetchOutcome(
                    snapshot: QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: deviceName).withLocalTokens(localTokens),
                    redactedDiagnostic: nil,
                    errorDetail: nil,
                    hitRateLimit: false,
                    requiresAuth: true
                )
            }
        }

        let candidates = rulesService.prioritizedCandidateURLs(for: .gemini)
        let effectiveCandidates = candidates.isEmpty ? [Self.usagePageURL] : Array(candidates.prefix(3))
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
            url: Self.usagePageURL,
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
        let loadResult = await loadUsagePageText(url: url)
        switch loadResult {
        case .failure(let error):
            let nsErr = error as NSError
            let detail = "WebKit \(nsErr.domain) (\(nsErr.code))"
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "load_failed(\(nsErr.code))")
            return FetchOutcome(
                snapshot: QuotaSnapshot.parseError(service: .gemini, localTokens: localTokens, now: now, device: deviceName),
                redactedDiagnostic: lastRedactedStructure,
                errorDetail: detail,
                hitRateLimit: false,
                requiresAuth: false
            )

        case .success(let rawPayload):
            if !rawPayload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || lastRedactedStructure == nil {
                lastRedactedStructure = GeminiQuotaParser.redactedStructureSummary(from: rawPayload)
            }
            let parsed = GeminiQuotaParser.parse(payload: rawPayload, now: now)
            switch parsed {
            case .parsed(let fiveHour, let weekly):
                let detectedPlan = await detectPlanAfterPageLoad(rawPayload: rawPayload)
                let snap = QuotaSnapshot(
                    service: .gemini,
                    fiveHour: fiveHour,
                    weekly: weekly,
                    trendPoints: previous.trendPoints,
                    localTokens: localTokens,
                    dataSource: .accountSession,
                    syncedAt: now,
                    sourceDevice: deviceName
                )
                rulesService.recordSuccessfulRoute(for: .gemini, url: lastLoadedURL ?? url, tabKeyword: nil, now: now)
                return FetchOutcome(
                    snapshot: snap,
                    redactedDiagnostic: lastRedactedStructure,
                    errorDetail: nil,
                    hitRateLimit: false,
                    requiresAuth: false,
                    detectedPlan: detectedPlan,
                    redactedPlanDiagnostic: detectedPlan.map { "gemini_dom_badge -> \($0.rawValue)" }
                )

            case .authRequired:
                let shouldTreatAsAuthRequired = didRedirectToAccounts
                    || didReceiveAuthErrorFromGraphQL
                    || lastLoadedURL?.isFileURL == true
                if shouldTreatAsAuthRequired {
                    if lastGraphQLInterceptSummary == nil || lastGraphQLInterceptSummary == "loading" {
                        lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "auth_required")
                    }
                    return FetchOutcome(
                        snapshot: QuotaSnapshot.unauthenticated(service: .gemini, now: now, device: deviceName).withLocalTokens(localTokens),
                        redactedDiagnostic: lastRedactedStructure,
                        errorDetail: nil,
                        hitRateLimit: false,
                        requiresAuth: true
                    )
                }
                let detectedPlan = await detectPlanAfterPageLoad(rawPayload: rawPayload)
                let httpNote = lastObservedHTTPStatus.flatMap { $0 != 200 ? "HTTP \($0)" : nil }
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "no_quota_on_gemini")
                return FetchOutcome(
                    snapshot: QuotaSnapshot.parseError(service: .gemini, localTokens: localTokens, now: now, device: deviceName),
                    redactedDiagnostic: lastRedactedStructure,
                    errorDetail: httpNote ?? "Unsupported Gemini usage structure",
                    hitRateLimit: false,
                    requiresAuth: false,
                    detectedPlan: detectedPlan,
                    redactedPlanDiagnostic: detectedPlan.map { "gemini_dom_badge -> \($0.rawValue)" }
                )

            case .rateLimited:
                if lastGraphQLInterceptSummary == nil || lastGraphQLInterceptSummary == "loading" {
                    lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "http_429")
                }
                let degraded = previous.dataSource.isHealthy
                    ? previous.withDataSource(.stale).withLocalTokens(localTokens)
                    : QuotaSnapshot.parseError(service: .gemini, localTokens: localTokens, now: now, device: deviceName)
                return FetchOutcome(
                    snapshot: degraded,
                    redactedDiagnostic: lastRedactedStructure,
                    errorDetail: "HTTP 429",
                    hitRateLimit: true,
                    requiresAuth: false
                )

            case .parseError(let reason):
                let detectedPlan = await detectPlanAfterPageLoad(rawPayload: rawPayload)
                let httpNote = lastObservedHTTPStatus.flatMap { $0 != 200 ? "HTTP \($0)" : nil }
                if lastGraphQLInterceptSummary == nil || lastGraphQLInterceptSummary == "loading" {
                    lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "parse_error")
                }
                return FetchOutcome(
                    snapshot: QuotaSnapshot.parseError(service: .gemini, localTokens: localTokens, now: now, device: deviceName),
                    redactedDiagnostic: lastRedactedStructure,
                    errorDetail: httpNote ?? reason,
                    hitRateLimit: false,
                    requiresAuth: false,
                    detectedPlan: detectedPlan,
                    redactedPlanDiagnostic: detectedPlan.map { "gemini_dom_badge -> \($0.rawValue)" }
                )
            }
        }
    }

    private func detectPlanAfterPageLoad(rawPayload: String) async -> SubscriptionPlanPreset? {
        if let jsonDetected = SubscriptionTierDetector.detectFromJSON(data: Data(rawPayload.utf8), endpointHint: "gemini_graphql")?.plan {
            return jsonDetected
        }
        guard let webView = hiddenWebView else {
            return SubscriptionTierDetector.detectFromDOMText(rawPayload)
        }
        if let host = webView.url?.host?.lowercased(),
           host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
            return nil
        }
        if let rawSnippets = try? await webView.evaluateJavaScript(Self.planBadgeExtractionScript) as? [String],
           let domPlan = SubscriptionTierDetector.detectFromDOMBadgeSnippets(rawSnippets) {
            return domPlan
        }
        return nil
    }

    func loadUsagePageText(url: URL) async -> Result<String, Error> {
        activeRule = rulesService.currentRules.gemini
        activeRulesVersion = rulesService.status.version

        let webView = ensureHiddenWebView()

        cancelPendingLoad(with: CancellationError())
        capturedGraphQLPayloads.removeAll()
        observedEndpoints.removeAll()
        lastObservedHTTPStatus = nil
        lastLoadedURL = nil
        lastRedactedStructure = nil
        didRedirectToAccounts = false
        didReceiveAuthErrorFromGraphQL = false
        didInterceptExecuteQuery = false
        didAttemptActiveExecuteQuery = false
        lastGraphQLInterceptSummary = "loading"

        let generation = activeGeneration &+ 1
        activeGeneration = generation

        return await withCheckedContinuation { continuation in
            self.pendingContinuation = continuation
            self.timeoutTask?.cancel()
            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(18))
                guard let self, self.activeGeneration == generation else { return }
                self.cancelPendingLoad(with: NSError(domain: "GQuota.GeminiAdapter", code: NSURLErrorTimedOut))
            }
            self.activeNavigation = webView.load(URLRequest(url: url))
        }
    }

    private func ensureHiddenWebView() -> WKWebView {
        if let existing = hiddenWebView, installedRulesVersion == activeRulesVersion {
            return existing
        }
        if let existing = hiddenWebView {
            existing.stopLoading()
            existing.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
            hiddenWebView = nil
        }
        let config = sessionStore.makeWebViewConfiguration()
        let hookScript = WKUserScript(
            source: Self.makeNetworkHookScript(rule: activeRule),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(hookScript)
        config.userContentController.add(WeakScriptMessageHandler(delegate: self), name: Self.messageHandlerName)

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
        webView.customUserAgent = GoogleSessionStore.safariUserAgent
        webView.navigationDelegate = self
        installedRulesVersion = activeRulesVersion
        hiddenWebView = webView
        return webView
    }

    private func completePendingLoad(with result: Result<String, Error>, generation: UInt64) {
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

    static func matchesQuotaURLOrKeywords(url: String, body: String, keywords: [String] = WebAdapterRules.builtInDefault.gemini.rpcKeywords) -> Bool {
        if url.contains("GEMINI_WEB_GRAPHQL/executeQuery") {
            return true
        }
        if body.contains("getUsageInfo") || body.contains("GXU_FIVE_HOURLY") {
            return true
        }
        let uLower = url.lowercased()
        let bodyLower = body.lowercased()
        return keywords.contains { kw in
            let lower = kw.lowercased()
            return !lower.isEmpty && (uLower.contains(lower) || bodyLower.contains(lower))
        }
    }

    private func shouldAllowActiveExecuteQueryFallback(for url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        if host == "gemini.google.com" {
            return true
        }
        if allowLoopbackFallbackForTesting && (host == "127.0.0.1" || host == "localhost") {
            return true
        }
        return false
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

    private func formattedEndpointSummary(prefix: String) -> String {
        let landing = redactedLandingURLDescription
        if observedEndpoints.isEmpty {
            return "\(prefix) rules_version=\(activeRulesVersion) landing=\(landing)"
        }
        return "\(prefix) rules_version=\(activeRulesVersion) landing=\(landing) endpoints=[\(observedEndpoints.joined(separator: ", "))]"
    }

    private func performSingleActiveExecuteQuery(
        on webView: WKWebView,
        fallbackDomText: String?,
        fallbackError: Error?,
        generation: UInt64
    ) async {
        guard activeGeneration == generation, pendingContinuation != nil, !didAttemptActiveExecuteQuery else {
            return
        }
        didAttemptActiveExecuteQuery = true

        do {
            let rawResult = try await webView.callAsyncJavaScript(
                Self.activeExecuteQueryScript,
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
            guard activeGeneration == generation, pendingContinuation != nil else { return }

            guard let dict = rawResult as? [String: Any] else {
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_invalid_result")
                if let fallbackDomText {
                    completePendingLoad(with: .success(fallbackDomText), generation: generation)
                } else {
                    completePendingLoad(with: .failure(fallbackError ?? NSError(domain: "GQuota.GeminiAdapter", code: -3)), generation: generation)
                }
                return
            }

            let status = (dict["status"] as? NSNumber)?.intValue ?? 200
            let urlString = (dict["url"] as? String) ?? ""
            let body = (dict["body"] as? String) ?? ""
            let source = (dict["source"] as? String) ?? "fallback"
            let redactedEndpoint = Self.redactedURLDescription(urlString)

            recordObservedEndpoint(redactedEndpoint, status: status)
            lastObservedHTTPStatus = status

            if status == 401 {
                didReceiveAuthErrorFromGraphQL = true
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_401(http=401, source=\(source))")
                completePendingLoad(with: .success(#"{"authenticated":false}"#), generation: generation)
                return
            }

            if status == 429 {
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_429(http=429, source=\(source))")
                completePendingLoad(with: .success("HTTP 429 Too Many Requests"), generation: generation)
                return
            }

            switch GeminiQuotaParser.parse(payload: body) {
            case .parsed:
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_parsed(http=\(status), source=\(source))")
                completePendingLoad(with: .success(body), generation: generation)
            case .authRequired:
                didReceiveAuthErrorFromGraphQL = true
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_auth_required(http=\(status), source=\(source))")
                completePendingLoad(with: .success(body), generation: generation)
            case .rateLimited:
                lastObservedHTTPStatus = 429
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_rate_limited(http=\(status), source=\(source))")
                completePendingLoad(with: .success(body), generation: generation)
            case .parseError:
                // Keep isSignedIn = true; store redacted JSON key skeleton + HTTP status + landing URL.
                lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_unparsed(http=\(status), source=\(source))")
                if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    lastRedactedStructure = "<empty executeQuery response http=\(status)>"
                    completePendingLoad(with: .success(""), generation: generation)
                } else {
                    lastRedactedStructure = GeminiQuotaParser.redactedStructureSummary(from: body)
                    completePendingLoad(with: .success(body), generation: generation)
                }
            }
        } catch {
            guard activeGeneration == generation, pendingContinuation != nil else { return }
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "active_executeQuery_error")
            if let fallbackDomText {
                completePendingLoad(with: .success(fallbackDomText), generation: generation)
            } else {
                completePendingLoad(with: .failure(error), generation: generation)
            }
        }
    }
}

extension GeminiWebAdapterV1: WKScriptMessageHandler {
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

        guard kind == "payload", let body = dict["body"] as? String else {
            return
        }

        guard Self.matchesQuotaURLOrKeywords(url: urlString, body: body, keywords: activeRule.rpcKeywords) else {
            return
        }

        if urlString.contains("GEMINI_WEB_GRAPHQL/executeQuery") {
            didInterceptExecuteQuery = true
        }

        if status != 401 && status != 429 && GeminiQuotaParser.isPreloadedQueryDefinitionJSON(body) {
            return
        }

        if status == 429 {
            lastObservedHTTPStatus = 429
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "intercepted_429(\(redactedEndpoint))")
            completePendingLoad(with: .success("HTTP 429 Too Many Requests"), generation: generation)
            return
        }

        if status == 401 {
            lastObservedHTTPStatus = 401
            didReceiveAuthErrorFromGraphQL = true
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "intercepted_401(\(redactedEndpoint))")
            completePendingLoad(with: .success(#"{"authenticated":false}"#), generation: generation)
            return
        }

        if !body.isEmpty {
            capturedGraphQLPayloads.append(body)
        }
        let parsed = GeminiQuotaParser.parse(payload: body)
        switch parsed {
        case .parsed:
            lastObservedHTTPStatus = status
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "intercepted_parsed(\(redactedEndpoint), status=\(status))")
            completePendingLoad(with: .success(body), generation: generation)
        case .rateLimited:
            lastObservedHTTPStatus = 429
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "intercepted_rate_limited(\(redactedEndpoint))")
            completePendingLoad(with: .success(body), generation: generation)
        case .authRequired:
            didReceiveAuthErrorFromGraphQL = true
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "intercepted_auth_required(\(redactedEndpoint))")
            completePendingLoad(with: .success(body), generation: generation)
        case .parseError:
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "intercepted_other(\(redactedEndpoint), status=\(status))")
        }
    }
}

extension GeminiWebAdapterV1: WKNavigationDelegate {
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
                    lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "http_429")
                    completePendingLoad(with: .success("HTTP 429 Too Many Requests"), generation: generation)
                    return
                }
                if http.statusCode == 401 {
                    let generation = activeGeneration
                    didReceiveAuthErrorFromGraphQL = true
                    decisionHandler(.cancel)
                    lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "http_401")
                    completePendingLoad(with: .success(#"{"authenticated":false}"#), generation: generation)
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
            didRedirectToAccounts = true
            lastGraphQLInterceptSummary = formattedEndpointSummary(prefix: "redirected_to_accounts")
            completePendingLoad(with: .success(currentURL?.absoluteString ?? "https://accounts.google.com/ServiceLogin"), generation: generation)
            return
        }

        // Layer 1: If a passively intercepted GraphQL response already satisfied the parser, finish immediately.
        if let validIntercept = capturedGraphQLPayloads.last(where: { payload in
            switch GeminiQuotaParser.parse(payload: payload) {
            case .parsed, .rateLimited:
                return true
            case .authRequired:
                didReceiveAuthErrorFromGraphQL = true
                return true
            case .parseError:
                return false
            }
        }) {
            completePendingLoad(with: .success(validIntercept), generation: generation)
            return
        }

        // Layer 2: DOM + SSR <script> extraction (excluding preloaded query definitions)
        webView.evaluateJavaScript(Self.makeUsageExtractionScript(rule: activeRule)) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self,
                      self.activeGeneration == generation,
                      self.pendingContinuation != nil else { return }

                let domText = result as? String
                if let domText {
                    switch GeminiQuotaParser.parse(payload: domText) {
                    case .parsed:
                        self.lastGraphQLInterceptSummary = self.formattedEndpointSummary(prefix: "ssr_or_dom_parsed")
                        self.completePendingLoad(with: .success(domText), generation: generation)
                        return
                    case .rateLimited:
                        self.lastGraphQLInterceptSummary = self.formattedEndpointSummary(prefix: "ssr_or_dom_rate_limited")
                        self.completePendingLoad(with: .success(domText), generation: generation)
                        return
                    case .authRequired:
                        if currentURL?.isFileURL == true || self.didRedirectToAccounts || self.didReceiveAuthErrorFromGraphQL {
                            self.lastGraphQLInterceptSummary = self.formattedEndpointSummary(prefix: "dom_auth_required")
                            self.completePendingLoad(with: .success(domText), generation: generation)
                            return
                        }
                    case .parseError:
                        break
                    }
                }

                // Local file URLs (unit tests) or zero grace period complete immediately
                if currentURL?.isFileURL == true || self.postFinishGraceSeconds <= 0 {
                    if let domText {
                        self.lastGraphQLInterceptSummary = self.formattedEndpointSummary(prefix: "dom_no_grace")
                        self.completePendingLoad(with: .success(domText), generation: generation)
                    } else {
                        self.completePendingLoad(with: .failure(error ?? NSError(domain: "GQuota.GeminiAdapter", code: -2)), generation: generation)
                    }
                    return
                }

                // Layer 3: Wait up to 2.5s for passive GraphQL intercept, then trigger single same-origin executeQuery fallback
                self.postFinishTask?.cancel()
                self.postFinishTask = Task { [weak self] in
                    guard let self else { return }
                    let passiveWait = min(self.activeFallbackWaitSeconds, self.postFinishGraceSeconds)
                    if passiveWait > 0 {
                        try? await Task.sleep(for: .seconds(passiveWait))
                    }
                    guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }

                    if !self.didInterceptExecuteQuery && self.shouldAllowActiveExecuteQueryFallback(for: currentURL) {
                        await self.performSingleActiveExecuteQuery(
                            on: webView,
                            fallbackDomText: domText,
                            fallbackError: error,
                            generation: generation
                        )
                        return
                    }

                    let remainingGrace = max(0, self.postFinishGraceSeconds - passiveWait)
                    if remainingGrace > 0 {
                        try? await Task.sleep(for: .seconds(remainingGrace))
                        guard self.activeGeneration == generation, self.pendingContinuation != nil else { return }
                    }

                    if let captured = self.capturedGraphQLPayloads.last {
                        self.completePendingLoad(with: .success(captured), generation: generation)
                    } else if let domText {
                        if self.lastGraphQLInterceptSummary == nil || self.lastGraphQLInterceptSummary == "loading" {
                            self.lastGraphQLInterceptSummary = self.formattedEndpointSummary(prefix: "no_quota_after_grace")
                        }
                        self.completePendingLoad(with: .success(domText), generation: generation)
                    } else {
                        self.completePendingLoad(with: .failure(error ?? NSError(domain: "GQuota.GeminiAdapter", code: -2)), generation: generation)
                    }
                }
            }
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

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: (any WKScriptMessageHandler)?

    init(delegate: any WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
