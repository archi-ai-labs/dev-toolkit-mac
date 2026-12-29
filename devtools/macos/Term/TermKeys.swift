import AppKit

/// Everything in the terminal's window that has a key.
enum TermAct: String, CaseIterable {
    case newTab, close, reopen, nextTab, previousTab
    case split, splitChoose, left, right, up, down, moveLeft, moveRight, big, together
    case commands, save, log, files
    case find, next, previous, clear, larger, smaller, usual, again
    case full, side, settings, keys, minimize, shut
}

/// The one list of the terminal's keys. The window looks up what was pressed here; the page of keys, the Terminal menu, the
/// buttons' tips and the lists take their words and signs from it. All have Cmd in them (or are Ctrl-Tab), so the shell loses none.
enum TermKeys {
    struct Key: Equatable {
        var mods: NSEvent.ModifierFlags, char: String
        /// Other letters the same key gives, with Shift or on another keyboard.
        var also: [String] = []
        /// For keys that are known by their place and not by a letter.
        var code: UInt16?

        func fits(_ m: NSEvent.ModifierFlags, _ c: String, _ k: UInt16) -> Bool { m == mods && (code.map { $0 == k } ?? (c == char || also.contains(c))) }
        var signs: String { [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")].filter { mods.contains($0.0) }.map(\.1).joined() }
        var sign: String { ["\t": "⇥", "\r": "↩", "\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→", "-": "−"][char] ?? char.uppercased() }
        var label: String { signs + sign }
    }
    /// The sign of typing in all screens, wherever it shows.
    static let broadcast = "dot.radiowaves.left.and.right"
    /// The sign of a tab's place: the first nine have one, and 9 is the last.
    static func tab(_ i: Int, of n: Int) -> String { i < 8 ? "⌘\(i + 1)" : i == n - 1 ? "⌘9" : "" }
    enum Stroke: Equatable { case act(TermAct), tab(Int) }

    static func key(_ a: TermAct) -> Key {
        func c(_ s: String) -> Key { Key(mods: .command, char: s) }
        func sc(_ s: String) -> Key { Key(mods: [.command, .shift], char: s) }
        func arrow(_ s: String, _ code: UInt16, _ more: NSEvent.ModifierFlags = []) -> Key { Key(mods: [.command, .option, more], char: s, code: code) }
        return switch a {
        case .newTab: c("t")
        case .close: c("w")
        case .reopen: sc("t")
        case .nextTab: Key(mods: .control, char: "\t", code: 48)
        case .previousTab: Key(mods: [.control, .shift], char: "\t", code: 48)
        case .split: c("d")
        case .splitChoose: sc("d")
        case .left: arrow("\u{F702}", 123)
        case .right: arrow("\u{F703}", 124)
        case .up: arrow("\u{F700}", 126)
        case .down: arrow("\u{F701}", 125)
        case .moveLeft: arrow("\u{F702}", 123, .shift)
        case .moveRight: arrow("\u{F703}", 124, .shift)
        case .big: Key(mods: [.command, .shift], char: "\r", code: 36)
        case .together: c("b")
        case .commands: c("j")
        case .save: c("s")
        case .log: sc("l")
        case .files: sc("s")
        case .find: c("f")
        case .next: c("g")
        case .previous: sc("g")
        case .clear: c("k")
        case .larger: Key(mods: .command, char: "+", also: ["="])
        case .smaller: c("-")
        case .usual: c("0")
        case .again: c("r")
        case .full: Key(mods: [.command, .control], char: "f")
        case .side: c("\\")
        case .settings: c(",")
        case .keys: c("/")
        case .minimize: c("m")
        case .shut: c("q")
        }
    }
    /// A second way, for hands that know it from other programs.
    private static let second: [(TermAct, Key)] = [
        (.nextTab, Key(mods: [.command, .shift], char: "]", also: ["}"])), (.previousTab, Key(mods: [.command, .shift], char: "[", also: ["{"])),
        (.commands, Key(mods: [.command, .shift], char: "\\", also: ["|"])), (.larger, Key(mods: [.command, .shift], char: "+", also: ["="])),
        (.together, Key(mods: [.command, .shift], char: "i")),
    ]
    static func label(_ a: TermAct) -> String { key(a).label }

    /// What a key does here. nil: it is not ours, and goes on to the terminal.
    static func stroke(_ mods: NSEvent.ModifierFlags, _ char: String, _ code: UInt16) -> Stroke? {
        let m = mods.intersection([.command, .shift, .control, .option]), c = char.lowercased()
        if let a = TermAct.allCases.first(where: { key($0).fits(m, c, code) }) ?? second.first(where: { $0.1.fits(m, c, code) })?.0 { return .act(a) }
        guard m == .command, let n = Int(c), (1...9).contains(n) else { return nil }
        return .tab(n)
    }

    static func name(_ a: TermAct) -> String {
        switch a {
        case .newTab: L("New tab", "Tab mới")
        case .close: L("Close the screen or tab", "Đóng màn hoặc tab")
        case .reopen: L("Open the closed tab again", "Mở lại tab vừa đóng")
        case .nextTab: L("Next tab", "Tab kế tiếp")
        case .previousTab: L("Previous tab", "Tab trước")
        case .split: L("One more of the same", "Thêm màn cùng loại")
        case .splitChoose: L("Choose one to add", "Chọn server để thêm")
        case .left: L("Screen on the left", "Sang màn bên trái")
        case .right: L("Screen on the right", "Sang màn bên phải")
        case .up: L("Screen above", "Lên màn phía trên")
        case .down: L("Screen below", "Xuống màn phía dưới")
        case .moveLeft: L("Move the screen left", "Dời màn sang trái")
        case .moveRight: L("Move the screen right", "Dời màn sang phải")
        case .big: L("One over the whole tab", "Phóng to một màn")
        case .together: L("Type in all (broadcast)", "Gõ vào mọi màn (broadcast)")
        case .commands: L("Commands and history", "Lệnh và lịch sử")
        case .save: L("Save as a command", "Lưu thành lệnh")
        case .log: L("View log", "Xem log")
        case .files: L("Files of this server", "File của server này")
        case .find: L("Find", "Tìm")
        case .next: L("Next match", "Kết quả sau")
        case .previous: L("Previous match", "Kết quả trước")
        case .clear: L("Clear", "Xoá sạch màn")
        case .larger: L("Larger letters", "Chữ to hơn")
        case .smaller: L("Smaller letters", "Chữ nhỏ hơn")
        case .usual: L("Usual size", "Cỡ chữ gốc")
        case .again: L("Read the files again", "Tải lại danh sách file")
        case .full: L("Full screen", "Toàn màn hình")
        case .side: L("List of screens", "Danh sách màn")
        case .settings: L("Settings", "Cài đặt")
        case .keys: L("Shortcuts", "Phím tắt")
        case .minimize: L("Minimize", "Thu xuống Dock")
        case .shut: L("Close the window", "Đóng cửa sổ")
        }
    }

    /// `acts`: on one line of the page. `more`: in the menu only.
    struct Line { var acts: [TermAct], keys: [String], says: String, more: [TermAct] = [] }
    struct Part { var name: String, icon: String, lines: [Line] }

    static var all: [Part] {
        func l(_ a: TermAct..., more: [TermAct] = [], says: String? = nil) -> Line {
            let k = a.map(key), arrows = k.count > 1 && k.allSatisfy { $0.mods == k[0].mods && $0.char.unicodeScalars.first!.value >= 0xF700 }
            return Line(acts: a, keys: arrows ? [k[0].signs + k.map(\.sign).joined()] : k.map(\.label), says: says ?? name(a[0]), more: more)
        }
        func n(_ signs: String, _ says: String) -> Line { Line(acts: [], keys: [signs + "1–9"], says: says) }
        return [
            Part(name: L("Tabs", "Tab"), icon: "macwindow", lines: [
                l(.newTab), l(.close), l(.reopen), n("⌘", L("Go to a tab", "Tới tab theo số")), l(.nextTab, more: [.previousTab])]),
            Part(name: L("Several screens", "Nhiều màn"), icon: "rectangle.split.2x1", lines: [
                l(.split), l(.splitChoose), l(.left, .right, .up, .down, says: L("Go to another screen", "Sang màn khác")),
                l(.moveLeft, .moveRight, says: L("Move the screen", "Đổi chỗ màn")), l(.big), l(.together)]),
            Part(name: L("Commands and servers", "Lệnh và server"), icon: "star", lines: [
                l(.commands), l(.save), l(.log), l(.files, more: [.again])]),
            Part(name: L("In a screen", "Trong màn"), icon: "text.alignleft", lines: [
                l(.find), l(.next, .previous, says: L("Next, previous", "Kết quả sau, trước")), l(.clear),
                l(.larger, .smaller, says: L("Larger, smaller", "Chữ to, nhỏ")), l(.usual)]),
            Part(name: L("Window", "Cửa sổ"), icon: "gearshape", lines: [
                l(.full), l(.side), l(.settings), l(.keys, more: [.minimize, .shut])]),
        ]
    }
}
