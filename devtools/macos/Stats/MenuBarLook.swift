import Foundation

/// A click on the item while the panel is open. macOS shuts the panel as the button goes down; the click counts as it comes up,
/// and with a slow press (or over screen sharing) the panel is gone by then, so the same click would open it again.
enum IconPress {
    /// `closing`: when the panel last began to shut. `pressed`: when the button went down. Both in seconds of uptime.
    /// A little slack, as the two clocks are read a moment apart.
    static func shutThePanel(closing: Double?, pressed: Double) -> Bool { closing.map { $0 >= pressed - 0.05 } ?? false }
}

/// What Dev Buddy's item in the menu bar shows (Personal › Menu bar): an icon, and the parts beside it, each in a style of
/// its own. Any mix works. The order of the parts is fixed.
struct MenuBarLook: Equatable {
    enum Part: String, CaseIterable {
        case mac, claude, wait, net, disk
        /// The styles this part can be drawn in. A network speed has no full mark, so it has no bar. Blocks are for what this
        /// Mac fills up: Claude's week stays a bar, so the two never look alike.
        var styles: [Style] { switch self { case .net: [.num, .short]; case .mac, .disk: [.num, .bar, .block, .short]; case .claude, .wait: [.num, .bar, .short] } }
    }
    /// `hug`: braces around the parts. `lead`: braces before them. `face`: the user's own buddy. `none`: parts only; with no
    /// part to show either, the drawing falls back to the braces, so there is always something to press.
    enum Icon: String, CaseIterable { case hug, lead, face, none }
    enum Style: String { case num, bar, block, short }

    /// The parts that show, and how.
    private(set) var styles: [Part: Style] = [:]
    var icon: Icon
    /// The percent written beside a bar or blocks. On unless switched off: a bar alone is hard to read.
    var numbers = true

    init(_ styles: [Part: Style], _ icon: Icon = .hug) {
        self.icon = icon
        for (p, s) in styles { set(p, s) }
    }
    init(_ parts: [Part], _ icon: Icon = .hug, _ style: Style = .num) { self.init(Dictionary(parts.map { ($0, style) }) { a, _ in a }, icon) }

    var parts: [Part] { Part.allCases.filter { styles[$0] != nil } }
    /// nil hides the part. A style it does not have becomes the nearest one: a bar for blocks, else the plain one.
    mutating func set(_ p: Part, _ s: Style?) { styles[p] = s.map { p.styles.contains($0) ? $0 : $0 == .block && p.styles.contains(.bar) ? .bar : .num } }
    func has(_ p: Part...) -> Bool { p.contains { styles[$0] != nil } }

    /// The ready-made ones, in the order of the page. The first is how it comes.
    static let sets: [(id: String, look: MenuBarLook)] = [
        ("now", MenuBarLook([.mac, .claude])), ("icon", MenuBarLook([])), ("short", MenuBarLook([.mac, .claude], .lead, .short)),
        ("bar", MenuBarLook([.mac, .claude], .hug, .bar)), ("block", MenuBarLook([.mac, .claude], .hug, .block)), ("claude", MenuBarLook([.claude, .wait], .face)), ("full", MenuBarLook([.mac, .net, .disk], .none)),
    ]

    // MARK: Kept

    static let key = "menuBarLook"
    /// The two switches of the right-click menu until 1.29. Read once, so what was hidden stays hidden.
    static let oldStats = "showStatsInMenuBar", oldQuota = "showClaudeQuotaInMenuBar"

    static func load(_ d: UserDefaults = .standard) -> MenuBarLook {
        if let v = d.dictionary(forKey: key) {
            // Until each part had a style of its own, one `style` was kept for all of them.
            let own = v["styles"] as? [String: Any] ?? [:], all = v["style"] as? String
            let parts = (v["parts"] as? [String] ?? []).compactMap(Part.init)
            var look = MenuBarLook(Dictionary(parts.map { ($0, (own[$0.rawValue] as? String ?? all).flatMap(Style.init) ?? .num) }) { a, _ in a }, (v["icon"] as? String).flatMap(Icon.init) ?? .hug)
            look.numbers = v["numbers"] as? Bool ?? true
            return look
        }
        let on = { (k: String) in d.object(forKey: k) as? Bool ?? true }
        return MenuBarLook((on(oldStats) ? [.mac] : []) + (on(oldQuota) ? [.claude] : []))
    }
    func save(_ d: UserDefaults = .standard) {
        d.set(["parts": parts.map(\.rawValue), "icon": icon.rawValue, "numbers": numbers, "styles": Dictionary(uniqueKeysWithValues: styles.map { ($0.rawValue, $1.rawValue) })], forKey: Self.key)
        d.removeObject(forKey: Self.oldStats); d.removeObject(forKey: Self.oldQuota)
    }
}
