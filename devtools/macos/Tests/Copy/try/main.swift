// The whole app under another name (run.sh beside this folder), to try the button after ⌘C.
//   (nothing)            the app itself, on the real clipboard
//   --live               made-up copies on a clipboard of its own; the button is checked and pressed from inside
//   --badges DIR         every button, light and dark, Vietnamese and English, drawn into files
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

/// All of them on one sheet, large enough to look at.
@MainActor func badges(_ dir: URL) {
    for lang in Lang.allCases { for dark in [false, true] {
        Lang.override = lang
        let sheet = NSStackView()
        sheet.orientation = .vertical; sheet.alignment = .leading; sheet.spacing = 14
        sheet.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        var keep: [SelectionBadge] = []
        let nothing: () -> Void = {}
        let all = CopyKind.allCases.map { [ClipController.copyPart($0, act: nothing)] } + [ClipController.maskedParts(real: nothing)]
        for parts in all {
            let b = SelectionBadge(), v = b.picture(parts), size = v.frame.size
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
    @MainActor func words() -> [String] { parts().flatMap { $0.subviews.flatMap(\.subviews) }.compactMap { ($0 as? NSTextField)?.stringValue } }
    @MainActor func press(_ word: String) -> Bool {
        parts().first { $0.subviews.flatMap(\.subviews).contains { ($0 as? NSTextField)?.stringValue == word } }?.accessibilityPerformPress() ?? false
    }
    func copy(_ s: String, also: String? = nil) {
        board.clearContents(); board.setString(s, forType: .string)
        if let also { board.setString("", forType: .init(also)) }
    }
    @MainActor func gone() async { for _ in 0..<50 where badge() != nil { await wait(0.1) } }
    /// Waits for the button; nil when none came in the time it would have taken.
    @MainActor func comes() async -> [String]? {
        let at = Date()
        for _ in 0..<14 { await wait(0.1); if badge() != nil { slowest = max(slowest, Date().timeIntervalSince(at)); return words() } }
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

    func why() { let m = NSEvent.mouseLocation; print("     key", NSApp.keyWindow as Any, "active", NSApp.isActive, "recorded", (clip.snapshot()["items"] as? [Any])?.count ?? -1, "under the pointer", NSApp.windows.filter { $0.isVisible && NSMouseInRect(m, $0.frame, false) }.map { "\(type(of: $0)) \($0.ignoresMouseEvents) \($0.alphaValue)" }) }
    copy("The meeting has moved to Thursday afternoon, please tell the others.")
    check(await comes() == ["Translate"], "English: Translate")
    if bad > 0 { why(); exit(1) }   // the rest would only say the same
    check(badge()?.isKeyWindow == false && badge()?.canBecomeKey == false && NSApp.keyWindow == nil && !NSApp.isActive, "it does not take the keyboard")
    check(NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "the app in front stays in front")
    let from = Date(); await gone(); let stayed = Date().timeIntervalSince(from)
    check(stayed > 1.5 && stayed < 3.2, "left alone it goes by itself (\(String(format: "%.1f", stayed)) s)")

    copy("A second sentence that some other app writes twice for one copy.")
    check(await comes() != nil, "English again: it shows")
    let one = badge()?.frame
    copy("A second sentence that some other app writes twice for one copy."); await wait(0.8)
    check(badge()?.frame == one, "the same copy written twice: one button, where it was")
    await gone()

    let secret = "sk-ant-api03-" + String(repeating: "FAKEfake0123", count: 7) + "AA"
    copy(secret)
    check(await comes() == ["Mask"], "a made-up key: Mask")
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
    check(await comes() == ["Decode"], "JSON: Decode, and nothing opens by itself")
    let before = NSApp.windows.filter(\.isVisible).count
    check(press("Decode"), "pressed"); await wait(0.5)
    check(NSApp.windows.filter(\.isVisible).count >= before && NSApp.windows.contains { $0 is TranslatePanelWindow && $0.isVisible }, "the panel opens on it")
    NSApp.windows.filter { $0 is TranslatePanelWindow }.forEach { $0.orderOut(nil) }; await wait(0.3)

    copy("1767225600")
    check(await comes() == ["Decode"], "a timestamp: Decode")
    await gone()

    var sent: [URL] = []
    clip.canSend = { true }; clip.onSend = { sent = $0 }   // nothing leaves this Mac
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("made up.txt")
    try? Data("x".utf8).write(to: file)
    board.clearContents(); board.writeObjects([file as NSURL])
    check(await comes() == ["Send"], "a file: Send")
    check(press("Send") && sent.map(\.lastPathComponent) == ["made up.txt"], "it hands over that file")
    clip.canSend = { false }; await wait(0.3)
    board.clearContents(); board.writeObjects([FileManager.default.temporaryDirectory as NSURL])
    check(await comes() == nil, "a file with nobody to send to: nothing")

    for (what, text) in [("Vietnamese", "Cuộc họp đã dời sang chiều thứ Năm, nhớ báo mọi người nhé."), ("a name", "Dev Buddy"), ("a command", "git push origin main"), ("one word", "meeting")] {
        copy(text); check(await comes() == nil, "\(what): nothing")
    }
    for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
        copy("The quick brown fox jumps over the lazy dog today.", also: type)
        check(await comes() == nil, "marked \(type.split(separator: ".").last!): nothing")
    }

    // English was left alone twice so far; three more make it rarer.
    for i in 0..<3 { copy("This is made up sentence number \(i) that nobody wants to translate."); check(await comes() != nil, "ignored again (\(i + 3))"); await gone() }
    copy("This is one more made up sentence that nobody wants to translate.")
    check(await comes() == nil, "after five times it keeps quiet")
    let state = clip.snapshot()["copyButton"] as? [String: Any], apps = state?["apps"] as? [[String: Any]] ?? []
    check(apps.contains { ($0["rarer"] as? [String]) == ["Translate"] }, "and the settings say so")
    await settings()
    print("       ", apps.map { "\($0["id"] ?? "") \($0["rarer"] ?? "")" })
    let row = await page("$('#copyCard').textContent")
    check(row.contains("shows less often"), "on the page too")
    await page("(document.querySelector('[data-copy-app]').click(), 1)"); await wait(0.5); await away()
    copy("{\"other\": \"made up\", \"list\": [4, 5]}")
    check(await comes() == nil, "switched off for the app: nothing")
    await settings(); await page("(document.querySelector('[data-copy-app]').click(), 1)"); await wait(0.5); await away()
    copy("{\"third\": \"made up\", \"list\": [6, 7]}")
    check(await comes() != nil, "switched on again: it shows")
    await gone()
    await settings(); await page("(document.querySelector('[data-copy-on]').click(), 1)"); await wait(0.5); await away()
    copy("{\"fourth\": \"made up\", \"list\": [8, 9]}")
    check(await comes() == nil, "switched off everywhere: nothing")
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
