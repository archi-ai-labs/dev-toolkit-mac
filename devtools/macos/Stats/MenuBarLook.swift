import Foundation

/// What Dev Buddy's item in the menu bar shows (Personal › Menu bar): which parts, behind which icon, in which style.
/// The order of the parts is fixed.
struct MenuBarLook: Equatable {
    enum Part: String, CaseIterable { case mac, claude, wait, net, disk }
    /// `hug`: braces around the parts. `lead`: braces before them. `face`: the user's own buddy. `none`: parts only.
    enum Icon: String { case hug, lead, face, none }
    enum Style: String { case num, bar, short }

    private(set) var parts: [Part]
    private(set) var icon: Icon
    var style: Style

    /// With nothing to show the icon always stays, so there is something to press.
    init(_ parts: [Part], _ icon: Icon = .hug, _ style: Style = .num) {
        self.parts = Part.allCases.filter(parts.contains)
        self.icon = parts.isEmpty && icon == .none ? .hug : icon
        self.style = style
    }

    func with(_ part: Part, _ on: Bool) -> MenuBarLook { MenuBarLook(parts.filter { $0 != part } + (on ? [part] : []), icon, style) }
    func has(_ p: Part...) -> Bool { parts.contains(where: p.contains) }

    /// The ready-made ones, in the order of the page. The first is how it comes.
    static let sets: [(id: String, look: MenuBarLook)] = [
        ("now", MenuBarLook([.mac, .claude])), ("icon", MenuBarLook([])), ("short", MenuBarLook([.mac, .claude], .lead, .short)),
        ("bar", MenuBarLook([.mac, .claude], .hug, .bar)), ("claude", MenuBarLook([.claude, .wait], .face)), ("full", MenuBarLook([.mac, .net, .disk], .none)),
    ]
    var set: String? { Self.sets.first { $0.look == self }?.id }

    // MARK: Kept

    static let key = "menuBarLook"
    /// The two switches of the right-click menu until 1.29. Read once, so what was hidden stays hidden.
    static let oldStats = "showStatsInMenuBar", oldQuota = "showClaudeQuotaInMenuBar"

    static func load(_ d: UserDefaults = .standard) -> MenuBarLook {
        if let v = d.dictionary(forKey: key) {
            return MenuBarLook((v["parts"] as? [String] ?? []).compactMap(Part.init), (v["icon"] as? String).flatMap(Icon.init) ?? .hug, (v["style"] as? String).flatMap(Style.init) ?? .num)
        }
        let on = { (k: String) in d.object(forKey: k) as? Bool ?? true }
        return MenuBarLook((on(oldStats) ? [.mac] : []) + (on(oldQuota) ? [.claude] : []))
    }
    func save(_ d: UserDefaults = .standard) {
        d.set(["parts": parts.map(\.rawValue), "icon": icon.rawValue, "style": style.rawValue], forKey: Self.key)
        d.removeObject(forKey: Self.oldStats); d.removeObject(forKey: Self.oldQuota)
    }
}
