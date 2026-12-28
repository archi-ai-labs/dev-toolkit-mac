import AppKit
import WebKit

/// Page → app for the keyboard and masking cards in the clipboard settings. Every message is answered with the whole state.
/// {} | {language|count|mask: Bool} | {rule: "learn"|"leave"|<source id>, app: id} | {keep: Bool} (the suggestion shown: yes or no) | {openKeyboard: true}
@MainActor
final class TypingBridge: NSObject, WKScriptMessageHandlerWithReply {
    nonisolated static let days = 30
    private let keeper = LanguageKeeper.shared
    private var suggestion: TypingNumbers.Suggestion?

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        let body = m.body as? [String: Any] ?? [:]
        handle(body)
        let memory = keeper.desk.memory, sources = InputSources.all(), passed = TypingPrefs.passed
        DispatchQueue.global(qos: .userInitiated).async {
            let since = Calendar.current.date(byAdding: .day, value: -Self.days, to: Date()) ?? Date()
            let total = TypingNumbers.make(UsageLog.shared.events(since: since), memory: memory, sources: sources, passed: passed)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.suggestion = total.suggestion
                    replyHandler(self.state(memory, sources, total), nil)
                }
            }
        }
    }

    private func handle(_ body: [String: Any]) {
        if let on = body["language"] as? Bool { keeper.set(on) }
        if let on = body["count"] as? Bool { TypingPrefs.count = on }
        if let on = body["mask"] as? Bool { TypingPrefs.mask = on }
        if let rule = body["rule"] as? String, let app = body["app"] as? String, !app.isEmpty {
            keeper.edit { $0.set(app, rule == "learn" ? .learn : rule == "leave" ? .leave : .always(rule)) }
        }
        if body["tryOwn"] != nil { TryTyping.shared.open() }
        if body["openKeyboard"] != nil, let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") { NSWorkspace.shared.open(url) }
        if let yes = body["keep"] as? Bool, let s = suggestion {
            if yes { keeper.edit { $0.set(s.app, .always(s.source)) } } else { TypingPrefs.passed.insert(TypingNumbers.key(s.app, s.source)) }
        }
    }

    private func state(_ memory: LanguageMemory, _ sources: [KeySource], _ total: TypingNumbers.Total) -> [String: Any] {
        func name(_ id: String) -> String { sources.first { $0.id == id }?.name ?? "" }
        func row(_ id: String) -> [String: Any] {
            let rule = switch memory.rule(id) { case .learn: "learn"; case .leave: "leave"; case .always(let s): s }
            return ["id": id, "name": Self.appName(id), "rule": rule, "now": memory.wanted(id, sources).map(name) ?? ""]
        }
        let known = memory.apps
        let own = Bundle.main.bundleIdentifier
        let running = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
            .subtracting(known).filter { $0 != own }
        func sorted(_ ids: some Sequence<String>) -> [[String: Any]] {
            ids.map(row).sorted { ($0["name"] as! String).localizedCaseInsensitiveCompare($1["name"] as! String) == .orderedAscending }
        }
        var out: [String: Any] = [
            "language": TypingPrefs.language, "count": TypingPrefs.count, "mask": TypingPrefs.mask, "days": Self.days,
            "sources": sources.map { ["id": $0.id, "name": $0.name] }, "apps": sorted(known), "running": sorted(running),
            "perDocument": InputSources.perDocument, "auto": total.auto, "corrected": total.corrected, "masked": total.masked,
        ]
        if let s = total.suggestion { out["suggestion"] = ["app": Self.appName(s.app), "source": name(s.source), "times": s.times] }
        return out
    }

    static func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}
