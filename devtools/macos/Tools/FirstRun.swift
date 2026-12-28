import Foundation

/// The first days with Dev Buddy: a start page with four things to try, and only the basic pages beside it, until the
/// person asks for everything. Someone who had Dev Buddy before this existed never sees any of it change.
enum FirstRun {
    private static let simpleKey = "start.simple", doneKey = "start.done", shownKey = "start.shown"

    // MARK: Rules

    /// Anything an earlier start left behind. `start.simple` is this file's own; the others come from the first start of earlier versions.
    static let traces = [simpleKey, "setupShown", "clip.translateEngines"]
    static func isNew(kept: (String) -> Bool, data: Bool) -> Bool { !data && !traces.contains(where: kept) }

    /// The first language the Mac is set to that Dev Buddy speaks.
    static func language(_ preferred: [String]) -> Lang {
        for id in preferred { if let l = Lang(rawValue: String(id.prefix(2)).lowercased()) { return l } }
        return .en
    }

    // MARK: Kept

    /// Only the basic pages are shown.
    static var simple: Bool { UserDefaults.standard.bool(forKey: simpleKey) }
    private(set) static var done: [String] {
        get { UserDefaults.standard.stringArray(forKey: doneKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: doneKey) }
    }

    /// First thing at launch, before any part of the app writes a setting or a file.
    static func look() {
        let d = UserDefaults.standard
        guard !AppControl.isTestCopy, d.object(forKey: simpleKey) == nil else { return }
        guard isNew(kept: { d.object(forKey: $0) != nil }, data: FileManager.default.fileExists(atPath: SupportFolder.url.path)) else {
            return d.set(false, forKey: simpleKey)
        }
        d.set(true, forKey: simpleKey)
        // The Mac's own language, unless ~/.now-dashboard/settings.json already names one.
        if AppSettings.load().language == nil { Lang.current = language(Locale.preferredLanguages) }
        if Lang.current == .en { d.set("en", forKey: "clip.translateTarget") }   // everything else starts at Vietnamese
    }

    /// Something was tried for real. True when it is news.
    static func did(_ what: String) -> Bool {
        guard !done.contains(what) else { return false }
        done.append(what)
        return true
    }

    /// Page → app: `{simple: Bool}`, `{did: id}`, `{shown: page}` (a page outside the basics that was opened stays).
    static func take(_ body: [String: Any]) {
        let d = UserDefaults.standard
        if let on = body["simple"] as? Bool {
            d.set(on, forKey: simpleKey)
            if on { d.removeObject(forKey: shownKey) }
        }
        if let id = body["did"] as? String, ["clip", "translate", "mac", "open"].contains(id) { _ = did(id) }
        if let page = body["shown"] as? String, page.count < 24 {
            var all = d.stringArray(forKey: shownKey) ?? []
            if !all.contains(page) { all.append(page); d.set(all, forKey: shownKey) }
        }
    }

    /// `window.APP_START`, there before the page draws, so nothing flashes by.
    static var js: String {
        let d = UserDefaults.standard
        let o: [String: Any] = ["simple": simple, "done": done, "shown": d.stringArray(forKey: shownKey) ?? []]
        return (try? JSONSerialization.data(withJSONObject: o)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
