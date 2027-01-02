import AppKit
import WebKit

// What steps back while another Mac's window is in front (StepBack.swift), told from one place.

extension AppDelegate {
    func startStepBack() {
        StepBack.shared.others = { [weak self] in self?.buddy.hides ?? [] }
        StepBack.shared.changed = [{ [weak self] on in
            self?.steppedBack(on)
            if !on { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { if !StepBack.on { self?.steppedBack(false) } } } }
        }, { _ in PointerPet.shared.steppedBack() }]
        StepBack.shared.begin(CopyRules.viewers)
    }
}

/// Settings › Two Macs → app: the switch.
final class TwoMacsBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        if let on = body["stepBack"] as? Bool { StepBack.shared.set(wanted: on) }
        replyHandler(["stepBack": StepBack.wanted], nil)
    }
}
