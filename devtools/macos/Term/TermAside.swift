import Foundation

// Which page the panel at the right shows, and when. No views here: TermPanel draws it, TermRoot opens and shuts it.

/// A page of the panel. The settings stand apart from the other three, at the end of the row.
enum TermAside: String, CaseIterable {
    case commands, history, library, settings
    var name: String {
        switch self {
        case .commands: L("Commands", "Lệnh")
        case .history: L("History", "Lịch sử")
        case .library: L("Library", "Thư viện")
        case .settings: L("Settings", "Cài đặt")
        }
    }
    var icon: String {
        switch self {
        case .commands: "curlybraces"
        case .history: "clock.arrow.circlepath"
        case .library: "books.vertical"
        case .settings: "gearshape"
        }
    }
    /// The panel can open on it by itself. The library and the settings show only when they are asked for.
    var isHome: Bool { self == .commands || self == .history }

    private static let key = "terminalPanelPage", openKey = "terminalPanel", sortKey = "terminalCommandsNewest", allKey = "terminalHistoryAll"
    /// The page it opens on: the last one of those it may open on.
    static func home(_ d: UserDefaults = .standard) -> TermAside { d.string(forKey: key).flatMap(TermAside.init).flatMap { $0.isHome ? $0 : nil } ?? .commands }
    static func keep(home p: TermAside, _ d: UserDefaults = .standard) { if p.isHome { d.set(p.rawValue, forKey: key) } }
    /// As the person left it beside a terminal. Nil until they press the button: then it is open on a server and shut on this Mac.
    static var isOpen: Bool? { get { UserDefaults.standard.object(forKey: openKey) as? Bool } set { UserDefaults.standard.set(newValue, forKey: openKey) } }
    /// The commands: the latest saved first, or by name.
    static var newestFirst: Bool { get { UserDefaults.standard.bool(forKey: sortKey) } set { UserDefaults.standard.set(newValue, forKey: sortKey) } }
    /// The history: of every server, or of the one in front.
    static var everywhere: Bool { get { UserDefaults.standard.bool(forKey: allKey) } set { UserDefaults.standard.set(newValue, forKey: allKey) } }
}

/// Goes from page to page.
struct TermAsideWay: Equatable {
    private(set) var page: TermAside, home: TermAside
    /// What the settings took the place of. Nil: the panel was shut.
    private var under: TermAside?
    init(home: TermAside) { self.home = home.isHome ? home : .commands; page = self.home }

    /// The panel comes up, by itself or by its button.
    mutating func start() { page = home; under = nil }
    /// A tab was pressed.
    mutating func turn(to p: TermAside) {
        guard p != page else { return }
        under = p == .settings ? page : nil
        page = p
        if p.isHome { home = p }
    }
    /// The settings' key: to them, and pressed again back to what was there. Answers whether the panel is open after it.
    mutating func settings(open: Bool) -> Bool {
        guard open else { page = .settings; under = nil; return true }
        guard page == .settings else { turn(to: .settings); return true }
        guard let u = under else { return false }
        turn(to: u)
        return true
    }
}

/// Whether the panel stands beside the page.
struct TermAsideStand: Equatable {
    /// Beside a terminal, as the person left it; nil: they have not said.
    var chosen: Bool?
    /// Opened for the settings, or where there is no terminal: until it is shut or the page is another kind. Not remembered.
    var visit = false
    /// Screens are in front, and the one with the keyboard is on a server.
    var screens = false { didSet { if screens != oldValue { visit = false } } }
    var onServer = false

    private var usual: Bool { screens && (chosen ?? onServer) }
    var open: Bool { visit || usual }
    /// Answers whether `chosen` was changed, and is to be remembered.
    mutating func flip(visit asked: Bool = false) -> Bool {
        if !open {
            if asked || !screens { visit = true; return false }
            chosen = true
            return true
        }
        visit = false
        guard usual else { return false }
        chosen = false
        return true
    }
}

/// How wide the panel is. The person drags its edge; what they chose holds for every window and is never changed by a narrow one.
struct TermAsideWidth: Equatable {
    /// `least`: every page can still be read. `beside`: what the page keeps next to the panel; with less the panel lies over it.
    static let usual: CGFloat = 288, least: CGFloat = 276, most: CGFloat = 560, beside: CGFloat = 480, step: CGFloat = 16
    private static let key = "terminalPanelWidth"

    static func saved(_ d: UserDefaults = .standard) -> CGFloat {
        guard let n = d.object(forKey: key) as? NSNumber, n.doubleValue.isFinite else { return usual }
        return fit(CGFloat(n.doubleValue))
    }
    /// The usual one is not written down, so that it can change with a new version.
    static func save(_ w: CGFloat, _ d: UserDefaults = .standard) { if fit(w) == usual { d.removeObject(forKey: key) } else { d.set(Double(fit(w)), forKey: key) } }
    static func fit(_ w: CGFloat) -> CGFloat { min(max(w.rounded(), least), most) }

    /// It stands beside the page, or lies over it.
    var docks: Bool, width: CGFloat
    /// The widest it can be made here.
    var limit: CGFloat
    /// `room`: the page and the panel together, without what is between them.
    init(chosen: CGFloat, room: CGFloat) {
        docks = room - Self.least >= Self.beside
        limit = docks ? min(Self.most, room - Self.beside) : min(Self.most, max(0, room - 40))
        width = min(Self.fit(chosen), limit)
    }
    /// The edge was moved to the left by so much, from this width.
    func dragged(from start: CGFloat, by dx: CGFloat) -> CGFloat { min(Self.fit(start + dx), max(limit, 0)) }
}
