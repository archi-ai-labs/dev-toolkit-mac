import Foundation
import WebKit

// Where the command rules (CommandRisk, ported from agentic-ai) reach the user:
// the Dev › Commands tab through the `cmd` bridge, and a warning badge when a dangerous command is selected or copied.
// Everything here is local and offline: the text is only read, never run and never sent.

enum CommandCheck {
    /// The tier as the page and the badge name it.
    static func label(_ tier: Int) -> String {
        switch tier {
        case 3: L("Dangerous", "Nguy hiểm")
        case 2: L("Check first", "Cần xem kỹ")
        default: L("Safe", "An toàn")
        }
    }

    /// A badge for a selected or copied dangerous command (tier 3 only: tier 2 holds every unknown command and would
    /// fire all day). Nil for prose and for commands that are only worth a second look.
    static func warning(_ text: String) -> Decoded? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 4000, CommandRisk.looksLikeCommand(s) else { return nil }
        let r = CommandRisk.classify(s)
        guard r.tier >= 3 else { return nil }
        let parts = CommandRisk.explain(s).filter { $0.tier >= 2 }
        return Decoded(
            kind: L("Dangerous command", "Lệnh nguy hiểm"),
            rows: parts.prefix(6).map { Decoded.Row(label: "T\($0.tier) · " + String($0.segment.prefix(60)), value: $0.reason) },
            copy: s, copyLabel: L("command", "lệnh"),
            caution: r.reason + " " + L("Read it before you run it.", "Đọc kỹ trước khi chạy."))
    }
}

/// The page's `cmd` handler: `{check: text}` → the overall tier and reason, and each part of the command on its own.
final class CommandBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any], let text = body["check"] as? String else { return replyHandler(nil, "unknown message") }
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return replyHandler(["empty": true], nil) }
        guard s.utf8.count <= 20_000 else { return replyHandler(["error": L("The text is too long to check.", "Đoạn text quá dài để kiểm tra.")], nil) }
        let r = CommandRisk.classify(s)
        replyHandler([
            "tier": r.tier, "label": CommandCheck.label(r.tier), "reason": r.reason,
            "command": CommandRisk.looksLikeCommand(s),
            "parts": CommandRisk.explain(s).map { ["segment": $0.segment, "tier": $0.tier, "label": CommandCheck.label($0.tier), "reason": $0.reason] },
        ], nil)
    }
}
