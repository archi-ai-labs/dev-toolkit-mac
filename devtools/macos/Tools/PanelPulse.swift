import AppKit
import WebKit

/// Finds a page that is on screen but does not run.
///
/// Seen on 2026-12-17: just after the Mac woke up, macOS refused the assertion WebKit holds for a new page process ("target
/// is not running"). WebKit then treats the open panel as a background page and suspends it again after every event, so
/// clicks get lost. It does not recover in that process; a new web view, with a new process, does.
@MainActor enum PanelPulse {
    /// Frames the page has to draw in `window` seconds. A healthy one draws 60 or more, 30 in Low Power Mode.
    private static let wanted = 10, window = 1.2

    /// Counted by the page itself: asking it wakes it for a moment, which would hide the fault.
    private static let start = """
      (() => { let n = 0; window.panelBeat = 0;
        const f = () => { window.panelBeat = ++n; if (n < 40) requestAnimationFrame(f) };
        requestAnimationFrame(f) })()
      """

    /// `dead` is called at most once, about 1.2 s later (2.2 s when the page does not answer at all).
    static func check(_ web: WKWebView, dead: @escaping (_ frames: Int) -> Void) {
        web.evaluateJavaScript(start)
        DispatchQueue.main.asyncAfter(deadline: .now() + window) { [weak web] in
            guard let web, isOnScreen(web) else { return }
            ask(web, "window.panelBeat", within: 1) { answer in
                let frames = answer as? Int ?? 0
                if frames < wanted, isOnScreen(web) { dead(frames) }
            }
        }
    }

    /// Like evaluateJavaScript, but a page that never answers gives nil.
    static func ask(_ web: WKWebView, _ js: String, within seconds: Double, done: @escaping (Any?) -> Void) {
        var open = true
        func finish(_ v: Any?) { if open { open = false; done(v) } }
        web.evaluateJavaScript(js) { v, _ in finish(v) }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { finish(nil) }
    }

    /// A covered window or a locked screen draws no frames either, and nothing is wrong then.
    private static func isOnScreen(_ web: WKWebView) -> Bool {
        web.window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
    }
}
