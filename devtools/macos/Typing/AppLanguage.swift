import Foundation

// The right keyboard language in each app: what is remembered and what is decided. Pure; Typing/LanguageKeeper.swift does the rest.

/// A keyboard layout or input method the Mac has switched on.
struct KeySource: Equatable {
    var id: String
    var name: String
    /// First language it is for: "en", "vi", "ja".
    var lang: String
    /// Types plain letters as they are (ABC), unlike a Vietnamese or Japanese input method.
    var plain: Bool

    /// The one for code: English if there is one, else any that types letters as they are.
    static func forCode(_ all: [KeySource]) -> KeySource? {
        all.first { $0.plain && $0.lang == "en" } ?? all.first { $0.plain }
    }
}

/// What is kept between launches. Bundle ids and source ids only.
struct LanguageMemory: Codable, Equatable {
    enum Rule: Codable, Equatable {
        case learn            // the source last chosen in the app
        case always(String)   // this one, whatever was chosen last
        case leave            // hands off
    }
    /// App → the source the person last chose there.
    var learned: [String: String] = [:]
    var rules: [String: Rule] = [:]
    /// The source the person writes with outside code; an app never seen gets it back after a stay in Terminal.
    var usual: String?

    func rule(_ app: String) -> Rule { rules[app] ?? .learn }
    mutating func set(_ app: String, _ rule: Rule) { rules[app] = rule == .learn ? nil : rule }

    /// Apps to list: anything chosen in or ruled.
    var apps: Set<String> { Set(learned.keys).union(rules.keys) }

    /// The source this app should have, or nil to leave the keyboard as it is.
    func wanted(_ app: String, _ all: [KeySource]) -> String? {
        func here(_ id: String?) -> String? { id.flatMap { id in all.contains { $0.id == id } ? id : nil } }
        switch rule(app) {
        case .leave: return nil
        case .always(let id): return here(id)      // removed from the Mac since: leave the keyboard alone
        case .learn: break
        }
        if let id = here(learned[app]) { return id }
        if AppKind.isCode(app) { return KeySource.forCode(all)?.id }
        return here(usual)
    }
}

/// Follows the app in front and the keyboard, and tells the person's own changes from Dev Buddy's and macOS's.
struct LanguageDesk {
    var memory = LanguageMemory()
    private(set) var app: String?
    private var arrivedAt = 0.0
    /// The source Dev Buddy asked for and when, until macOS says it is there.
    private var asked: (id: String, at: Double)?
    /// Dev Buddy changed the source on the way into this app.
    private var switched = false
    private var changes = 0
    /// The source in use, as last heard.
    private var source = ""
    /// The one before a password field took over, to know the way back is not a choice.
    private var beforeSecure: String?

    /// How long macOS's own word about Dev Buddy's change may take.
    static let echo = 1.0
    /// With "switch to a document's input source" on, macOS changes the source itself right after an app comes forward.
    static let settling = 0.7
    /// A change this soon after arriving says the source was wrong for the app.
    static let early = 15.0

    enum Change: Equatable {
        case ours
        case system                                        // macOS, a password field, or an app that is left alone
        case person(corrected: Bool, early: Bool)
    }

    /// An app came to the front. The source to select, or nil when nothing should change.
    mutating func arrived(_ id: String, now: Double, current: String, sources: [KeySource], secure: Bool) -> String? {
        app = id; arrivedAt = now; switched = false; changes = 0; beforeSecure = nil; asked = nil; source = current
        if !AppKind.isCode(id), memory.usual == nil, sources.contains(where: { $0.id == current }) { memory.usual = current }
        guard !secure, let want = memory.wanted(id, sources), want != current else { return nil }
        asked = (want, now); switched = true
        return want
    }

    /// Dev Buddy itself is in front: its panels come and go over the person's app, so nothing is changed or learned there.
    mutating func away() { app = nil; asked = nil }

    /// Selecting it did not work.
    mutating func failed() { asked = nil; switched = false }

    /// The keyboard changed to `source`.
    mutating func changed(to next: String, now: Double, secure: Bool, perDocument: Bool) -> Change {
        let before = source
        source = next
        if let asked, asked.id == next, now - asked.at < Self.echo { self.asked = nil; return .ours }
        guard let app else { return .system }
        if secure {
            if beforeSecure == nil { beforeSecure = before }
            return .system
        }
        if let back = beforeSecure {
            beforeSecure = nil
            if back == next { return .system }
        }
        if perDocument, now - arrivedAt < Self.settling { return .system }
        asked = nil                                          // the person's word is the last one
        changes += 1
        let soon = changes == 1 && now - arrivedAt < Self.early
        guard memory.rule(app) != .leave else { return .system }
        if memory.rule(app) == .learn { memory.learned[app] = next }
        if !AppKind.isCode(app) { memory.usual = next }
        return .person(corrected: switched && soon, early: soon)
    }
}
