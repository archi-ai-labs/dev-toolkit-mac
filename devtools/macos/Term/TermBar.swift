import AppKit

/// The Terminal menu in the menu bar: every key of `TermKeys` with its name, there while the terminal is in front.
/// The keys themselves are taken by the window before the menu sees them, so nothing runs twice.
@MainActor
enum TermBar {
    private static let mark = NSUserInterfaceItemIdentifier("terminal")

    static func show(for w: TermWindow) {
        hide()
        let item = NSMenuItem(title: "Terminal", action: nil, keyEquivalent: ""), menu = NSMenu(title: "Terminal")
        item.identifier = mark; item.submenu = menu
        for p in TermKeys.all {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for a in p.lines.flatMap({ $0.acts + $0.more }) {
                let k = TermKeys.key(a), i = NSMenuItem(title: TermKeys.name(a), action: #selector(TermWindow.pickFromBar(_:)), keyEquivalent: k.char)
                i.keyEquivalentModifierMask = k.mods; i.target = w; i.representedObject = a.rawValue
                menu.addItem(i)
            }
        }
        NSApp.mainMenu?.addItem(item)
    }
    static func hide() { if let m = NSApp.mainMenu { for i in m.items where i.identifier == mark { m.removeItem(i) } } }
}
