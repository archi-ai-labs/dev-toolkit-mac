import AppKit

/// The keys of the terminal, as they are shown to the person. What they do is in `TermWindow.shortcut`.
enum TermKeys {
    struct Line { var keys: [String], says: String }
    struct Part { var name: String, icon: String, lines: [Line] }

    static var all: [Part] {
        func l(_ keys: String, _ en: String, _ vi: String) -> Line { Line(keys: keys.split(separator: " ").map(String.init), says: L(en, vi)) }
        return [
            Part(name: L("Tabs", "Tab"), icon: "macwindow", lines: [
                l("⌘T", "New tab", "Tab mới"), l("⌘W", "Close the screen or tab", "Đóng màn hoặc tab"), l("⇧⌘T", "Open the closed tab again", "Mở lại tab vừa đóng"),
                l("⌘1–9", "Go to a tab", "Tới tab theo số"), l("⌃⇥", "Next tab", "Tab kế tiếp")]),
            Part(name: L("Several screens", "Nhiều màn"), icon: "rectangle.split.2x1", lines: [
                l("⌘D", "One more of the same", "Thêm màn cùng loại"), l("⇧⌘D", "Choose one to add", "Chọn server để thêm"), l("⌥⌘←→↑↓", "Go to another screen", "Sang màn khác"),
                l("⌥⇧⌘←→", "Move the screen", "Đổi chỗ màn"), l("⇧⌘↩", "One over the whole tab", "Phóng to một màn"), l("⇧⌘I", "Type in all", "Gõ mọi màn")]),
            Part(name: L("Commands and servers", "Lệnh và server"), icon: "star", lines: [
                l("⌘J", "Show or hide Commands", "Mở hoặc ẩn bảng Lệnh"), l("⌥⌘1–9", "My command by number", "Lệnh của tôi theo số"), l("⇧⌘L", "View log", "Xem log"),
                l("⇧⌘S", "Files of this server", "File của server này")]),
            Part(name: L("In a screen", "Trong màn"), icon: "text.alignleft", lines: [
                l("⌘F", "Find", "Tìm"), l("⌘G ⇧⌘G", "Next, previous", "Kết quả sau, trước"), l("⌘K", "Clear", "Xoá sạch màn"),
                l("⌘+ ⌘−", "Larger, smaller", "Chữ to, nhỏ"), l("⌘0", "Usual size", "Cỡ chữ gốc")]),
            Part(name: L("Window", "Cửa sổ"), icon: "gearshape", lines: [
                l("⌃⌘F", "Full screen", "Toàn màn hình"), l("⌘\\", "List of screens", "Danh sách màn"), l("⌘,", "Settings", "Cài đặt"), l("⌘/", "This page", "Bảng phím tắt này")]),
        ]
    }
}

/// All the keys on one page.
final class TermKeysSheet: TermSheet {
    private static let size = NSSize(width: 720, height: 482)
    private var shut: FormButton!

    init(_ look: FormLook) {
        super.init(look, L("Shortcuts", "Phím tắt"))
        let page = TermKeysPage(look)
        page.frame.size = Self.size
        page.wantsLayer = true
        page.layer?.backgroundColor = look.shade(look.dark ? 0.04 : 0).cgColor
        page.layer?.cornerRadius = min(look.corner, 16); page.layer?.borderWidth = 1; page.layer?.borderColor = look.shade(0.2).cgColor
        shut = FormButton("", .link, look, icon: "xmark") { [weak self] in self?.finish() }
        shut.setAccessibilityLabel(L("Close", "Đóng")); shut.toolTip = L("Close", "Đóng") + "  esc"
        shut.frame = NSRect(x: Self.size.width - 46, y: 18, width: 28, height: 26)
        page.addSubview(shut)
        setContentSize(Self.size)
        contentView = page
    }
    override func focusFirst() { _ = makeFirstResponder(shut) }
    override func go() { finish() }
    override func cancelOperation(_ sender: Any?) { finish() }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .shift, .control, .option]) == .command, ["/", "w"].contains(e.charactersIgnoringModifiers) { finish(); return true }
        return super.performKeyEquivalent(with: e)
    }
}

private final class TermKeysPage: NSView {
    private let look: FormLook
    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel(TermKeys.all.map { p in p.name + ": " + p.lines.map { $0.says + " " + $0.keys.joined(separator: ", ") }.joined(separator: "; ") }.joined(separator: ". "))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        look.words(L("Shortcuts", "Phím tắt"), 17, .semibold, look.ink).draw(at: NSPoint(x: 24, y: 20))
        let all = TermKeys.all, gap: CGFloat = 36, w = (bounds.width - 48 - gap) / 2
        for (i, side) in [all.prefix(2), all.dropFirst(2)].enumerated() {
            var y: CGFloat = 60
            for p in side { y = draw(p, x: 24 + CGFloat(i) * (w + gap), y: y, width: w) + 16 }
        }
    }
    private func draw(_ p: TermKeys.Part, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        look.put(p.icon, 12, look.quiet, in: NSRect(x: x, y: y, width: 18, height: 18))
        look.words(p.name, 13, .semibold, look.ink).draw(at: NSPoint(x: x + 24, y: y))
        var y = y + 24
        for l in p.lines {
            var right = x + width
            for k in l.keys.reversed() {
                let t = look.words(k, 12, .medium, look.ink), box = NSRect(x: right - t.size().width - 12, y: y + 1, width: t.size().width + 12, height: 19)
                look.shade(0.1).setFill(); NSBezierPath(roundedRect: box, xRadius: min(look.small, 5), yRadius: min(look.small, 5)).fill()
                t.draw(at: NSPoint(x: box.minX + 6, y: (box.midY - t.size().height / 2).rounded()))
                right = box.minX - 5
            }
            let s = look.words(l.says, 12.5, .regular, look.quiet)
            s.draw(in: NSRect(x: x + 24, y: (y + 10.5 - s.size().height / 2).rounded(), width: right - x - 30, height: 18))
            y += 23
        }
        return y
    }
}
