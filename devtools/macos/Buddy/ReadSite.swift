import AppKit
import SwiftUI
import WebKit

// The paper's own page inside the reader, for what cannot be drawn as text. macOS's web view, made when it is needed and let go when
// the article is left. The page gets nothing of the app: no message handlers, no script of ours in it, no files, no camera,
// microphone or location, no downloads, no other apps. What it stores is in memory and gone with it.

@MainActor final class ReadSite: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    enum Stage: Equatable { case opening, shown, failed(Article.Why) }
    @Published private(set) var stage = Stage.opening
    @Published private(set) var progress = 0.0
    @Published private(set) var busy = true
    let first: URL
    private(set) var view: ReadWebView?
    private var watch: [NSKeyValueObservation] = [], hops = 0, over = false
    /// For tests: a page made up here instead of fetched.
    static var pretend: ((URL) -> String?)?
    /// For tests: the main addresses asked for, and whether each was let through.
    static var asked: ((URL, Bool) -> Void)?
    /// The paper turned this view away.
    var shut: () -> Void = {}

    init(_ u: URL) { first = u; super.init(); Task { await open() } }

    private func open() async {
        // Without the rules a page could look around at home: then it is not shown at all.
        guard let rules = await Self.rules() else { if !over { stage = .failed(.refused) }; return }
        guard !over else { return }
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.userContentController.add(rules)
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        c.preferences.isElementFullscreenEnabled = false
        c.mediaTypesRequiringUserActionForPlayback = .all
        c.allowsAirPlayForMediaPlayback = false
        let v = ReadWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 700), configuration: c)
        v.navigationDelegate = self; v.uiDelegate = self
        v.allowsBackForwardNavigationGestures = true; v.allowsLinkPreview = false
        watch = [v.observe(\.estimatedProgress) { [weak self] v, _ in MainActor.assumeIsolated { self?.progress = v.estimatedProgress } },
                 v.observe(\.url) { [weak self] v, _ in MainActor.assumeIsolated { self?.at = v.url.flatMap(PublicPlace.url) } },
                 v.observe(\.isLoading) { [weak self] v, _ in MainActor.assumeIsolated { self?.busy = v.isLoading } }]
        view = v
        load(first)
    }
    private static var kept: WKContentRuleList?
    private static func rules() async -> WKContentRuleList? {
        if let kept { return kept }
        guard let store = WKContentRuleListStore.default() else { return nil }
        if let l = try? await store.contentRuleList(forIdentifier: ReadRules.name) { kept = l; return l }
        kept = try? await store.compileContentRuleList(forIdentifier: ReadRules.name, encodedContentRuleList: ReadRules.json)
        return kept
    }
    private func load(_ u: URL) {
        if let s = Self.pretend?(u) { view?.loadHTMLString(s, baseURL: u); return }
        view?.load(URLRequest(url: u))
    }
    func again() { hops = 0; stage = .opening; if view == nil { Task { await open() } } else { load(view?.url ?? first) } }
    /// Where the reader is now: for the browser.
    var here: URL { at ?? first }
    @Published private(set) var at: URL?
    /// False: there is no page before this one.
    func back() -> Bool { guard let v = view, v.canGoBack else { return false }; v.goBack(); return true }
    var zoom: CGFloat = 1 { didSet { view?.pageZoom = zoom } }

    /// Left. The view, its processes and what the page stored go with it.
    func end() {
        over = true; watch = []
        // The keyboard is given up first: macOS's text input holds on to the view it last wrote into.
        if let v = view, let w = v.window, let f = w.firstResponder as? NSView, f.isDescendant(of: v) { v.inputContext?.discardMarkedText(); v.inputContext?.deactivate(); w.makeFirstResponder(nil) }
        view?.stopLoading(); view?.navigationDelegate = nil; view?.uiDelegate = nil; view?.removeFromSuperview(); view = nil
    }

    /// Whether the page itself is waiting for keys: a box to write in, a film, a frame of another site. Only which kind of thing has
    /// the focus is asked, in a world of its own that the page cannot see; never what is written in it.
    func writing() async -> Bool {
        guard let v = view else { return false }
        let x = try? await v.evaluateJavaScript("(()=>{let e=document.activeElement;while(e&&e.shadowRoot&&e.shadowRoot.activeElement)e=e.shadowRoot.activeElement;return !!e&&(e.isContentEditable||['INPUT','TEXTAREA','SELECT','IFRAME','VIDEO','AUDIO'].includes(e.tagName))})()", in: nil, contentWorld: .defaultClient)
        return x as? Bool ?? false
    }

    func leaveBox() { view?.evaluateJavaScript("document.activeElement?.blur()", in: nil, in: .defaultClient) }

    // MARK: Where it may go

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let u = a.request.url, !a.shouldPerformDownload else { return .cancel }
        if let f = a.targetFrame, !f.isMainFrame {
            return ["about", "blob", "data"].contains(u.scheme?.lowercased() ?? "") || PublicPlace.url(u) != nil ? .allow : .cancel
        }
        guard let clean = PublicPlace.url(u), let host = clean.host, await PublicPlace.resolves(host), !over else {
            Self.asked?(u, false)
            // A link or a script that leads nowhere good is only not followed; a page that is itself such a place says so.
            if !over, stage == .opening { stage = .failed(.refused) }
            return .cancel
        }
        Self.asked?(u, true)
        if a.navigationType == .linkActivated, a.modifierFlags.contains(.command) { ReadHere.browser(clean); return .cancel }
        // Asked for anew by the app itself: over https, in this same view, and never handed to another app that claims the address.
        let get = (a.request.httpMethod ?? "GET") == "GET"
        if a.targetFrame == nil || u.scheme?.lowercased() != "https" || a.navigationType == .linkActivated {
            hops += 1
            guard get, hops < 12 else { if stage == .opening { stage = .failed(.refused) }; return .cancel }
            load(clean)
            return .cancel
        }
        return .allow
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let file = (r.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        guard r.canShowMIMEType, !file else { if r.isForMainFrame, stage == .opening { stage = .failed(.refused) }; return .cancel }
        // Turned away, or asked to prove to be a person: the browser the person uses every day is the place for that.
        if r.isForMainFrame, stage == .opening, let s = (r.response as? HTTPURLResponse)?.statusCode, [401, 402, 403, 405, 429].contains(s) { stage = .failed(.refused); shut(); return .cancel }
        return .allow
    }
    /// A new window: in this one instead, and only after a click (the page cannot open one by itself).
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url.flatMap(PublicPlace.url), (a.request.httpMethod ?? "GET") == "GET" { load(u) }   // looked at above like any other
        return nil
    }
    func webView(_ w: WKWebView, respondTo c: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        c.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? (.performDefaultHandling, nil) : (.cancelAuthenticationChallenge, nil)
    }
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler go: @escaping (WKPermissionDecision) -> Void) { go(.deny) }
    func webView(_ w: WKWebView, runOpenPanelWith p: WKOpenPanelParameters, initiatedByFrame f: WKFrameInfo, completionHandler go: @escaping ([URL]?) -> Void) { go(nil) }

    /// WebKit wants a key to wrap the keys a page makes for itself. Left alone it looks in the person's Keychain, and macOS may ask
    /// them about it. It gets one made up here, for as long as the page is open. WebKit asks by these two names.
    private let key = NSData(data: Data((0..<16).map { _ in UInt8.random(in: 0...255) }))
    static var keyed = 0   // for a test: how often it asked
    @objc(_webCryptoMasterKeyForWebView:) func masterKey(_ w: WKWebView) -> NSData? { Self.keyed += 1; return key }
    @objc(_webCryptoMasterKeyForWebView:completionHandler:) func masterKey(_ w: WKWebView, done: @escaping (NSData?) -> Void) { Self.keyed += 1; done(key) }

    // MARK: How it goes

    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { stage = .shown; w.pageZoom = zoom }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { hops = 0 }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let x = e as NSError
        // Stopped by the rules above, or by another page asked for meanwhile: not a failure.
        guard !(x.domain == NSURLErrorDomain && x.code == NSURLErrorCancelled), !(x.domain == "WebKitErrorDomain" && x.code == 102), stage == .opening else { return }
        stage = .failed(.offline)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { stage = .failed(.offline) }
}

/// Its menu saves nothing to disk and opens no windows.
final class ReadWebView: WKWebView {
    override func willOpenMenu(_ m: NSMenu, with e: NSEvent) {
        super.willOpenMenu(m, with: e)
        m.items.removeAll { let id = $0.identifier?.rawValue ?? ""; return id.contains("Download") || id.contains("NewWindow") }
    }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Holds the page's keeper, never its web view: SwiftUI may keep an old value for as long as it likes, and with it the memory.
struct ReadSiteView: NSViewRepresentable {
    var site: ReadSite, round: CGFloat
    func makeNSView(context: Context) -> NSView {
        let box = NSView(frame: CGRect(x: 0, y: 0, width: 600, height: 700))
        box.wantsLayer = true; box.layer?.masksToBounds = true; box.layer?.cornerRadius = round; box.layer?.cornerCurve = .continuous
        guard let view = site.view else { return box }
        view.frame = box.bounds; view.autoresizingMask = [.width, .height]; box.addSubview(view)
        DispatchQueue.main.async { [weak view] in if let view { view.window?.makeFirstResponder(view) } }
        return box
    }
    func updateNSView(_ v: NSView, context: Context) {}
}
