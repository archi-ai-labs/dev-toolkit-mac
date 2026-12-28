// The whole app under another name (run.sh beside this folder), to see it as somebody new does.
//   (nothing)      the app itself; macOS's permission questions are real, and are this trial's own
//   --cards DIR    every card, drawn into files; macOS is not asked anything
//   --flow         the card's steps on the screen, with pretend answers
//   --live [NAME]  the whole app for a few seconds, its shortcuts pressed from inside; pretend permission, a clipboard of its own
//   --probe-tab …  a page into a file (DevTools.swift)
import AppKit
import Carbon.HIToolbox
import ObjectiveC

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let look = UserDefaults.standard.string(forKey: "look") { app.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }

@MainActor func save(_ v: NSView, dark: Bool, _ to: URL) {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    w.isOpaque = false; w.backgroundColor = .clear; w.contentView = v
    v.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    let k: CGFloat = 2, s = v.bounds.size
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * k), pixelsHigh: Int(s.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = s
    v.cacheDisplay(in: v.bounds, to: r)
    try! r.representation(using: .png, properties: [:])!.write(to: to)
}

@MainActor func cards(_ dir: URL) {
    for lang in Lang.allCases {
        Lang.override = lang
        AxPane.current = .accessibility; PaneWords.mac = lang == .vi ? .vi : .en
        for dark in [false, true] {
            let look = FormLook(.of(theme: nil), dark: dark)
            func put(_ name: String, _ f: PermFlow, quiet: Bool = false, instead: Bool = false) {
                save(PermissionCard.picture(f, quiet: quiet, instead: instead, look: look), dark: dark, dir.appendingPathComponent("card-\(name)-\(lang.rawValue)-\(dark ? "dark" : "light").png"))
            }
            for u in PermUse.allCases { put(u.rawValue, PermFlow(u) { _ in .ask }, instead: u.instead != nil) }
            put("refused", PermFlow(.translate) { _ in .settings }, instead: true)
            put("stale", PermFlow(.paste) { _ in .stale })
            var f = PermFlow(.paste) { _ in .ask }; _ = f.press(); put("waiting", f)
            var v = PermFlow(.voice) { _ in .ask }; _ = v.press(); put("asking", v)
            _ = f.read { _ in .on }; put("allowed", f)
            // The same card on each macOS: 26 and earlier (above), 27.0 to 27.2, 27.3 and later.
            for (id, pane) in [("26", AxPane.accessibility), ("27.0", .device), ("27.3", .override)] {
                AxPane.current = pane
                put("mac\(id)-ask", PermFlow(.paste) { _ in .ask })
                for how in [PermHow.settings, .few] where how == .settings || pane == .override {
                    var g = PermFlow(.paste) { _ in how }
                    if how == .few { put("mac\(id)-few", g) }
                    _ = g.press()
                    let steps = PermStep.list(pane, how)
                    if steps.isEmpty { put("mac\(id)-waiting", g) }
                    for i in steps.indices where how == .settings || i == 0 {
                        save(PermissionCard.picture(g, steps: steps, step: i, look: look), dark: dark, dir.appendingPathComponent("card-mac\(id)-\(how == .few ? "few-" : "")step\(i + 1)-\(lang.rawValue)-\(dark ? "dark" : "light").png"))
                    }
                }
            }
            AxPane.current = .accessibility
            put("later", PermFlow(.paste) { _ in .ask }, quiet: true)
        }
    }
    for theme in ["smoke", "paper", "phosphor"] {
        Lang.override = .vi
        let look = FormLook(.of(theme: theme), dark: false)
        save(PermissionCard.picture(PermFlow(.translate) { _ in .ask }, instead: true, look: look), dark: look.dark, dir.appendingPathComponent("theme-\(theme).png"))
    }
}

@MainActor func flow() async {
    var bad = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    UserDefaults.standard.removeObject(forKey: "permissions.later")
    let card = PermissionCard.shared
    nonisolated(unsafe) var state: [PermKind: PermState] = [:]
    Permissions.pretend = { state[$0] ?? .ask }
    var answer: PermissionCard.Outcome?, waited = 0
    card.onWait = { waited += 1 }
    @MainActor func up() -> NSWindow? { NSApp.windows.first { $0 is PopupWindow && $0.isVisible } }

    state[.accessibility] = .on
    card.need(.paste) { answer = $0 }
    check(answer == .had && up() == nil, "allowed already: straight on, no card")

    state = [:]; answer = nil
    card.need(.paste) { answer = $0 }; await wait(0.5)
    check(up() != nil && answer == nil && up()?.isKeyWindow == false, "paste: the card is up and leaves the keyboard alone")
    card.allow(); await wait(0.5)
    check(waited == 1 && answer == nil, "allowing: the panel is told to go, still waiting")
    state[.accessibility] = .on; await wait(1.2)
    check(answer == .granted && card.saysSo, "the switch is noticed, the card says so")
    await wait(6.5)
    check(up() == nil || NSMouseInRect(NSEvent.mouseLocation, up()!.frame, false), "and goes away by itself")

    state = [:]; answer = nil
    card.need(.paste) { answer = $0 }; card.notNow()
    check(answer == .without && up() == nil, "not now: gone")
    card.need(.paste) { answer = $0 }; await wait(0.3)
    check(up() != nil && !card.saysSo, "next paste: only the small line")
    await wait(3.2)
    check(up() == nil || NSMouseInRect(NSEvent.mouseLocation, up()!.frame, false), "which goes by itself")
    card.want(.paste) { answer = $0 }; await wait(0.2)
    check(card.saysSo, "asked for in the settings: the card again")
    card.notNow()

    var mic: Bool?, speech: Bool?
    let ask = card.allowing(.voice)
    ask(.microphone) { mic = $0; if $0 { ask(.speech) { speech = $0 } } }
    card.allow(); state[.microphone] = .on; await wait(0.9)
    check(mic == nil, "voice: the microphone alone is not enough")
    state[.speech] = .on; await wait(0.9)
    check(mic == true && speech == true, "voice: both came from one press")
    mic = nil; state = [:]
    ask(.microphone) { mic = $0 }; card.notNow()
    check(mic == false, "voice: not now is a no")
    card.need(.sendFile, instead: { waited = 99 }) { answer = $0 }; card.useInstead()
    check(answer == .without && waited == 99, "send file: the other button picks by hand")
    waited = 0; card.need(.sendFile, instead: { waited = 99 }) { answer = $0 }
    check(waited == 99 && up() == nil, "and from then on straight away")
    // The three ways macOS has it.
    for (pane, steps) in [(AxPane.accessibility, 0), (.device, 0), (.override, 4)] {
        AxPane.current = pane; state = [:]; answer = nil
        await wait(0.6)   // right after a "not now" the same card does not come back
        card.need(.translate) { answer = $0 }; card.allow(); await wait(0.3)
        check(card.steps.count == steps && card.flow.stage == .waiting(.accessibility), "\(pane): \(steps) steps")
        if steps > 0 {
            for _ in 0..<9 { card.turn(1) }
            check(card.step == 3 && up() != nil, "the last step stays, the card too")
            card.turn(-1); check(card.step == 2, "one back")
        }
        state[.accessibility] = .on; await wait(0.9)
        check(answer == .granted && card.flow.stage == .ready, "\(pane): noticed, whichever step it is at")
        card.notNow()
    }
    state = [:]; card.grant(.accessibility); await wait(0.2)
    check(card.flow.use == .hands && up() != nil, "27.3, Grant in the settings: the card leads the way")
    card.notNow()
    AxPane.current = .device; card.grant(.accessibility); check(up() == nil, "before that: as it was")
    UserDefaults.standard.removeObject(forKey: "permissions.later")
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}

/// The shortcut as macOS would hand it to the app; no key is pressed.
@MainActor func press(_ signature: OSType, _ id: UInt32) {
    var e: EventRef?, key = EventHotKeyID(signature: signature, id: id)
    CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
    SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &key)
    SendEventToEventTarget(e, GetApplicationEventTarget())
}

extension NSPasteboard { @objc class func ownBoard() -> NSPasteboard { NSPasteboard(name: .init("local.devtools.first-run-trial")) } }

@MainActor func live(_ d: AppDelegate, known: Bool) async {
    var bad = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func page(_ js: String) async -> String { ((try? await d.web.evaluateJavaScript("String(\(js))")) as? String) ?? "?" }
    @MainActor func card() -> NSWindow? { NSApp.windows.first { $0 is PopupWindow && $0.isVisible } }
    let rail = "[...document.querySelectorAll('.rail a, .rail button')].filter(e => e.offsetParent).length", links = "[...document.querySelectorAll('#subnav a')].filter(e => e.offsetParent).length"
    nonisolated(unsafe) var trusted = PermState.ask
    Permissions.pretend = { $0 == .accessibility ? trusted : .ask }
    for _ in 0..<40 where !d.loaded { await wait(0.1) }
    d.show(via: "launch", home: true); await wait(2.5)   // the Mac's button comes with the first reading
    let tab = await page("document.body.dataset.tab"), n = await page(rail), l = await page(links)
    print("     tab \(tab), \(n) on the rail, \(l) in the column, language \(Lang.current.rawValue)")
    if known {
        check(tab == "home" && !FirstRun.simple, "known already: the Overview, as before")
        check(n == "8" && l == "6", "every button and page is there")
        check(HotkeyPrefs.optional.allSatisfy { HotkeyPrefs.isOn($0) }, "and every shortcut works as before")
        check(await page("!$('#keyLess').hidden") == "true", "the settings offer to switch four off")
        _ = await page("(setSec = 'app', goTab('set'), $('#startAgain').click())"); await wait(0.3)
        check(await page("document.body.dataset.tab") == "start", "the start can be seen from Settings")
        check(await page(rail) == "8", "and hides nothing")
        exit(bad == 0 ? 0 : 1)
    }
    check(tab == "start" && n == "5" && l == "1", "new: the start page, five buttons, one page")
    check(card() == nil, "nothing is asked at launch")
    _ = await page("document.querySelectorAll('[data-copy-line]')[0].click()"); await wait(0.8)
    _ = await page("document.querySelectorAll('[data-copy-line]')[1].click()"); await wait(0.8)
    check(await page("document.activeElement.id") == "startBox", "both copied: the box has the keyboard")
    press(0x434C_5354, 1); await wait(0.6)
    check(d.popover.isShown, "the box with the copied lines leaves the panel open")
    // No key is really held, so the box waits for Return.
    if let w = NSApp.keyWindow, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { w.sendEvent(e) }
    await wait(0.8)
    check(await page("START.done.has('clip')") == "true", "⌘⇧V used: ticked on the page")
    check(d.popover.isShown && card() != nil && card()?.isKeyWindow == false, "the panel stays, the card is up beside it and does not take the keyboard")
    check(NSApp.keyWindow === d.web.window, "the box still has the keyboard, for ⌘V")
    PermissionCard.shared.allow(); await wait(0.6)
    check(!d.popover.isShown, "allowing: the panel makes room for System Settings")
    trusted = .on; await wait(1.2)
    check(PermissionCard.shared.flow.stage == .ready && !d.popover.isShown, "granted: the card says so, Settings does not open over it")
    PermissionCard.shared.notNow(); trusted = .ask
    check(HotkeyPrefs.optional.allSatisfy { !HotkeyPrefs.isOn($0) }, "new: the four extra shortcuts are off")
    d.show(via: "launch"); await wait(0.6)
    _ = await page("(document.querySelector('.st-q').dispatchEvent(new ClipboardEvent('copy', { bubbles: true })), 1)"); await wait(0.6)
    check(NSApp.windows.contains { String(describing: type(of: $0)).contains("BadgePanel") && $0.isVisible }, "the start's sentence copied: the button shows")
    d.closePopover(reason: "app"); await wait(0.3)
    press(0x434C_5354, 2); await wait(0.1); press(0x434C_5354, 2); await wait(0.6)
    check(card() == nil, "and pressing one does nothing")
    for id in ["translate", "open"] {
        _ = await page("(document.querySelector('.key-row[data-id=\(id)] .tgl').click(), 1)"); await wait(0.4)
        check(HotkeyPrefs.isOn(id), "\(id): switched on in the settings")
    }
    press(0x434C_5354, 2); await wait(0.1); press(0x434C_5354, 2); await wait(0.6)
    check(card()?.isKeyWindow == true && PermissionCard.shared.flow.use == .translate, "⌃⇧T T without permission: the card, with the keyboard")
    PermissionCard.shared.notNow()
    press(0x4445_5654, 1); await wait(1)
    check(await page("document.body.dataset.tab + START.done.has('open')") == "starttrue", "⌃⌥T opens on the start and is ticked")
    // The sentence was translated by itself when it was copied (where Apple has the language), so that step is done.
    check(await page("START.open") == (await page("START.done.has('translate')") == "true" ? "mac" : "translate"), "the next thing to try is open")
    _ = await page("(palOpen(), goTab('habits'))"); await wait(0.3)
    check(await page(links) == "2", "a page opened by name stays in the column")
    _ = await page("$('#startAll').click()"); await wait(0.5)
    print("     ", await page("location.href.slice(-40) + ' ' + document.readyState"))
    let end = await page("document.body.dataset.tab")
    check(end == "home" && !FirstRun.simple, "(\(end), \(FirstRun.simple)) Show everything: the Overview")
    let after = await page(rail)
    check(after == "8", "all eight buttons (\(after))")
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}

if let i = args.firstIndex(of: "--cards") {
    MainActor.assumeIsolated { cards(URL(fileURLWithPath: args[i + 1])) }; exit(0)
}
if args.contains("--flow") { Task { @MainActor in await flow() }; app.run() }
if args.contains("--live") {   // before the app looks at the clipboard for the first time
    method_exchangeImplementations(class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general))!, class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.ownBoard))!)
}
let delegate = AppDelegate()
app.delegate = delegate
if args.contains("--live") {
    Task { @MainActor in await live(delegate, known: args.contains("known")) }
}
app.run()
