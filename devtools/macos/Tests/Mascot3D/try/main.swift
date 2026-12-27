// The solid characters on their own, with the app's real window and movement (BuddyView), to try it beside the installed app.
// Click it for the next mood, right-click for the menu. Nothing is kept, and Dev Buddy is not touched.
import AppKit

final class Try: NSObject {
    let panel = BuddyPanel(), view = BuddyView(frame: CGRect(origin: .zero, size: BuddyArt.size))
    var next = 0
    static let named: [(Mood?, String)] = [(nil, L("By itself (follows the pointer)", "Tự nhiên (nhìn theo con trỏ)")), (.happy, L("Happy", "Vui")), (.reading, L("Reading", "Đọc sách")), (.thinking, L("Thinking", "Suy nghĩ")),
                                         (.talking, L("Talking", "Nói chuyện")), (.surprised, L("Surprised", "Ngạc nhiên")), (.annoyed, L("Annoyed", "Khó chịu")), (.worried, L("Worried", "Lo lắng")), (.sleepy, L("Asleep", "Ngủ"))]
    override init() {
        super.init()
        let area = NSScreen.main!.visibleFrame
        panel.contentView = view; view.look = BuddyLook(character: CommandLine.arguments.dropFirst().first.flatMap(BuddyCharacter.init) ?? .cat3d)
        panel.setFrameOrigin(CGPoint(x: area.maxX - 420, y: area.minY + 8))
        view.onPoke = { [unowned self] in next = (next + 1) % Self.named.count; view.mood = Self.named[next].0 }
        view.onMenu = { [unowned self] e in NSMenu.popUpContextMenu(menu(), with: e, for: view) }
        panel.orderFrontRegardless(); view.setTicking(true)
    }
    func menu() -> NSMenu {
        let m = NSMenu()
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String { m.addItem(withTitle: L("Trial \(v)", "Bản chạy thử \(v)"), action: nil, keyEquivalent: ""); m.addItem(.separator()) }
        func add(_ title: String, on: Bool = false, _ go: @escaping () -> Void) {
            let i = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: ""); i.target = self; i.representedObject = go; i.state = on ? .on : .off; m.addItem(i)
        }
        for c in [BuddyCharacter.cat3d, .troll, .cat] { add(c.name, on: view.look.character == c) { [unowned self] in view.look = BuddyLook(character: c, tint: view.look.tint) } }
        m.addItem(.separator())
        for t in BuddyArt.tints { add(L("Color \(t + 1)", "Màu \(t + 1)"), on: view.look.tint == t) { [unowned self] in view.look = BuddyLook(character: view.look.character, tint: t) } }
        m.addItem(.separator())
        for (i, n) in Self.named.enumerated() { add(n.1, on: view.mood == n.0) { [unowned self] in next = i; view.mood = n.0 } }
        add(L("Make it angry (the troll strikes the pointer)", "Chọc giận (troll bắn tia sét vào chuột)")) { [unowned self] in view.mood = nil; view.anger(for: 2.2) }
        add(L("Pull-ups and a drink", "Hít xà rồi uống nước")) { [unowned self] in view.mood = nil; view.workout() }
        m.addItem(.separator())
        add(L("Close", "Đóng")) { NSApp.terminate(nil) }
        return m
    }
    @objc func run(_ i: NSMenuItem) { (i.representedObject as? () -> Void)?() }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let shown = Try()
app.run()
