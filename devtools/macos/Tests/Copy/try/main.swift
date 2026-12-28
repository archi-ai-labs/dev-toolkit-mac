// The whole app under another name (run.sh beside this folder), to try the card after ⌘C.
//   (nothing)            the app itself, on the real clipboard
//   --live               made-up copies on a clipboard of its own; the card is checked and pressed from inside
//   --badges DIR         every card, light and dark, Vietnamese and English, drawn into files
//   --made-up-habits     settings as after a few weeks, for the pictures
//   --probe-tab …        a page into a file (DevTools.swift)
import AppKit
import ObjectiveC

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let look = UserDefaults.standard.string(forKey: "look") { app.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }

extension NSPasteboard { @objc class func ownBoard() -> NSPasteboard { NSPasteboard(name: .init("local.devtools.copy-trial")) } }

/// Every card on one sheet, large enough to look at.
@MainActor func badges(_ dir: URL) {
    for lang in Lang.allCases { for dark in [false, true] {
        Lang.override = lang
        let sheet = NSStackView()
        sheet.orientation = .vertical; sheet.alignment = .leading; sheet.spacing = 14
        sheet.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        var keep: [SelectionBadge] = []
        let nothing: () -> Void = {}
        let press = { (k: CopyKind) in ClipController.copyPart(k, act: nothing) }
        let small = [("speaker.wave.2", L("Listen", "Nghe")), ("doc.on.doc", L("Copy", "Chép")), ("arrow.up.left.and.arrow.down.right", L("More", "Xem thêm"))]
            .map { BadgePart(icon: BadgePart.symbol($0.0), title: $0.1, about: $0.1, outcome: "used", act: nothing) }
        let text = L("La réunion est reportée à jeudi après-midi.", "The meeting has moved to Thursday afternoon, please tell the others.")
        let lock = BadgeNote(symbol: "lock", head: CopySecret.dots)
        let all: [([BadgePart], BadgeNote)] = [
            ([], BadgeNote(symbol: CopyKind.plain.symbol, head: L("Buy milk and bread", "Dev Buddy"))),
            (ClipController.languageParts([.en, .zh, .ja, .ko, .fr]) { _ in }, BadgeNote(symbol: CopyKind.plain.symbol, head: L("Buy milk and bread", "Mai họp lúc 9 giờ, nhớ mang tài liệu"))),
            (small, BadgeNote(symbol: CopyKind.plain.symbol, head: text, result: .text(L("The meeting has moved to Thursday afternoon.", "Cuộc họp đã dời sang chiều thứ Năm, vui lòng báo cho những người khác.")))),
            (ClipController.languageParts([.en, .zh, .ja, .ko, .fr, .de, .es, .th, .id, .ru], current: .en) { _ in } + small.map { var p = $0; p.line = 9; return p },
             BadgeNote(symbol: CopyKind.plain.symbol, head: L("Buy milk and bread", "Mai họp lúc 9 giờ, nhớ mang tài liệu"), result: .text(L("牛乳とパンを買う", "Meeting at 9 tomorrow, remember to bring the documents")))),
            (Array(small.dropFirst()), BadgeNote(symbol: CopyKind.plain.symbol, head: "1767225600", result: .rows((SelectionDecode.decode("1767225600", disabled: [])?.rows ?? [])))),
            ([press(.mask)], lock), (ClipController.maskedParts(real: nothing), lock),
            ([press(.send)], BadgeNote(symbol: "doc", head: L("Report.pdf, Photo.png", "Báo cáo.pdf, Ảnh.png"))),
        ]
        for (parts, note) in all {
            let b = SelectionBadge(), v = b.picture(parts, note: note), size = v.frame.size
            keep.append(b)
            v.removeFromSuperview(); v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: size.width).isActive = true
            v.heightAnchor.constraint(equalToConstant: size.height).isActive = true
            sheet.addArrangedSubview(v)
        }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: sheet.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.backgroundColor = .windowBackgroundColor; w.contentView = sheet
        sheet.wantsLayer = true; sheet.layer?.backgroundColor = (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).cgColor
        sheet.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let k: CGFloat = 3, s = sheet.bounds.size
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * k), pixelsHigh: Int(s.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = s
        sheet.cacheDisplay(in: sheet.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("button-\(lang.rawValue)-\(dark ? "dark" : "light").png"))
    } }
}

@MainActor func live(_ d: AppDelegate) async {
    var bad = 0, slowest = 0.0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    let board = NSPasteboard.general, clip = d.clipController   // its own: the two were exchanged below
    guard board.name.rawValue == "local.devtools.copy-trial" else { print("this is the real clipboard: stopped"); exit(1) }
    Permissions.pretend = { _ in .ask }   // nothing is allowed: the button has to work like that
    @MainActor func badge() -> NSWindow? { NSApp.windows.first { String(describing: type(of: $0)).contains("BadgePanel") && $0.isVisible && $0.alphaValue > 0 } }
    @MainActor func parts() -> [NSView] {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return badge()?.contentView.map(all)?.filter { String(describing: type(of: $0)).contains("PartView") } ?? []
    }
    @MainActor func words() -> [String] { parts().flatMap { $0.subviews.flatMap(\.subviews) }.compactMap { ($0 as? NSTextField)?.stringValue } }   // the buttons
    /// What the card says above its buttons.
    @MainActor func says() -> [String] {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let own = Set(words())
        return (badge()?.contentView.map(all) ?? []).compactMap { ($0 as? NSTextField)?.stringValue }.filter { !own.contains($0) }
    }
    @MainActor func press(_ word: String) -> Bool {
        parts().first { $0.subviews.flatMap(\.subviews).contains { ($0 as? NSTextField)?.stringValue == word } }?.accessibilityPerformPress() ?? false
    }
    @MainActor func close() -> Bool { parts().first { $0.accessibilityLabel() == "Close" }?.accessibilityPerformPress() ?? false }
    var was: String?   // what the card before said: it may still be up
    @MainActor func copy(_ s: String, also: String? = nil) {
        was = says().first
        board.clearContents(); board.setString(s, forType: .string)
        if let also { board.setString("", forType: .init(also)) }
    }
    @MainActor func gone() async { for _ in 0..<200 where badge() != nil { await wait(0.1) } }
    /// Waits for the button; nil when none came in the time it would have taken.
    @MainActor func comes() async -> [String]? {
        let at = Date()
        for _ in 0..<14 { await wait(0.1); if badge() != nil, says().first != was { slowest = max(slowest, Date().timeIntervalSince(at)); return words() } }
        print("       none in \(String(format: "%.1f", Date().timeIntervalSince(at))) s, in front \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"), pointer \(NSEvent.mouseLocation)")
        return nil
    }

    /// A copy made while Dev Buddy is in front gets no button.
    @MainActor func away() async {
        d.closePopover(reason: "app"); NSApp.hide(nil)
        for _ in 0..<30 where NSApp.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { await wait(0.1) }
    }
    /// Clipboard › Settings, open. The page is freed some seconds after the panel closes.
    @MainActor func settings() async {
        d.show(via: "launch", home: true)
        for _ in 0..<50 { await wait(0.1); if d.loaded { break } }
        await wait(0.5); await page("(setTab('clipset'), clipLoad(), 1)"); await wait(0.6)
    }
    @MainActor @discardableResult func page(_ js: String) async -> String {
        do { return "\(try await d.web.evaluateJavaScript("String(\(js))") ?? "")" } catch { print("       page:", (error as NSError).userInfo["WKJavaScriptExceptionMessage"] ?? error); return "" }
    }
    for _ in 0..<40 where !d.loaded { await wait(0.1) }
    await wait(1)
    await away()
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    print("     in front:", NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")

    let english = "The meeting has moved to Thursday afternoon, please tell the others."
    copy(english)
    check(await comes() != nil && says().first == english, "English: what was copied is there at once")
    for _ in 0..<40 where words().isEmpty { await wait(0.1) }
    print("     under it:", says().dropFirst(), words())
    check(words() == ["Listen", "Copy", "More"] && says().count == 2 && says()[1] != english, "its translation under it, nothing pressed")
    check(badge()?.isKeyWindow == false && badge()?.canBecomeKey == false && NSApp.keyWindow == nil && !NSApp.isActive, "it does not take the keyboard")
    check(NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "the app in front stays in front")
    let from = Date(); await gone(); let stayed = Date().timeIntervalSince(from)
    check(stayed > 7 && stayed < 14, "left alone it goes by itself (\(String(format: "%.1f", stayed)) s)")

    copy("A second sentence that some other app writes twice for one copy.")
    check(await comes() != nil, "English again: it shows")
    await wait(1); let one = badge()?.frame
    copy("A second sentence that some other app writes twice for one copy."); await wait(0.8)
    check(badge()?.frame == one, "the same copy written twice: one card, where it was")

    let secret = "sk-ant-api03-" + String(repeating: "FAKEfake0123", count: 7) + "AA"
    copy(secret)
    check(await comes() == ["Mask"] && says() == [CopySecret.dots], "a made-up key: dots, and Mask")
    check(press("Mask"), "pressed"); await wait(0.3)
    let masked = board.string(forType: .string) ?? ""
    check(!masked.isEmpty && masked != secret && !masked.contains("FAKEfake0123FAKE"), "⌘V now pastes it masked")
    check(words() == ["Masked", "Use the real one"], "and the way back is beside it")
    await wait(0.8)
    let items = (clip.snapshot()["items"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
    check(items.first == secret && !items.contains(masked), "⌘⇧V keeps the real one, first")
    check(press("Use the real one"), "pressed"); await wait(0.2)
    check(board.string(forType: .string) == secret && badge() == nil, "the real one is back")

    copy("{\"name\": \"made up\", \"list\": [1, 2, 3], \"more\": {\"a\": true}}")
    check(await comes() == ["Copy", "More"] && says().count > 2, "JSON: what is in it, nothing opens by itself")
    let before = NSApp.windows.filter(\.isVisible).count
    check(press("More"), "pressed"); await wait(0.5)
    check(NSApp.windows.filter(\.isVisible).count >= before && NSApp.windows.contains { $0 is TranslatePanelWindow && $0.isVisible }, "the panel opens on it")
    NSApp.windows.filter { $0 is TranslatePanelWindow }.forEach { $0.orderOut(nil) }; await wait(0.3)

    copy("1767225600")
    check(await comes() == ["Copy", "More"] && says().contains { $0.contains("2026") }, "a timestamp: its date")

    var sent: [URL] = []
    clip.canSend = { true }; clip.onSend = { sent = $0 }   // nothing leaves this Mac
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("made up.txt")
    try? Data("x".utf8).write(to: file)
    was = says().first; board.clearContents(); board.writeObjects([file as NSURL])
    check(await comes() == ["Send"] && says() == ["made up.txt"], "a file: its name, and Send")
    check(press("Send") && sent.map(\.lastPathComponent) == ["made up.txt"], "it hands over that file")
    clip.canSend = { false }; await wait(0.3)
    was = says().first; board.clearContents(); board.writeObjects([FileManager.default.temporaryDirectory as NSURL])
    check(await comes() == [] && says().count == 1, "a file with nobody to send to: only its name")

    let own = "Cuộc họp đã dời sang chiều thứ Năm, nhớ báo mọi người nhé."
    copy(own)
    let langs = ["English", "Chinese", "Japanese", "Korean", "French"]
    check(await comes() == langs && says() == [own], "Vietnamese: what was copied, and a button for each language")
    await wait(0.6); check(says() == [own], "it is not translated by itself")
    check(press("English"), "pressed")
    for _ in 0..<60 where words().count != 8 { await wait(0.1) }
    print("     under it:", says().dropFirst(), words())
    check(words() == langs + ["Listen", "Copy", "More"] && says().first == own && says().last?.lowercased().contains("meeting") == true, "the English comes in the same card")
    let first = says().last
    check(press("Japanese"), "pressed"); await wait(0.1)
    for _ in 0..<60 where words().count != 8 { await wait(0.1) }
    print("     under it:", says().dropFirst())
    check(says().count == 2 && says().last != first && says().last?.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) } == true, "another language takes its place")
    check(press("More"), "pressed"); await wait(0.6)
    check(NSApp.windows.contains { $0 is TranslatePanelWindow && $0.isVisible }, "the panel goes on from there")
    NSApp.windows.filter { $0 is TranslatePanelWindow }.forEach { $0.orderOut(nil) }; await wait(0.3)

    for (what, text) in [("a name", "Dev Buddy"), ("a command", "git push origin main"), ("one word", "meeting")] {
        copy(text); check(await comes() == [] && says() == [text], "\(what): only what was copied")
    }
    for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
        copy("The quick brown fox jumps over the lazy dog today.", also: type)
        check(await comes() == nil, "marked \(type.split(separator: ".").last!): nothing")
    }

    // A window of the app under the resting pointer, like the buddy or the menu bar icon.
    let m = NSEvent.mouseLocation, under = NSPanel(contentRect: NSRect(x: m.x - 20, y: m.y - 20, width: 40, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    under.isReleasedWhenClosed = false; under.orderFrontRegardless()
    copy("Con trỏ đang nằm trên buddy"); check(await comes() == langs, "the pointer resting on a window of Dev Buddy: it still shows")
    under.orderOut(nil)
    copy("Fake!Pass2026"); check(await comes() == [] && says() == [CopySecret.dots], "a password alone: dots")
    let picture = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
    was = says().first; board.clearContents(); board.writeObjects([picture]); check(await comes() == [] && says().first?.hasPrefix("Picture") == true, "a picture: its size (\(says()))")

    for i in 0..<5 { copy("This is made up sentence number \(i) that nobody wants to translate."); check(await comes() != nil, "shown (\(i + 1))"); check(close(), "closed by hand"); await wait(0.2) }
    copy("This is one more made up sentence that nobody wants to translate.")
    check(await comes() == [] && says().count == 1, "closed five times: no translation by itself, only what was copied")
    let state = clip.snapshot()["copyButton"] as? [String: Any], apps = state?["apps"] as? [[String: Any]] ?? []
    check(apps.contains { ($0["rarer"] as? [String]) == ["Translate"] }, "and the settings say so")
    await settings()
    print("       ", apps.map { "\($0["id"] ?? "") \($0["rarer"] ?? "")" })
    await page("(document.querySelector('[data-copy-lang=de]').click(), document.querySelector('[data-copy-lang=fr]').click(), 1)"); await wait(0.4)
    let chosen = await page("[...document.querySelectorAll('[data-copy-lang][aria-pressed=true]')].map(b => b.dataset.copyLang)")
    check(chosen == "en,zh,ja,ko,de", "languages are chosen on the page (\(chosen))")
    let row = await page("$('#copyCard').textContent")
    check(row.contains("shows less often"), "on the page too")
    await page("(document.querySelector('[data-copy-app]').click(), 1)"); await wait(0.5); await away()
    copy("{\"other\": \"made up\", \"list\": [4, 5]}")
    check(await comes() == nil, "switched off for the app: nothing")
    await settings(); await page("(document.querySelector('[data-copy-app]').click(), 1)"); await wait(0.5); await away()
    copy("{\"third\": \"made up\", \"list\": [6, 7]}")
    check(await comes() != nil, "switched on again: it shows")
    await settings(); await page("(document.querySelector('[data-copy-on]').click(), 1)"); await wait(0.5); await away()
    copy("{\"fourth\": \"made up\", \"list\": [8, 9]}")
    check(await comes() == nil, "switched off everywhere: nothing")

    // The terminal's shortcut.
    let wasFront = NSWorkspace.shared.frontmostApplication?.processIdentifier
    d.toggleTerminal(); await wait(1.2)
    let term = NSApp.windows.compactMap { $0 as? TermWindow }.first
    check(term?.isKeyWindow == true && term?.sessions.count == 1 && term?.current?.pty != nil, "the terminal comes up with a shell ready")
    print("       active \(NSApp.isActive), key \(term?.isKeyWindow ?? false), shown \(term?.isVisible ?? false), screens \(term?.sessions.count ?? -1), idle \(Int(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown))) s")
    d.toggleTerminal(); await wait(0.8)
    check(term?.isVisible == false && TermWindow.isOpen && term?.current?.ended == nil, "pressed again it is hidden, its shell runs on")
    check(NSWorkspace.shared.frontmostApplication?.processIdentifier == wasFront, "and the app before it is in front")
    d.toggleTerminal(); await wait(0.8)
    check(term?.isKeyWindow == true && term?.sessions.count == 1, "once more: the same terminal")
    term?.close(); await wait(0.3)
    board.releaseGlobally()
    print("     slowest to show: \(String(format: "%.1f", slowest)) s")
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}

if let i = args.firstIndex(of: "--badges") {
    MainActor.assumeIsolated { badges(URL(fileURLWithPath: args[i + 1])) }; exit(0)
}
if args.contains("--made-up-habits") {
    let m = CopyMemory(defaults: .standard)
    m.keep(CopyHabit(ignored: 8), .translate, "com.apple.TextEdit"); m.keep(CopyHabit(), .translate, "com.apple.Safari"); m.set("com.apple.Notes", on: false)
    UserDefaults.standard.synchronize(); exit(0)
}
if args.contains("--live") {   // before the app looks at the clipboard for the first time
    method_exchangeImplementations(class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general))!, class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.ownBoard))!)
}
let delegate = AppDelegate()
app.delegate = delegate
if args.contains("--live") { Task { @MainActor in await live(delegate) } }
app.run()
