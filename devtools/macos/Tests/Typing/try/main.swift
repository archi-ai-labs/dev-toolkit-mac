// The whole app as a trial (run.sh beside this folder), for what Typing/ adds.
//   (nothing)      the app itself, beside the installed one
//   --masks DIR    the stack holding a made-up secret, and the line after a masked paste, drawn into files; nothing is shown
//   --live         a masked paste for real, a few seconds on the screen: a clipboard of its own, a made-up secret, nothing typed
//   --own DIR      the window of the own keyboard, typed into and drawn into a file; not shown
//   --keeper       only the keyboard switching, for real, until killed; it says each change it made
//   --probe-tab …  a page into a file (DevTools.swift)
import AppKit
import Carbon.HIToolbox
import ObjectiveC

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let look = UserDefaults.standard.string(forKey: "look") { app.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }

/// Drawn on the dark grey the box has over an ordinary desktop: its glass needs a real screen behind it.
@MainActor func save(_ v: NSView, _ size: NSSize, _ to: URL) {
    let back = NSView(frame: NSRect(origin: .zero, size: size))
    back.wantsLayer = true
    back.appearance = NSAppearance(named: .darkAqua)
    let w = NSWindow(contentRect: back.frame, styleMask: .borderless, backing: .buffered, defer: false)
    w.appearance = back.appearance
    w.backgroundColor = NSColor(white: 0.17, alpha: 1)
    w.contentView = back
    v.frame = back.bounds
    v.autoresizingMask = [.width, .height]
    back.addSubview(v)
    back.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    let k: CGFloat = 2
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * k), pixelsHigh: Int(size.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSColor(white: 0.17, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    NSGraphicsContext.restoreGraphicsState()
    back.cacheDisplay(in: back.bounds, to: r)
    try! r.representation(using: .png, properties: [:])!.write(to: to)
}

@MainActor func masks(_ dir: URL) {
    let one = "Chạy thử với khoá này giúp mình:\nexport OPENAI_API_KEY=sk-proj-" + "FAKEfake0123456789FAKEfake0123456789\nnpm run deploy"
    for lang in Lang.allCases {
        Lang.override = lang
        for (name, bundle, label) in [("chat", "com.anthropic.claudefordesktop", "Claude"), ("terminal", "com.apple.Terminal", "Terminal"), ("browser", "com.google.Chrome", "Google Chrome")] {
            let store = ClipStore()
            store.push("https://example.com"); store.push(one)
            let found = SecretScan.find(one)
            let mask = ClipMask(masked: SecretScan.masked(one, found), kinds: found.map(\.kind), count: found.count, place: PasteMask.place(bundle), appName: label)
            let box = BezelController(store: store, holdModifiers: [.command, .shift], holdSymbol: "⌘⇧") { _, _ in }
            box.maskFor = { $0 == one ? mask : nil }
            box.willAutoPaste = { true }
            let plain = BezelController(store: store, holdModifiers: [.command, .shift], holdSymbol: "⌘⇧") { _, _ in }   // its own box: a drawn one has given its view away
            plain.willAutoPaste = { true }
            if let v = box.picture(one) { save(v, NSSize(width: 500, height: 294), dir.appendingPathComponent("stack-\(name)-\(lang.rawValue).png")) }
            if name == "terminal", let v = plain.picture("https://example.com") { save(v, NSSize(width: 500, height: 294), dir.appendingPathComponent("stack-plain-\(lang.rawValue).png")) }
            if name == "chat" { let v = MaskNotice.view(mask, pasted: true); v.layoutSubtreeIfNeeded(); save(v, v.fittingSize, dir.appendingPathComponent("notice-\(lang.rawValue).png")) }
        }
    }
}

if let i = args.firstIndex(of: "--masks") {
    MainActor.assumeIsolated { masks(URL(fileURLWithPath: args[i + 1])) }; exit(0)
}
if args.contains("--keeper") {
    MainActor.assumeIsolated {
        LanguageKeeper.shared.start()
        print("keeper on: \(TypingPrefs.language), \(InputSources.all().map(\.name))")
    }
    app.run()
}
/// Typing in the window of the own keyboard, key by key, and a picture of it.
@MainActor func own(_ dir: URL) {
    Lang.override = .vi
    let v = TryTyping.shared.view!, f = TryTyping.shared.field!
    func send(_ s: String) {
        for c in s {
            let code: UInt16 = c == "\u{7F}" ? 51 : c == "\u{1B}" ? 53 : c == "\r" ? 36 : 0
            f.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: c.isUppercase ? .shift : [], timestamp: 0, windowNumber: 0, context: nil, characters: String(c), charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: code)!)
        }
    }
    func check(_ want: String, _ what: String) { print(f.string == want ? "ok   " : "FAIL ", what, f.string == want ? "" : f.string); if f.string != want { exit(1) } }
    send("tieengs Vieetj, text user expect. "); check("tiếng Việt, text user expect. ", "words, a comma, English")
    send("hoaf\u{7F}\u{7F}\u{7F}"); check("tiếng Việt, text user expect. ", "backspace to the start of the word")
    send("\u{7F}\u{7F}"); check("tiếng Việt, text user expect", "and on into what was there")
    f.setSelectedRange(NSRange(location: 6, length: 4)); send("Nam "); check("tiếng Nam , text user expect", "over a selection")
    f.setSelectedRange(NSRange(location: 0, length: 0)); send("has\u{1B} "); check("has tiếng Nam , text user expect", "Esc")
    f.selectAll(nil); send("Mootj cumj tuwf tieengs Vieetj, khoong caanf tawts booj gox: text, expect, user, feature branch."); check("Một cụm từ tiếng Việt, không cần tắt bộ gõ: text, expect, user, feature branch.", "a sentence")
    v.layoutSubtreeIfNeeded()
    let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
    try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("own-keyboard.png"))
    exit(0)
}
if let i = args.firstIndex(of: "--own") { MainActor.assumeIsolated { own(URL(fileURLWithPath: args[i + 1])) } }

/// The shortcut as macOS would hand it to the app; no key is pressed.
@MainActor func press(_ signature: OSType, _ id: UInt32) {
    var e: EventRef?, key = EventHotKeyID(signature: signature, id: id)
    CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
    SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &key)
    SendEventToEventTarget(e, GetApplicationEventTarget())
}
extension NSPasteboard { @objc class func ownBoard() -> NSPasteboard { NSPasteboard(name: .init("local.devtools.typing-trial")) } }

/// Permission is pretended to be missing, so nothing is ever pasted into the app in front: what counts is what the clipboard holds.
@MainActor func live(_ d: AppDelegate) async {
    var bad = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func key(_ c: String, _ code: UInt16) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.isKeyWindow }) else { return check(false, "the box has the keyboard") }
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) { w.sendEvent(e) }
    }
    func button(_ v: NSView?) -> NSButton? { (v as? NSButton) ?? v?.subviews.lazy.compactMap(button).first }
    func notice() -> NSButton? { NSApp.windows.filter(\.isVisible).compactMap { button($0.contentView) }.first { $0.title == L("Copy the real one", "Chép bản thật") } }
    Permissions.pretend = { _ in .ask }
    let board = NSPasteboard.general, real = "export OPENAI_API_KEY=sk-proj-" + "FAKEfake0123456789FAKEfake0123456789"
    let masked = SecretScan.masked(real, SecretScan.find(real))
    check(board.name.rawValue == "local.devtools.typing-trial" && masked != real, "a clipboard of its own, and the secret is seen")
    for _ in 0..<40 where !d.loaded { await wait(0.1) }
    d.show(via: "launch", home: true); NSApp.activate(); await wait(1)
    let own = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
    check(d.clipController.pasteTarget().1 == before?.localizedName, "just opened, \(own ? "itself in front" : "not in front"): the app before it is known (\(before?.localizedName ?? "-"))")
    board.clearContents(); board.setString(real, forType: .string); await wait(1.5)
    d.popover.performClose(nil); NSApp.hide(nil); await wait(0.8)   // the app that was in front before is in front again
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "", first = PasteMask.masksFirst(PasteMask.place(front))
    check(board.string(forType: .string) == real, "copying changes nothing: ⌘V stays the person's own")
    press(0x434C_5354, 1); await wait(0.6); key("\r", 36); await wait(0.6)
    check(board.string(forType: .string) == (first ? masked : real), "Return in \(PasteMask.place(front).rawValue): \(first ? "masked" : "real") goes on the clipboard")
    check((notice() != nil) == first, first ? "and a line says so" : "and no line about masking")
    if first { notice()?.performClick(nil); await wait(0.3); check(board.string(forType: .string) == real, "one press on it: the real one") }
    MaskNotice.shared.hide(); PermissionCard.shared.notNow()
    press(0x434C_5354, 1); await wait(0.6); key("m", UInt16(kVK_ANSI_M)); await wait(0.2); key("\r", 36); await wait(0.6)
    check(board.string(forType: .string) == (first ? real : masked), "M, then Return: the other one")
    check((notice() != nil) == !first, "the line shows only for a masked one")
    MaskNotice.shared.hide(); PermissionCard.shared.notNow()
    TypingPrefs.mask = false
    press(0x434C_5354, 1); await wait(0.6); key("\r", 36); await wait(0.6)
    check(board.string(forType: .string) == real && notice() == nil, "switched off: as it was before")
    TypingPrefs.mask = true
    board.clearContents(); board.releaseGlobally()
    d.show(via: "launch", home: true)
    _ = try? await d.web.evaluateJavaScript("setTab('clipset'); 1"); await wait(1.2)
    _ = try? await d.web.evaluateJavaScript("document.querySelector('[data-ty=own]').click(); 1"); await wait(0.8)
    check(TryTyping.shared.field?.window?.isKeyWindow == true && TryTyping.shared.field?.window?.firstResponder === TryTyping.shared.field, "Try it on the settings page opens the box of the own keyboard, ready to type")
    TryTyping.shared.field?.window?.close(); await wait(0.2)
    check(TryTyping.shared.field == nil, "closed: what was typed is gone")
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}
if args.contains("--live") {   // before the app looks at the clipboard for the first time
    method_exchangeImplementations(class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general))!, class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.ownBoard))!)
}
let before = NSWorkspace.shared.frontmostApplication
let delegate = AppDelegate()
app.delegate = delegate
if args.contains("--live") { Task { @MainActor in await live(delegate) } }
app.run()
