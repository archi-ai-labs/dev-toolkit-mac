import AppKit
import WebKit

// Every state of Settings › About › updating, drawn off screen from the real page:
//   swiftc -O Tests/UpdatePictures/main.swift -o /tmp/update-pictures && /tmp/update-pictures ../index.html OUT_DIR [vi|en]
// Shows nothing, asks nobody: the page gets made-up answers.

let page = URL(fileURLWithPath: CommandLine.arguments[1]), out = URL(fileURLWithPath: CommandLine.arguments[2])
let lang = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "vi"
let now = Date().timeIntervalSince1970 * 1000, vi = lang == "vi"
let news = vi ? "Bấm một nút là biết có bản mới, rồi bấm để tải và cài." : "One button tells whether there is a new version, and one more installs it."
func state(_ step: String, _ more: [String: Any] = [:]) -> [String: Any] { ["step": step, "latest": "1.39.0", "summary": news, "size": 41_300_000].merging(more) { $1 } }
let states: [(name: String, version: String, packaged: Bool, upd: [String: Any])] = [
    ("01-never", "1.38.0", true, ["step": "idle"]),
    ("02-checking", "1.38.0", true, ["step": "checking"]),
    ("03-newest", "1.38.0", true, ["step": "idle", "latest": "1.38.0", "at": now]),
    ("04-new", "1.38.0", true, state("idle", ["newer": true, "at": now])),
    ("05-downloading", "1.38.0", true, state("downloading", ["got": 17_800_000])),
    ("06-verifying", "1.38.0", true, state("verifying")),
    ("07-busy", "1.38.0", true, state("ready", ["holds": [["kind": "program", "name": "npm"], ["kind": "server", "name": "may-chu-web"], ["kind": "port", "name": "3000"]]])),
    ("08-later", "1.38.0", true, state("ready", ["later": true])),
    ("09-restarting", "1.38.0", true, state("restarting")),
    ("10-updated", "1.39.0", true, ["step": "idle", "at": now, "latest": "1.39.0", "landed": ["version": "1.39.0", "summary": news]]),
    ("11-offline", "1.38.0", true, ["step": "idle", "fail": "network"]),
    ("12-limit", "1.38.0", true, ["step": "idle", "fail": "limit", "until": now + 1_500_000]),
    ("13-damaged", "1.38.0", true, state("idle", ["newer": true, "problem": "check"])),
    ("14-back", "1.38.0", true, state("idle", ["newer": true, "back": ["version": "1.39.0", "why": "open"]])),
    ("15-source", "1.38.12", false, state("idle", ["newer": true, "source": true, "at": now, "root": "/Users/me/Projects/dev-toolkit-mac"])),
    ("16-folder", "1.38.0", true, state("idle", ["newer": true, "problem": "folder"])),
    ("17-other", "1.38.0", true, state("idle", ["newer": true, "problem": "other", "app": "/Applications/Dev Buddy.app"])),
    ("18-space", "1.38.0", true, state("idle", ["newer": true, "problem": "space"])),
]

final class Pictures: NSObject, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    var at = 0, dark = false
    var web: WKWebView!
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        let s = states[at]
        var more: [String: Any] = [:]
        if s.packaged, s.upd["newer"] != nil { more["update"] = "1.39.0" }
        replyHandler(more.merging(["version": s.version, "commit": "5e3a9c9", "built": "2026-12-30T07:30:00Z", "packaged": s.packaged, "login": "on", "missing": 0,
                      "server": true, "port": 4400, "parts": [:] as [String: String], "upd": s.upd, "notices": [:] as [String: Bool]]) { $1 }, nil)
    }
    func load() {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()   // the page remembers its theme
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "app")
        c.userContentController.addUserScript(WKUserScript(source: "window.APP_LANG='\(lang)';window.APP_THEME='\(dark ? "carbon" : "")';", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 620), configuration: c)
        web.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        web.navigationDelegate = self
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        w.evaluateJavaScript("setSec='about';goTab('set');document.head.insertAdjacentHTML('beforeend','<style>*{transition:none!important;animation:none!important}</style>')")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.next() }
    }
    func next() {
        guard at < states.count else { at = 0; if dark { exit(0) }; dark = true; return load() }
        web.callAsyncJavaScript("await appLoad(); await new Promise(r => setTimeout(r, 350)); const b = document.querySelector('#abUpd').getBoundingClientRect(); return [b.x - 14, b.y, b.width + 28, b.height + 24, document.documentElement.scrollWidth]", arguments: [:], in: nil, in: .page) { r in
            guard case .success(let v) = r, let b = v as? [Double] else { print("FAIL", states[self.at].name, r); exit(1) }
            let c = WKSnapshotConfiguration()
            if !CommandLine.arguments.contains("--whole") { c.rect = NSRect(x: b[0], y: b[1], width: b[2], height: b[3]) }
            self.web.takeSnapshot(with: c) { img, _ in
                let png = NSBitmapImageRep(data: img!.tiffRepresentation!)!.representation(using: .png, properties: [:])!
                try! png.write(to: out.appendingPathComponent("\(states[self.at].name)-\(self.dark ? "dark" : "light").png"))
                self.at += 1; self.next()
            }
        }
    }
}
NSApplication.shared.setActivationPolicy(.prohibited)
let p = Pictures(); p.load()
NSApplication.shared.run()
