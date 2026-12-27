import AppKit
import SwiftUI
import WebKit

// The Habits tab: the habit screens (Habits/ui, built by `npm run build:devbuddy` in nep/) in a web view laid over the
// panel's content area, like the NOW view. The page is served from the app's files under habits-app://app/, so it has
// an origin of its own and nothing else can read what it keeps. Its data goes through HabitStore: the same file the
// chat reads and changes, so a habit added in the chat shows here at once and a check-in made here is in the chat's
// next answer.

/// Serves Contents/Resources/habit-ui. Only files inside it, only GET; anything else is a 404.
final class HabitSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "habits-app"
    static let start = URL(string: "habits-app://app/index.html")!
    private let root: URL?

    init(root: URL? = Bundle.main.resourceURL?.appendingPathComponent("habit-ui", isDirectory: true)) {
        self.root = root?.standardizedFileURL
    }

    /// The file a URL stands for, or nil when it would leave the folder.
    func file(for url: URL) -> URL? {
        guard let root, url.scheme == Self.scheme, url.host == "app" else { return nil }
        let path = url.path.isEmpty || url.path == "/" ? "/index.html" : url.path
        let f = root.appendingPathComponent(String(path.dropFirst())).standardizedFileURL
        guard f.path.hasPrefix(root.path + "/") else { return nil }
        return f
    }

    static func type(of f: URL) -> String {
        switch f.pathExtension.lowercased() {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "svg": "image/svg+xml"
        case "png": "image/png"
        case "woff2": "font/woff2"
        case "woff": "font/woff"
        case "json": "application/json"
        default: "application/octet-stream"
        }
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, task.request.httpMethod ?? "GET" == "GET",
              let f = file(for: url), let data = try? Data(contentsOf: f) else {
            let r = HTTPURLResponse(url: task.request.url ?? Self.start, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            task.didReceive(r); task.didReceive(Data()); task.didFinish()
            return
        }
        let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                headerFields: ["Content-Type": Self.type(of: f), "Content-Length": "\(data.count)", "Cache-Control": "no-store"])!
        task.didReceive(r)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// The page's calls (nep/src/platform/host.ts). Its storage: {op: get|set|del|keys, key, value, prefix}. And
/// {op: ask, value: words}, which opens the buddy's chat with the words in its box; nothing is sent.
/// Replies {ok: true, value} or {ok: false, error}.
@MainActor
final class HabitPageBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onAsk: (String) -> Bool = { _ in false }
    /// The words as they go into the buddy's box: some, and not a document.
    nonisolated static func words(_ value: Any?) -> String? {
        guard let s = value as? String, !s.isEmpty else { return nil }
        return String(s.prefix(500))
    }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let d = m.body as? [String: Any], let op = d["op"] as? String else { return replyHandler(["ok": false, "error": "bad message"], nil) }
        if op == "ask" {
            guard let words = Self.words(d["value"]) else { return replyHandler(["ok": false, "error": "bad ask"], nil) }
            return replyHandler(["ok": onAsk(words)], nil)
        }
        guard let store = Habits.store else { return replyHandler(["ok": false, "error": "no store"], nil) }
        let key = d["key"] as? String ?? ""
        do {
            switch op {
            case "get":
                replyHandler(["ok": true, "value": store.value(key).map { $0 as Any } ?? NSNull()], nil)
            case "set":
                guard let value = d["value"] as? String, !key.isEmpty, key.count <= 200, value.utf8.count <= 100 * 1024 * 1024 else {
                    return replyHandler(["ok": false, "error": "bad set"], nil)
                }
                try store.setValue(key, value)
                replyHandler(["ok": true], nil)
            case "del":
                try store.removeValue(key)
                replyHandler(["ok": true], nil)
            case "keys":
                replyHandler(["ok": true, "value": store.keys(prefix: d["prefix"] as? String ?? "")], nil)
            default:
                replyHandler(["ok": false, "error": "unknown op"], nil)
            }
        } catch let r as HabitRefusal {
            replyHandler(["ok": false, "error": r.code], nil)
        } catch {
            replyHandler(["ok": false, "error": error.localizedDescription], nil)
        }
    }
}

/// The web view of the tab: made when the tab opens, emptied and dropped soon after it closes (a page holds memory).
@MainActor
final class HabitTab: NSObject, WKNavigationDelegate {
    private(set) var web: WKWebView?
    /// Gives the page the panel's colours, in a theme that has its own (Tools/GlassPanel.swift). Read when the page loads.
    var look: String? { didSet { dress() } }
    /// Opens the buddy's chat with these words in its box; false when there is no buddy.
    var onAsk: (String) -> Bool = { _ in false }
    private var gen = 0
    private var shown = false
    /// What agents changed here, in a strip under the page (Agent/AgentChangesView.swift).
    private lazy var changes: AgentChangesModel = {
        let m = AgentChangesModel(area: .habits, core: { AgentApp.core })
        m.resized = { [weak self] in self?.fit() }
        return m
    }()
    private lazy var strip = NSHostingView(rootView: AgentChangesView(m: changes))
    /// The room the page and the strip share.
    private var room = NSRect.zero

    /// Lays the strip under the page. Called after the page is placed; with `frame`, the room is that one from now on.
    func fit(_ frame: NSRect? = nil) {
        guard let v = web, let box = v.superview else { return }
        if let frame { room = frame }
        let h = min(changes.height, room.height / 2)
        guard h > 0, !v.isHidden else {
            strip.removeFromSuperview()
            v.frame = room
            return
        }
        var page = room, under = room
        under.size.height = h
        page.size.height -= h
        if box.isFlipped { under.origin.y = room.maxY - h } else { page.origin.y += h }
        v.frame = page
        strip.frame = under
        strip.autoresizingMask = box.isFlipped ? [.width, .minYMargin] : [.width, .maxYMargin]
        strip.wantsLayer = true
        strip.layer?.cornerRadius = v.layer?.cornerRadius ?? 0
        strip.layer?.maskedCorners = v.layer?.maskedCorners ?? []
        strip.layer?.masksToBounds = (v.layer?.cornerRadius ?? 0) > 0
        if strip.superview !== box { box.addSubview(strip, positioned: .above, relativeTo: v) }
    }

    override init() {
        super.init()
        Habits.store?.onChange = { [weak self] rev in self?.told(rev) }
    }

    /// Shows the tab in `box`, at `frame`. Replies false when there are no habits in this copy of the app.
    func open(in box: NSView, frame: NSRect, above: NSView?) -> Bool {
        guard Habits.store != nil, Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "habit-ui") != nil else { return false }
        gen += 1
        let v = web ?? make()
        if v.superview !== box { v.removeFromSuperview(); box.addSubview(v, positioned: .above, relativeTo: above) }
        v.isHidden = false
        changes.read()
        fit(frame)
        if v.url == nil || v.url?.scheme != HabitSchemeHandler.scheme { v.load(URLRequest(url: HabitSchemeHandler.start)) }
        shown = true
        return true
    }

    func close() {
        guard let v = web else { return }
        shown = false
        v.isHidden = true
        strip.removeFromSuperview()
        let g = gen
        // Kept for a moment so switching back is quick; then the page and its memory go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, g == self.gen, !self.shown, self.web === v else { return }
            v.removeFromSuperview()
            self.web = nil
        }
    }

    /// The display language changed: the page loads again in the new one.
    func relang() {
        dress()
        web?.reload()
    }

    private func dress() {
        guard let ucc = web?.configuration.userContentController else { return }
        ucc.removeAllUserScripts()
        // Read by the page's strings as they load (nep/src/copy/lang.ts).
        ucc.addUserScript(WKUserScript(source: "window.APP_LANG='\(Lang.current.rawValue)'", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let look { ucc.addUserScript(WKUserScript(source: look, injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
    }

    private func make() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        let bridge = HabitPageBridge()
        bridge.onAsk = { [weak self] in self?.onAsk($0) ?? false }
        ucc.addScriptMessageHandler(bridge, contentWorld: .page, name: "nep")
        cfg.userContentController = ucc
        cfg.setURLSchemeHandler(HabitSchemeHandler(), forURLScheme: HabitSchemeHandler.scheme)
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.autoresizingMask = [.width, .height]
        v.navigationDelegate = self
        v.setValue(false, forKey: "drawsBackground")
        web = v
        dress()
        return v
    }

    /// The chat changed the habits: the page reads them again, as it would for another tab.
    private func told(_ rev: Int64) {
        guard let v = web else { return }
        v.evaluateJavaScript("window.nepHost && nepHost.rev(\(rev), 'real')")
    }

    /// Links out of the page open in the browser; the page itself stays on its own files.
    func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if url.scheme == HabitSchemeHandler.scheme || url.scheme == "about" { return decisionHandler(.allow) }
        if url.scheme == "https" || url.scheme == "http" { NSWorkspace.shared.open(url) }
        decisionHandler(.cancel)
    }
}

/// Panel page → app, from the Habits tab of index.html: {open: true} shows the tab's view (replies whether it could),
/// "close" hides it.
final class HabitViewBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onOpen: () -> Bool = { false }
    var onClose: () -> Void = {}
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        if let d = m.body as? [String: Any], d["open"] as? Bool == true { return replyHandler(onOpen(), nil) }
        if m.body as? String == "close" { onClose(); return replyHandler(true, nil) }
        replyHandler(nil, "unknown")
    }
}

/// Page → app messages for Personal › Today and This week, drawn by the popover itself from the habit rules' today():
/// "today" → {ok, today, habits: [{id, text, after, timeMin, identity, today, rhythm, week}]}; {"mark": id, "done": Bool}
/// → the same, after the tick; {"ask": words} → opens the buddy's chat with the words in its box (nothing is sent).
final class HabitTodayBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onAsk: (String) -> Bool = { _ in false }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        MainActor.assumeIsolated {
            if m.body as? String == "today" { return replyHandler(Self.today(), nil) }
            guard let d = m.body as? [String: Any] else { return replyHandler(nil, "unknown") }
            if let id = d["mark"] as? String {
                guard let store = Habits.store else { return replyHandler(Self.today(), nil) }
                let outcome = store.mark(habit: id, done: d["done"] as? Bool ?? true)
                var answer = Self.today()
                if case .refused(let code, _) = outcome { answer["problem"] = Habits.why(code) }
                return replyHandler(answer, nil)
            }
            if let words = d["ask"] as? String { return replyHandler(onAsk(String(words.prefix(500))), nil) }
            replyHandler(nil, "unknown")
        }
    }

    @MainActor static func today() -> [String: Any] {
        guard let store = Habits.store else { return ["ok": false, "reason": "missing"] }
        if case .readOnly = store.state { return ["ok": false, "reason": "readOnly"] }
        guard var body = store.today().body else { return ["ok": false, "reason": "failed"] }
        body["ok"] = true
        return body
    }
}
