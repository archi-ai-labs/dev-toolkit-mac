import AppKit
import WebKit
import UserNotifications

// Updating, for real, away from the installed app: the page of Settings, Tools/Release.swift and get.sh, with made-up releases
// from this Mac (make.sh). It has its own bundle id, settings and folder. Nothing else of Dev Buddy is in it: no menu bar, no
// services, no shortcuts. With a file "quiet" in its folder it shows nothing and presses the buttons named in "press" itself.

// What Release.swift needs of the app.
enum NowClient { static let bundled = Bundle.main.object(forInfoDictionaryKey: "TrialSource") == nil, inTemporaryPlace = false, root = "/tmp/dev-buddy/now" }
enum AppControl { static let isTestCopy = false }
enum SupportFolder { static let url = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("support") }
enum NoticeKind { case update; func on() -> Bool { false } }
enum NoticeSend { static func send(_ k: NoticeKind, id: String, _ c: UNMutableNotificationContent) {} }

let folder = SupportFolder.url, quiet = FileManager.default.fileExists(atPath: folder.appendingPathComponent("quiet").path)
func read(_ name: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
func write(_ name: String, _ text: String) { try? Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
func log(_ line: String) {
    let f = folder.appendingPathComponent("log"), old = (try? Data(contentsOf: f)) ?? Data()
    try? (old + Data((line + "\n").utf8)).write(to: f)
}
if Bundle.main.object(forInfoDictionaryKey: "TrialCrash") != nil { abort() }

final class Trial: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    var web: WKWebView!, window: NSWindow?, server: Process!, last = ""
    let news = Release.opened()

    func applicationDidFinishLaunching(_ n: Notification) {
        server = Process(); server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = ["-I", Bundle.main.path(forResource: "releases", ofType: "py")!, folder.path, String(getpid())]
        let out = Pipe(); server.standardOutput = out
        try! server.run()
        let site = "http://127.0.0.1:\(String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))"
        Release.list = site + "/list"; Release.feed = site + "/releases.atom"
        setenv("DEVTOOLS_PAGES", site, 1)   // for get.sh
        Release.holds = { read("terminal") == "1" ? [["kind": "program", "name": "npm"], ["kind": "server", "name": "may-chu-thu"]] : [] }
        Release.onChange = { [weak self] in self?.note(); self?.web.evaluateJavaScript("window.appLoad && appLoad()") }
        Release.onStep = { [weak self] in
            self?.note()
            let d = try! JSONSerialization.data(withJSONObject: Release.page)
            self?.web.evaluateJavaScript("window.updSet && updSet(\(String(decoding: d, as: UTF8.self)))")
        }
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "app")
        c.userContentController.addUserScript(WKUserScript(source: "window.APP_LANG='vi';", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 600), configuration: c)
        web.navigationDelegate = self
        let page = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        if news { Release.startChecking() }   // no daily check at the first start: the button is what is being tried
        if !quiet { show() }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        w.evaluateJavaScript("setSec='about';goTab('set');nowPanelShown(true)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in log("open \(Release.current) \(news ? "news" : "-")"); if quiet { press() } }
    }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        let body = m.body as? [String: Any] ?? [:]
        if let act = body["upd"] as? String { log("act \(act)"); Release.act(act) }
        var s: [String: Any] = ["version": Release.current, "commit": "bản thử", "built": Release.built, "packaged": NowClient.bundled, "login": "on", "missing": 0, "server": true,
                                "port": 4400, "parts": [:] as [String: String], "notices": [:] as [String: Bool], "upd": Release.page]
        if let v = Release.update { s["update"] = v }
        replyHandler(s, nil)
    }
    /// One line for each new state, as the page is told.
    func note() {
        let p = Release.page, line = [Release.step.rawValue, p["fail"], p["problem"], p["until"] == nil ? nil : "until", (p["holds"] as? [Any])?.isEmpty == false ? "holds" : nil,
                                      p["later"] as? Bool == true ? "later" : nil].compactMap { $0.map { "\($0)" } }.joined(separator: " ")
        if Release.step == .downloading, let got = p["got"] as? Int, got > 0, let size = p["size"] as? Int, got < size { if !last.hasSuffix("part") { last = line + " part"; log(last) }; return }
        if line != last { last = line; log(line) }
    }
    /// Quiet: the words of "press", one at a time, each when the button for it is there. `=NAME VALUE` writes a file first, `?WORDS` waits until the page says them.
    func press() {
        var words = read("press").split(separator: "\n").map(String.init)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [self] t in
            guard let word = words.first else { t.invalidate(); return }
            if word.hasPrefix("=") { let p = word.dropFirst().split(separator: " ").map(String.init); write(p[0], p[1]); words.removeFirst(); return write("press", words.joined(separator: "\n")) }
            let js = word.hasPrefix("?") ? "[$('#upSay'), $('#upMore')].map(e => e.textContent).join(' | ')"
                : "(b => b && !b.disabled && (b.click(), true))([...document.querySelectorAll('#abUpd .btn:not([hidden])')].find(b => b.dataset.act === '\(word)'))"
            web.evaluateJavaScript(js) { r, _ in
                guard words.first == word, r as? Bool == true || (r as? String)?.contains(word.dropFirst()) == true else { return }
                if let s = r as? String { log("says \(s)") }
                words.removeFirst(); write("press", words.joined(separator: "\n"))   // kept for the version that opens next
            }
        }
    }

    // MARK: The window, with what the made-up world is like

    var pops: [(NSPopUpButton, String, [String])] = []
    func show() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 660), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Bản thử cập nhật Dev Buddy \(Release.current)"; w.isReleasedWhenClosed = false
        let row = NSStackView(); row.spacing = 10; row.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
        for (label, file, names, values) in [("Mạng", "net", ["bình thường", "mất mạng", "GitHub từ chối", "chỉ từ chối danh sách"], ["ok", "off", "limit", "busy"]),
                                             ("Bản mới", "build", ["tốt", "không mở được", "file hỏng", "chưa có"], ["good", "crash", "sum", "none"]),
                                             ("Terminal", "terminal", ["không chạy gì", "đang chạy npm"], ["0", "1"])] {
            let p = NSPopUpButton(); p.addItems(withTitles: names); p.selectItem(at: values.firstIndex(of: read(file)) ?? 0); p.target = self; p.action = #selector(pick(_:))
            pops.append((p, file, values)); row.addArrangedSubview(NSTextField(labelWithString: label)); row.addArrangedSubview(p)
        }
        row.frame = NSRect(x: 0, y: 0, width: 900, height: 60)
        web.frame.origin.y = 60
        w.contentView!.addSubview(web); w.contentView!.addSubview(row)
        w.center(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); window = w
    }
    @objc func pick(_ s: NSPopUpButton) { for (p, file, values) in pops where p === s { write(file, values[p.indexOfSelectedItem]) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { !quiet }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { write("quit.log", "quit"); Release.cancel(); server.terminate(); return .terminateNow }
}
UserDefaults.standard.set("vi", forKey: Lang.key)
signal(SIGTERM) { _ in }
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
term.setEventHandler { NSApp.terminate(nil) }; term.resume()
let trial = Trial()
NSApplication.shared.setActivationPolicy(quiet ? .prohibited : .regular)
NSApplication.shared.delegate = trial
NSApplication.shared.run()
