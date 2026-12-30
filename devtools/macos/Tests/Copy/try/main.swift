// The whole app under another name (run.sh beside this folder), to try the card on ⌘C C.
//   (nothing)            the app itself, on the real clipboard
//   --live               made-up copies on a clipboard of its own; the card is checked and pressed from inside
//   --badges DIR         every card, light and dark, Vietnamese and English, drawn into files
//   --made-up-habits     settings with an app switched off, for the pictures
//   --probe-tab …        a page into a file (DevTools.swift)
import AppKit
import ObjectiveC

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let look = UserDefaults.standard.string(forKey: "look") { app.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }

/// `--offscreen` and `--panels`: every window goes far beyond the edge of the screen and none takes the keyboard.
enum Beyond {
    static func swap(_ c: AnyClass, _ a: Selector, _ b: Selector) { method_exchangeImplementations(class_getInstanceMethod(c, a)!, class_getInstanceMethod(c, b)!) }
    @MainActor static func start() {
        app.setActivationPolicy(.prohibited)
        swap(NSWindow.self, #selector(NSWindow.setFrame(_:display:)), #selector(NSWindow.beyondFrame(_:display:)))
        swap(NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront(_:)), #selector(NSWindow.beyondKey(_:)))
        swap(NSWorkspace.self, #selector(getter: NSWorkspace.frontmostApplication), #selector(NSWorkspace.steadyFront))
    }
}
extension NSWindow {
    @objc func beyondFrame(_ r: NSRect, display: Bool) { beyondFrame(r.minX > -10_000 ? r.offsetBy(dx: -20_000, dy: 0) : r, display: display) }
    @objc func beyondKey(_ sender: Any?) { if frame.minX < -10_000 { orderFrontRegardless() } }
}
/// Copies seem to come from one app, whatever is used meanwhile.
extension NSWorkspace { @objc func steadyFront() -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first } }
extension NSPasteboard { @objc class func ownBoard() -> NSPasteboard { NSPasteboard(name: .init("local.devtools.copy-trial.\(getpid())")) } }

/// Every card on one sheet, large enough to look at.
@MainActor func badges(_ dir: URL, only: String = "") {
    for lang in Lang.allCases { for dark in [false, true] {
        Lang.override = lang
        let sheet = NSStackView()
        sheet.orientation = .vertical; sheet.alignment = .leading; sheet.spacing = 14
        sheet.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        var keep: [SelectionBadge] = []
        let nothing: () -> Void = {}
        let press = { (k: CopyKind) in ClipController.copyPart(k, act: nothing) }
        let small = [("speaker.wave.2", L("Listen", "Nghe")), ("arrow.up.left.and.arrow.down.right", L("More", "Xem thêm"))]
            .map { BadgePart(icon: BadgePart.symbol($0.0), title: $0.1, about: $0.1, outcome: "used", act: nothing) }
        let text = L("La réunion est reportée à jeudi après-midi.", "The meeting has moved to Thursday afternoon, please tell the others.")
        let target = L("en", "vi"), own = L("Buy milk and bread", "Mai họp lúc 9 giờ, nhớ mang tài liệu")
        /// As the app itself makes it.
        func note(_ t: String, _ result: BadgeNote.Result = .none) -> BadgeNote {
            let found = CopySecret.suspects(t)
            var n = ClipController.copyNote(t, decoded: SelectionDecode.decode(t, disabled: [])?.kind, found, target: target)
            if result != .none { n.result = result }
            if let blanks = CopySecret.blanks(t, found) { n.warn = blanks }
            n.edit = nothing
            switch n.result {
            case .text: n.copies = .init { _ in }
            case .rows where found.isEmpty: n.copies = .init(value: SelectionDecode.decode(t, disabled: [])?.copy ?? "") { _ in }
            default: break
            }
            return n
        }
        let result = L("The meeting has moved to Thursday afternoon.", "Cuộc họp đã dời sang chiều thứ Năm, vui lòng báo cho những người khác.")
        let json = "{\n  \"name\": \"made up\",\n  \"list\": [1, 2, 3]\n}"
        let long = L("La réunion commence à neuf heures dans la grande salle. ", "The meeting starts at nine in the big room on the second floor. ") + String(repeating: L("Merci d'apporter vos notes. ", "Please bring your notes. "), count: 14) + L("Le compte rendu suivra vendredi.", "The minutes will follow on Friday.")
        // Made-up secrets, cut in two so that no scanner takes this file for a leak.
        let fake = "sk-" + "a1FAKE" + String(repeating: "fake0", count: 8) + "9fQ2", block = "-----BEGIN " + "PRIVATE KEY-----\n" + String(repeating: "FAKEfake0123\n", count: 20)
        let trim = BadgePart(icon: BadgePart.symbol("scissors"), title: L("Remove it", "Bỏ đi"), about: "", outcome: "", act: nothing)
        let last = small.map { var p = $0; p.line = 9; return p }, open = Array(small.dropFirst()), five: [TranslateLang] = [.en, .zh, .ja, .ko, .fr]
        var changed = note(text, .text(result)), hidden = note(fake)
        changed.done = L("Changed: ⌘V pastes this", "Đã sửa: ⌘V dán bản này")
        hidden.edit = nil
        var tookResult = note(text, .text(result)), tookOriginal = tookResult
        tookResult.copies?.taken = .result; tookResult.copies?.resultIsOn = true; tookOriginal.copies?.taken = .original
        let all: [([BadgePart], BadgeNote)] = [
            ([], note("Dev Buddy")),
            (ClipController.languageParts(five) { _ in }, note(own)),
            (small, note(text, .text(result))),
            (ClipController.languageParts(five + [.de, .es, .th, .id, .ru], current: .en) { _ in } + last, note(own, .text(L("牛乳とパンを買う", "Meeting at 9 tomorrow, remember to bring the documents")))),
            (small, note(long, .text(result))),
            ([], note("https://docs.example.com/guides/getting-started/install-on-mac?from=mail")),
            ([], note("git push origin main")),
            (open, note("1767225600", .rows(SelectionDecode.decode("1767225600", disabled: [])?.rows ?? []))),
            (open, note(json, .rows([.init(label: L("Formatted", "Đã định dạng"), value: "{ \"list\": [1, 2, 3], \"name\": \"made up\" }")]))),
            ([press(.send)], BadgeNote(what: .files([URL(fileURLWithPath: "/a"), URL(fileURLWithPath: "/b")]), head: L("Report.pdf, Photo.png", "Báo cáo.pdf, Ảnh.png"))),
            ([], BadgeNote(what: .picture, head: "1200 × 800")),
            (small, changed), (small, tookResult), (small, tookOriginal),
            ([press(.mask)], note(fake)), (ClipController.maskedParts(real: nothing), hidden), ([trim], note(" Fake!Pass2026\n")),
            ([press(.mask)], note("OPENAI_API_KEY=\(fake)\nDB=postgres://admin:Fak3Passw0rd@db.example.com/app\nADMIN_PASSWORD=Fake-Pass-12345")),
            ([press(.mask)], note((1...6).map { "KEY_\($0)_TOKEN=Fake\($0)value\($0)23456789" }.joined(separator: "\n"))),
            ([press(.mask)], note(block)), ([press(.mask)], note("apple river stone cloud window garden silver tiger ocean paper candle bridge")),
        ]
        /// Addresses and links, with made-up answers.
        let day = 86_400.0, now = Date()
        func net(_ t: String, _ f: NetFacts? = nil, wait: Bool = false, all: Bool = false, value: String? = nil, page: NetPage? = nil, opening: Bool = false) -> ([BadgePart], BadgeNote) {
            var (parts, n) = ClipController.netCard(.init(text: t, note: note(t, .none), copy: NetCopy.read(t)!, decoded: SelectionDecode.decode(t, disabled: [])?.copy, facts: f, waiting: wait, all: all, page: page, opening: opening), now: now) { _ in }
            n.copies = .init(resultIsOn: value != nil, takenValue: value) { _ in }
            return (parts, n)
        }
        let link = "https://docs.example.com/guides/install?from=mail"
        let owned = NetFacts(registry: .said, owner: "Example Networks Ltd", country: NetAnswer.country("NL"), network: "EXAMPLE-NET", range: "8.8.4.0 – 8.8.4.255", name: "web1.example.net", dns: true, runBy: "Example Hosting B.V.", kindOf: .cloud,
                             given: now.addingTimeInterval(-3_000 * day), abuse: "abuse@example.net", listed: .clean, tor: false)
        var exit = owned
        exit.tor = true; exit.listed = .attacks
        let site = NetFacts(registry: .said, registrar: "Example Registrar, Inc.", since: now.addingTimeInterval(-11_400 * day), until: now.addingTimeInterval(226 * day), address: "203.0.113.7", dns: true, locked: true, dnsBy: "Cloudflare", mailBy: "Google",
                            runBy: "Example Hosting B.V.", filter: .clean, popular: 1_000)
        var young = site, bad = site, half = site
        young.since = now.addingTimeInterval(-5 * day); young.popular = nil; bad.filter = .blocked; bad.since = now.addingTimeInterval(-40 * day); bad.popular = nil
        half.filter = .quiet; half.registry = .quiet; half.since = nil; half.registrar = nil; half.until = nil; half.popular = nil
        let vn = NetFacts(registry: .closed, address: "203.0.113.7", dns: true, runBy: "Example Telecom Corp", filter: .clean, popular: 100_000)
        let page = NetPage(state: .open(200), title: "Example Domain", seconds: 0.42, host: "www.example.net", issuer: "Let's Encrypt", until: now.addingTimeInterval(62.5 * day))
        let nets = [net(link, wait: true), net(link, site), net(link, bad), net("https://vietcombank-login.example/x".replacingOccurrences(of: ".example/", with: ".xyz/"), wait: true), net("https://vietcombank-login.xyz/x", young), net(link, half), net("https://docs.example.vn/", vn),
                    net(link, site, opening: true), net(link, site, page: page), net(link, site, all: true, value: "203.0.113.7"), net(link, site, page: NetPage(state: .badCertificate, host: "docs.example.com", issuer: "Example CA", until: now.addingTimeInterval(-3 * day))),
                    net("8.8.4.4", wait: true), net("8.8.4.4:8080", owned), net("8.8.4.4", exit), net("8.8.4.4", owned, all: true), net("8.8.4.4", NetFacts()), net("https://docs.google.com/forms/d/x", site), net("https://my-page.github.io/"),
                    net("http://example.com/tin%20t%E1%BB%A9c"), net(link), net("192.168.1.20"), net("http://localhost:3000/admin")]
        let two = [BadgePart(icon: BadgePart.symbol("return"), title: L("Save", "Lưu"), look: .accent, about: "", outcome: "", act: nothing), BadgePart(title: L("Cancel", "Huỷ"), about: "", outcome: "", act: nothing)]
        let ask = [BadgePart(title: L("Use my text", "Dùng bản sửa"), look: .accent, about: "", outcome: "", act: nothing), BadgePart(title: L("Keep the new copy", "Giữ thứ mới"), about: "", outcome: "", act: nothing)]
        let cards: [(SelectionBadge) -> NSView] = all.map { parts, note in { $0.picture(parts, note: note) } }
               + [{ $0.picture(editing: text, hint: L("Saving drops the formatting", "Lưu sẽ bỏ định dạng"), two) },
               { $0.picture(editing: text, hint: L("Hidden: press Show to edit it", "Đang che: bấm Hiện để sửa"), two + [BadgePart(icon: BadgePart.symbol("eye"), title: L("Show", "Hiện"), about: "", outcome: "", act: nothing)], hidden: true) },
               { $0.picture(editing: text, hint: nil, ask, asks: L("Something else was copied meanwhile", "Vừa có thứ khác được chép")) }]
        let translating = ([BadgePart](), note(text, .loading(L("Translating…", "Đang dịch…"))))
        for draw in only == "net" ? (nets + [translating]).map { parts, note in { $0.picture(parts, note: note) } } : cards {
            let b = SelectionBadge(), v = draw(b), size = v.frame.size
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
        try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("\(only.isEmpty ? "button" : only)-\(lang.rawValue)-\(dark ? "dark" : "light").png"))
    } }
}

/// `d`: the whole app, on the screen; without it only the cards, beyond its edge.
@MainActor func live(_ d: AppDelegate?, _ clip: ClipController) async {
    var bad = 0, slowest = 0.0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    let board = NSPasteboard.general   // its own: the two were exchanged below
    guard board.name.rawValue == "local.devtools.copy-trial.\(getpid())" else { print("this is the real clipboard: stopped"); exit(1) }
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
        return (badge()?.contentView.map(all) ?? []).filter { $0.identifier?.rawValue != "what" }
            .compactMap { ($0 as? NSTextField)?.stringValue ?? (String(describing: type(of: $0)).contains("FlowText") ? $0.accessibilityValue() as? String : nil) }.filter { !own.contains($0) }
    }
    /// The small line above it: what it is and how much.
    @MainActor func what() -> String {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return badge()?.contentView.map(all)?.first { $0.identifier?.rawValue == "what" }.flatMap { ($0 as? NSTextField)?.stringValue } ?? ""
    }
    @MainActor func press(_ word: String) -> Bool {
        parts().first { $0.subviews.flatMap(\.subviews).contains { ($0 as? NSTextField)?.stringValue == word } }?.accessibilityPerformPress() ?? false
    }
    /// The icons right after a text, by what VoiceOver says.
    @MainActor func icon(_ label: String) -> Bool { parts().first { $0.accessibilityLabel() == label }?.accessibilityPerformPress() ?? false }
    @MainActor func copies() -> [String] { parts().compactMap { $0.accessibilityLabel() }.filter { ["Copy the original", "Copy the result", "Copied"].contains($0) } }
    @MainActor func close() -> Bool { parts().first { $0.accessibilityLabel() == "Close" }?.accessibilityPerformPress() ?? false }
    var was: String?   // what the card before said: it may still be up
    /// As ⌘C C does it: the keys are CopyKeys' matter, what follows is not. `times`: how often C was pressed.
    @MainActor func copy(_ s: String, also: String? = nil, times: Int = 2) {
        was = says().first
        let at = now()
        for _ in 0..<times {
            board.clearContents(); board.setString(s, forType: .string)
            if let also { board.setString("", forType: .init(also)) }
        }
        if times > 1 { clip.copiedTwice(since: at) }
    }
    @MainActor func now() -> Double { ProcessInfo.processInfo.systemUptime }
    @MainActor func gone() async { for _ in 0..<200 where badge() != nil { await wait(0.1) } }
    /// Waits for the button; nil when none came in the time it would have taken.
    @MainActor func comes() async -> [String]? {
        let at = Date()
        for _ in 0..<14 { await wait(0.1); if badge() != nil, says().first != was { slowest = max(slowest, Date().timeIntervalSince(at)); return words() } }
        print("       none in \(String(format: "%.1f", Date().timeIntervalSince(at))) s, in front \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"), pointer \(NSEvent.mouseLocation)")
        return nil
    }

    @MainActor func field() -> SelectionBadge.EditView? { badge()?.firstResponder as? SelectionBadge.EditView }
    @MainActor func pencil() -> NSView? { parts().first { $0.accessibilityLabel() == "Edit before pasting" } }
    @MainActor func key(_ code: UInt16, _ chars: String, _ mods: NSEvent.ModifierFlags = []) {
        guard let w = badge(), let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                        context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
        if mods.contains(.command) { _ = w.performKeyEquivalent(with: e) } else { w.sendEvent(e) }
    }
    @MainActor func rich(_ s: String) { was = says().first; board.clearContents(); board.setString("<b>\(s)</b>", forType: .html); board.setString(s, forType: .string); clip.copiedTwice(since: now()) }
    @MainActor func history() -> [String] { (clip.snapshot()["items"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String } }

    func end() {
        board.releaseGlobally()
        print("     slowest to show: \(String(format: "%.1f", slowest)) s")
        print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
    }

    /// What only the real screen and the real keyboard can show.
    @MainActor func seen(_ d: AppDelegate) async {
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

        copy("The meeting has moved to Thursday afternoon, please tell the others.")
        check(await comes() != nil, "a card on the screen")
        check(badge()?.isKeyWindow == false && badge()?.canBecomeKey == false && NSApp.keyWindow == nil && !NSApp.isActive, "it does not take the keyboard")
        check(NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "the app in front stays in front")
        check(pencil()?.accessibilityPerformPress() == true, "the pencil"); await wait(0.3)
        check(field() != nil && badge()?.isKeyWindow == true && NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "the field has the keyboard, the app in front stays there")
        key(53, "\u{1b}"); await wait(0.3)
        check(NSApp.keyWindow == nil && !NSApp.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "the keyboard is given back")
        let langs = ["English", "Chinese", "Japanese", "Korean", "French"]
        // A window of the app under the resting pointer, like the buddy or the menu bar icon.
        let m = NSEvent.mouseLocation, under = NSPanel(contentRect: NSRect(x: m.x - 20, y: m.y - 20, width: 40, height: 40), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        under.isReleasedWhenClosed = false; under.orderFrontRegardless()
        copy("Con trỏ đang nằm trên buddy"); check(await comes() == langs, "the pointer resting on a window of Dev Buddy: it still shows")
        under.orderOut(nil)

        CopyMemory(defaults: .standard).set(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "", on: false)
        await settings()
        await page("(document.querySelector('[data-copy-lang=de]').click(), document.querySelector('[data-copy-lang=fr]').click(), 1)"); await wait(0.4)
        let chosen = await page("[...document.querySelectorAll('[data-copy-lang][aria-pressed=true]')].map(b => b.dataset.copyLang)")
        check(chosen == "en,zh,ja,ko,de", "languages are chosen on the page (\(chosen))")
        let row = await page("$('#copyCard').textContent")
        check(row.contains("off here"), "the page says where it is off")
        await away()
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
    }

    if let d { await seen(d); return end() }
    let english = "The meeting has moved to Thursday afternoon, please tell the others."
    copy(english)
    check(await comes() != nil && says().first == english && what().hasPrefix("Copied · English · "), "English: what was copied is there at once, and what it is")
    for _ in 0..<40 where words().isEmpty { await wait(0.1) }
    print("     under it:", says().dropFirst(), words())
    check(words() == ["Listen", "More"] && says().count == 2 && says()[1] != english, "its translation under it, nothing pressed")
    let from = Date(); await gone(); let stayed = Date().timeIntervalSince(from)
    check(stayed > 7 && stayed < 14, "left alone it goes by itself (\(String(format: "%.1f", stayed)) s)")

    // ⌘C once.
    copy("Pressed once, this sentence shows no card at all.", times: 1); check(await comes() == nil && history().first?.hasPrefix("Pressed once") == true, "⌘C once: nothing shows, ⌘⇧V has it")
    copy("Pressed once, but the app writes it twice.", times: 1); await wait(0.6); copy("Pressed once, but the app writes it twice.", times: 1)
    check(await comes() == nil, "one copy that the app writes twice: nothing")
    copy("rm -rf /", times: 1); check(await comes() == nil, "a dangerous command copied once: nothing")
    copy("rm -rf /"); _ = await comes(); check(badge() != nil, "copied with ⌘C C: the warning \(words()) \(says())")
    let kept = "This one was copied a while ago."
    copy(kept, times: 1); await wait(0.6); was = nil; clip.copiedTwice(since: now()); check(await comes() == nil || badge() == nil, "⌘C C with nothing selected: nothing new, nothing shown")
    copy(kept, times: 1); await wait(0.3); was = nil; clip.copiedTwice(since: now() - 0.35); check(await comes() != nil && says().first == kept, "the same text again with ⌘C C: it shows")
    copy("Something else, copied once while a card is up.", times: 1); await wait(0.8); check(badge() == nil, "a newer copy takes the older card away")
    was = nil; clip.copiedTwice(since: now()); await wait(0.15); copy("The app in front is slow to copy this one.", times: 1); check(await comes() != nil && says().first?.hasPrefix("The app in front") == true, "written only after the second press: it still shows")
    _ = close(); await wait(0.3)

    // From the keys to the card, on a Mac that gives no permission: macOS tells how many keys went down only every half second.
    var downs = [Double](), under = false
    CopyKeys.made = {
        let t = (ProcessInfo.processInfo.systemUptime * 2).rounded(.down) / 2
        return .init(command: under, downs: UInt32(1_000 + downs.count { $0 <= t }), board: NSPasteboard.general.changeCount)
    }
    @MainActor func hit(_ s: String?) async { downs.append(now()); await wait(0.05); if let s { copy(s, times: 1) } }
    await wait(5.3)   // it looks for the permission every five seconds
    for i in 0..<4 {   // at another moment of the half second each time
        await wait(0.13 * Double(i)); under = true; await wait(0.1)
        let s = "Pressed twice without a permission, number \(i)."
        await hit(s); await wait(0.14); await hit(s); under = false
        check(await comes() != nil && says().first == s, "without a permission: ⌘C C shows the card (\(i + 1))"); _ = close(); await wait(0.7)
        under = true; await wait(0.1); await hit("Once only, number \(i)."); under = false
        check(await comes() == nil, "and ⌘C once shows none (\(i + 1))")
        under = true; await wait(0.1); await hit("Held down, number \(i).")
        await wait(0.45); for _ in 0..<6 { copy("Held down, number \(i).", times: 1); await wait(0.09) }
        under = false; check(await comes() == nil, "nor does C held down (\(i + 1))")
    }
    CopyKeys.made = nil

    copy("A second sentence that some other app writes twice for one copy.")
    check(await comes() != nil, "English again: it shows")
    for _ in 0..<60 where words().isEmpty { await wait(0.1) }   // translated
    let one = badge()?.frame
    copy("A second sentence that some other app writes twice for one copy.", times: 1); await wait(0.8)
    check(badge()?.frame == one, "written once more: one card, where it was (\(one ?? .zero), \(badge()?.frame ?? .zero))")
    check(icon("Copy the original") && !says().contains("Something else was copied meanwhile"), "and its buttons still know their copy")

    let secret = "sk-ant-api03-" + String(repeating: "FAKEfake0123", count: 7) + "AA"
    copy(secret)
    check(await comes() == ["Mask"] && says() == [CopySecret.ends(secret)] && what() == "Copied · API key · \(secret.count) characters", "a made-up key: its ends and its length, and Mask \(says())")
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
    check(await comes() == ["More"] && says().count > 2 && copies().count == 2, "JSON: what is in it, nothing opens by itself")
    let before = NSApp.windows.filter(\.isVisible).count
    check(press("More"), "pressed"); await wait(0.5)
    check(NSApp.windows.filter(\.isVisible).count >= before && NSApp.windows.contains { $0 is TranslatePanelWindow && $0.isVisible }, "the panel opens on it")
    NSApp.windows.filter { $0 is TranslatePanelWindow }.forEach { $0.orderOut(nil) }; await wait(0.3)

    copy("1767225600")
    check(await comes() == ["More"] && says().contains { $0.contains("2026") }, "a timestamp: its date")

    var sent: [URL] = []
    clip.canSend = { true }; clip.onSend = { sent = $0 }   // nothing leaves this Mac
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("made up.txt")
    try? Data("x".utf8).write(to: file)
    was = says().first; board.clearContents(); board.writeObjects([file as NSURL]); clip.copiedTwice(since: now())
    check(await comes() == ["Send"] && says() == ["made up.txt"] && what() == "Copied · 1 file", "a file: its name, and Send")
    check(press("Send") && sent.map(\.lastPathComponent) == ["made up.txt"], "it hands over that file")
    clip.canSend = { false }; await wait(0.3)
    was = says().first; board.clearContents(); board.writeObjects([FileManager.default.temporaryDirectory as NSURL]); clip.copiedTwice(since: now())
    check(await comes() == [] && says().count == 1, "a file with nobody to send to: only its name")

    let own = "Cuộc họp đã dời sang chiều thứ Năm, nhớ báo mọi người nhé."
    copy(own)
    let langs = ["English", "Chinese", "Japanese", "Korean", "French"]
    check(await comes() == langs && says() == [own], "Vietnamese: what was copied, and a button for each language")
    await wait(0.6); check(says() == [own], "it is not translated by itself")
    check(press("English"), "pressed")
    for _ in 0..<60 where words().count != 7 { await wait(0.1) }
    print("     under it:", says().dropFirst(), words())
    check(words() == langs + ["Listen", "More"] && says().first == own && says().last?.lowercased().contains("meeting") == true, "the English comes in the same card")
    let first = says().last
    check(press("Japanese"), "pressed"); await wait(0.1)
    for _ in 0..<60 where words().count != 7 { await wait(0.1) }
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

    // Addresses and links; the network is a made-up one that says who asked for what.
    @MainActor func press(value: String) -> Bool {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return badge()?.contentView.map(all)?.first { String(describing: type(of: $0)).contains("ValueView") && $0.accessibilityLabel() == value }?.accessibilityPerformPress() ?? false
    }
    final class Asked: @unchecked Sendable { let lock = NSLock(); var all: [String] = []; func add(_ s: String) { lock.withLock { all.append(s) } } }
    let asked = Asked()
    let wires = NetWires(get: { u in
        asked.add(u.absoluteString)
        if u.host == "data.iana.org" { return .ok(Data(#"{"services":[[["com"],["https://registry.example/"]]]}"#.utf8)) }
        try? await Task.sleep(for: .seconds(0.4))
        return .ok(Data(#"{"ldhName":"example.com","events":[{"eventAction":"registration","eventDate":"1995-08-14T00:00:00Z"},{"eventAction":"expiration","eventDate":"2099-08-14T00:00:00Z"}]}"#.utf8))
    }, dns: { q in asked.add("dns \(q.kind) \(q.name)"); return q.kind == .a ? ["203.0.113.7"] : [] }, quad: { q, _ in
        asked.add("quad \(q.name)")
        return q.name.hasSuffix("example.com") ? NetReplyDNS(code: 0, recursion: true, authority: 0, records: ["8.8.4.4"]) : NetReplyDNS(code: 0, recursion: true, authority: 0, records: [q.name.hasPrefix("AS") ? "64500 | US | x | x | X - Made Up Hosting, US" : "64500 | 8.8.4.0/24 | US | x | x"])
    })
    let everyone: Set<String> = ["https://data.iana.org/rdap/dns.json", "https://registry.example/domain/example.com", "dns a example.com", "dns ns example.com", "dns mx example.com", "quad example.com", "quad 4.4.8.8.origin.asn.cymru.com", "quad AS64500.asn.cymru.com"]
    let opened = Asked()
    clip.netPage = { host in opened.add(host); try? await Task.sleep(for: .seconds(0.3)); return NetPage(state: .open(200), title: "Made Up Page", seconds: 0.3, host: host) }
    clip.netLookup = NetLookup(wires: wires); clip.handle(["copyLookup": false])
    copy("192.168.1.20:3190"); check(await comes() == [] && says() == ["192.168.1.20:3190", "Kind", "Private, at home or at work"] && what() == "Copied · IP address · IPv4", "a private address: what it is, nothing to press \(says())")
    let link = "https://docs.example.com/hidden/path?token=1"
    copy(link); check(await comes() == ["Check the page", "Look up"] && says().dropFirst() == ["Main domain", "example.com", "Full name", "docs.example.com", "Checking opens its home page, which then sees your IP"], "a link: its main domain \(says())")
    await wait(0.5); check(asked.all.isEmpty, "nobody was asked yet")
    check(press("Look up"), "pressed"); await wait(0.1)
    @MainActor func turning() -> Bool {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return badge()?.contentView.map(all)?.contains { $0 is NSProgressIndicator } ?? false
    }
    let still = badge()?.frame
    check(says().contains("Looking up…") && words() == ["Check the page", "More"] && turning(), "it says that it is looking, and something turns")
    check(press(value: "example.com") && board.string(forType: .string) == "example.com", "a click on a value copies it, also meanwhile")
    for _ in 0..<30 where turning() { await wait(0.1) }
    check(badge()?.frame == still, "nothing moved when the answers came: \(still ?? .zero), \(badge()?.frame ?? .zero)")
    check(says().contains("No bad signs found") && says().contains("Made Up Hosting"), "judged \(says())")
    check(says().contains("14 Aug 1995, 31 years ago") || says().contains { $0.hasPrefix("14 Aug 1995") }, "the answer is on the card \(says())")
    check(what() == "Original · Link" && Set(asked.all) == everyone, "asked about the main domain only: \(asked.all)")
    check(words() == ["Check the page", "More"] && press("More") && says().contains("8.8.4.4") && words() == ["Check the page"], "the rest, in the same card")
    check(!turning(), "nothing turns any more")
    check(opened.all.isEmpty && press("Check the page"), "the page is opened only on a press"); await wait(0.1)
    check(turning() && says().contains("Opening the home page…"), "and that is waited for")
    for _ in 0..<30 where turning() { await wait(0.1) }
    check(opened.all == ["docs.example.com"] && says().contains("Made Up Page") && says().contains("8.8.4.4") && words() == [], "its host, never the path \(opened.all)")
    check(icon("Copy the original") && board.string(forType: .string) == link && what() == "Copied · Link", "the link is back on the clipboard")
    let sofar = asked.all.count
    copy("https://www.example.com/other"); check(await comes() == ["Check the page", "More"] && asked.all.count == sofar, "known already: at once, and nobody is asked again")
    clip.handle(["copyLookup": true]); clip.netLookup = NetLookup(wires: wires)
    copy("https://example.com/by-itself"); check(await comes() != nil, "switched on"); await wait(0.9)
    check(asked.all.count == sofar + everyone.count && says().contains { $0.hasPrefix("14 Aug 1995") }, "it looks up by itself, on the second ⌘C")
    copy("https://admin:Fak3Passw0rd@example.com/x"); check(await comes() == ["Mask"] && !says().contains("Main domain") && asked.all.count == sofar + everyone.count, "a password in a link: as before, and nobody is asked")
    clip.handle(["copyLookup": false])

    copy("Fake!Pass2026"); check(await comes() == [] && says() == ["Fa\(CopySecret.dots)26"] && what() == "Copied · Could be a password · 13 characters", "a password alone: a guess, with its ends")
    let picture = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
    was = says().first; board.clearContents(); board.writeObjects([picture]); clip.copiedTwice(since: now()); check(await comes() == [] && what() == "Copied · Picture" && says().first?.contains(" × ") == true, "a picture: its size (\(says()))")

    // Correcting the text on the card.
    // The result is taken, then the original comes back as it was.
    let again = "The parcel will arrive on Monday before noon, please stay at home."
    copy(again); _ = await comes()
    for _ in 0..<60 where words() != ["Listen", "More"] { await wait(0.1) }
    check(what().hasPrefix("Copied · ") && copies() == ["Copy the original", "Copy the result"], "a copy button after each of the two")
    let result = says().last ?? "", place = badge()?.frame
    check(icon("Copy the result"), "pressed"); await wait(0.3)
    check(board.string(forType: .string) == result && copies() == ["Copy the original", "Copied"] && words() == ["Listen", "More"] && what().hasPrefix("Original · "), "the translation is copied, the card stays \(copies())")
    check(badge()?.frame.size == place?.size && says() == [again, result], "nothing moves, both are still there")
    check(icon("Copy the original"), "pressed"); await wait(0.3)
    check(board.string(forType: .string) == again && copies() == ["Copied", "Copy the result"] && what().hasPrefix("Copied · "), "the original is on the clipboard again")
    check(icon("Copy the result"), "pressed"); await wait(0.3)
    check(board.string(forType: .string) == result && Set(history().prefix(2)) == [result, again], "back and forth, none of it a new copy")
    let styled = "The invoice was paid on Tuesday, so there is nothing left to do."
    was = says().first; board.clearContents(); board.setString("<b>\(styled)</b>", forType: .html); board.setString(styled, forType: .string); clip.copiedTwice(since: now()); _ = await comes()
    for _ in 0..<60 where words().count != 2 { await wait(0.1) }
    check(icon("Copy the result") && board.string(forType: .html) == nil && icon("Copy the original") && board.string(forType: .html) == "<b>\(styled)</b>", "the original comes back with its formatting")
    _ = parts().first { $0.accessibilityLabel() == "Edit before pasting" }?.accessibilityPerformPress(); await wait(0.2); key(36, "\r"); await wait(0.3)
    check(board.string(forType: .html) != nil && !says().contains("Something else was copied meanwhile"), "and can still be corrected")
    _ = close(); await wait(0.2)

    let wrong = "The meating has moved\nto Friday morning, please tell everybody about it."
    rich(wrong); _ = await comes()
    check(pencil() != nil, "a text has a pencil")
    var n = board.changeCount
    check(pencil()?.accessibilityPerformPress() == true, "pressed"); await wait(0.3)
    check(field()?.string == wrong, "the whole text is in a field")
    check(says().contains("Saving drops the formatting") && words() == ["Save", "Cancel"], "it says that the formatting goes")
    field()?.setSelectedRange((wrong as NSString).range(of: "meating")); field()?.setMarkedText("mee", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    key(36, "\r"); await wait(0.1)
    check(field() != nil && board.changeCount == n, "Return while an input method composes saves nothing")
    if field()?.hasMarkedText() == true { field()?.insertText("meeting", replacementRange: NSRange(location: NSNotFound, length: 0)) }
    check(field()?.string == wrong.replacingOccurrences(of: "meating", with: "meeting"), "the word is corrected (\(field()?.string ?? ""))")
    field()?.setSelectedRange(NSRange(location: ((field()?.string ?? "") as NSString).length, length: 0))
    key(36, "\r", .shift); field()?.insertText("Thanks!", replacementRange: NSRange(location: NSNotFound, length: 0))
    let right = wrong.replacingOccurrences(of: "meating", with: "meeting") + "\nThanks!"
    check(field()?.string == right, "⇧Return is a new line")
    await wait(11)
    check(field() != nil && board.changeCount == n, "it does not go by itself, and nothing is written yet")
    key(36, "\r"); await wait(0.5)
    check(board.string(forType: .string) == right && board.string(forType: .html) == nil, "Return: ⌘V pastes the corrected text")
    check(Array(history().prefix(2)) == [right, wrong], "⌘⇧V has it first and the original under it")
    n = board.changeCount
    for _ in 0..<50 where words().isEmpty { await wait(0.1) }
    print("     after it:", says())
    check(says().contains { $0.hasPrefix("Changed: ⌘V pastes this") && $0.contains("without formatting") } && says().last != wrong && words() == ["Listen", "More"], "the card says so and translates the new text")
    check(says().last?.contains("Friday") == false && says().last?.isEmpty == false && board.changeCount == n && Array(history().prefix(2)) == [right, wrong], "its own write is no new copy")

    rich("A sentence with a style that nobody changes in the end."); _ = await comes(); n = board.changeCount
    _ = pencil()?.accessibilityPerformPress(); await wait(0.2); key(36, "\r"); await wait(0.3)
    check(field() == nil && board.changeCount == n && board.string(forType: .html) != nil, "saved unchanged: the clipboard is not touched")
    _ = pencil()?.accessibilityPerformPress(); await wait(0.2); field()?.insertText("no", replacementRange: NSRange(location: 0, length: 1)); key(53, "\u{1b}"); await wait(0.3)
    check(field() == nil && board.changeCount == n && badge() != nil, "Esc: the clipboard as it was, the card is back")
    _ = pencil()?.accessibilityPerformPress(); await wait(0.2); key(0, "a", .command); key(7, "x", .command); await wait(0.1)
    check(field()?.string == "" && board.string(forType: .html) == nil, "⌘A and ⌘X work in the field")
    key(36, "\r"); await wait(0.1); check(field() != nil && says().contains("Nothing to paste yet"), "an empty text is not saved")
    key(9, "v", .command); check(field()?.string.hasPrefix("A sentence") == true, "⌘V too")
    key(53, "\u{1b}"); await wait(0.3)
    check(board.string(forType: .html)?.contains("nobody changes") == true, "Esc after ⌘X: what was copied is back, with its style")

    copy("One more made up sentence that is going to be corrected."); _ = await comes()
    _ = pencil()?.accessibilityPerformPress(); await wait(0.2); field()?.insertText("Corrected. ", replacementRange: NSRange(location: 0, length: 0))
    board.clearContents(); board.setString("something newer", forType: .string); await wait(1)
    check(field() != nil, "copied elsewhere meanwhile: the field stays")
    key(36, "\r"); await wait(0.1); key(36, "\r"); await wait(0.1)
    check(board.string(forType: .string) == "something newer" && says().contains("Something else was copied meanwhile") && words() == ["Use my text", "Keep the new copy"], "Return asks, twice too, and writes nothing")
    check(press("Keep the new copy"), "pressed"); await wait(0.3)
    check(board.string(forType: .string) == "something newer" && badge() == nil, "the newer one is kept")
    copy("Yet another made up sentence that is going to be corrected."); _ = await comes()
    _ = pencil()?.accessibilityPerformPress(); await wait(0.2); field()?.insertText("Mine. ", replacementRange: NSRange(location: 0, length: 0))
    board.clearContents(); board.setString("newer again", forType: .string); await wait(0.6); key(36, "\r"); await wait(0.1)
    check(press("Use my text"), "pressed"); await wait(0.4)
    check(board.string(forType: .string)?.hasPrefix("Mine. Yet another") == true && history().contains("newer again"), "or the corrected one is used; the newer stays in ⌘⇧V")

    let long = (1...400).map { "made up line \($0) of a long text" }.joined(separator: "\n")
    copy(long); _ = await comes(); _ = pencil()?.accessibilityPerformPress(); await wait(0.3)
    check(field()?.string == long && (badge()?.frame.height ?? 999) < 360, "a long text is whole and scrolls (\(Int(badge()?.frame.height ?? 0)) high)")
    key(53, "\u{1b}"); await wait(0.2)

    // A secret: hidden in the field until Show, and blanks around it.
    @MainActor func everything() -> String {   // all that VoiceOver could read, not only what is drawn
        func all(_ v: NSView) -> [String] { [v.accessibilityLabel(), v.accessibilityValue() as? String, v.toolTip, (v as? NSTextView)?.string].compactMap { $0 } + v.subviews.flatMap(all) }
        return badge()?.contentView.map(all)?.joined(separator: "|") ?? ""
    }
    copy(secret); _ = await comes(); n = board.changeCount
    check(!everything().contains("0123FAKE"), "nothing of the middle for VoiceOver either")
    _ = pencil()?.accessibilityPerformPress(); await wait(0.3)
    check(field() != nil && words() == ["Save", "Cancel", "Show"] && !everything().contains("FAKE"), "the field opens hidden")
    key(0, "a", .command); key(8, "c", .command); key(9, "v", .command); key(0, "a")
    check(board.changeCount == n && !everything().contains("FAKE"), "nothing is typed, copied or pasted while it is hidden")
    check(press("Show"), "pressed"); check(field()?.string == secret && words() == ["Save", "Cancel", "Hide"], "Show: the whole of it")
    field()?.insertText("X", replacementRange: NSRange(location: (secret as NSString).length, length: 0))
    check(press("Hide"), "pressed"); check(!everything().contains("FAKE"), "Hide: gone from the field")
    key(36, "\r"); await wait(0.6)
    check(board.string(forType: .string) == secret + "X" && says().contains(CopySecret.ends(secret + "X")) && !everything().contains("0123FAKE"), "saved while hidden: corrected, and masked on the card")
    _ = pencil()?.accessibilityPerformPress(); await wait(0.2); check(press("Show"), "pressed")
    field()?.string = "now it is only plain words"; key(36, "\r"); await wait(0.6)
    check(!everything().contains("plain words") && words().allSatisfy { $0 != "Listen" }, "corrected into something else: still not shown or translated")

    copy("Fake!Pass2027\n"); _ = await comes()
    check(says().contains("There is a line break after it") && words() == ["Remove it"], "a line break after a password is pointed out")
    check(board.string(forType: .string) == "Fake!Pass2027\n", "not removed by itself")
    check(press("Remove it"), "pressed"); await wait(0.6)
    check(board.string(forType: .string) == "Fake!Pass2027" && !says().contains("There is a line break after it") && Array(history().prefix(2)) == ["Fake!Pass2027", "Fake!Pass2027\n"], "one press: gone, the original under it")
    copy("Fake!Pass2028 "); _ = await comes()
    board.clearContents(); board.setString("private", forType: .string); board.setString("", forType: .init("org.nspasteboard.ConcealedType")); await wait(0.8)
    check(what().contains("Could be a password"), "a private copy shows no card")
    check(press("Remove it"), "pressed"); await wait(0.3)
    check(board.string(forType: .string) == "private" && says().contains("Something else was copied meanwhile") && !everything().contains("private"), "and is not overwritten by an older card")
    copy((1...6).map { "KEY_\($0)_TOKEN=Fake\($0)value\($0)23456789" }.joined(separator: "\n")); _ = await comes()
    check(says().contains("+3 more") && says().filter { $0 == "Token" }.count == 3 && !everything().contains("value"), "six: three and how many more")


    for i in 0..<6 { copy("This is made up sentence number \(i) that nobody wants to translate."); check(await comes() != nil, "asked for, it shows (\(i + 1))"); check(close(), "closed by hand"); await wait(0.2) }
    CopyMemory(defaults: .standard).set(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "", on: false)
    let state = clip.snapshot()["copyButton"] as? [String: Any], apps = state?["apps"] as? [[String: Any]] ?? []
    check(apps.count == 1, "the settings list the app where it is off")
    copy("This made up sentence is copied where the card is off."); check(await comes() == nil, "off for the app in front: nothing, also on ⌘C C")
    if let id = apps.first?["id"] as? String { clip.handle(["copyApp": id, "on": true]) }
    copy("This made up sentence is copied where the card is on again."); check(await comes() != nil, "on again: it shows")
    clip.handle(["copyButton": false]); copy("This made up sentence is copied while the card is off."); check(await comes() == nil, "off everywhere: nothing")
    clip.handle(["copyButton": true])
    end()
}

/// The translate panel, as it opens on a text and on a decoded value.
@MainActor func panels(_ dir: URL) {
    for lang in Lang.allCases { for dark in [false, true] {
        Lang.override = lang; app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let text = "The meeting has moved to Thursday afternoon. Please tell the others, and bring the printed plan with you."
        let entry = DictEntry(head: "meeting", ipa: "ˈmiːtɪŋ", groups: [.init(pos: "danh từ", senses: [.init(text: "cuộc họp, cuộc gặp", example: "a meeting of the board"), .init(text: "cuộc mít tinh", example: nil)])], synonyms: "gathering, assembly")
        let slots = [TranslateSlot(engine: .apple, text: "Cuộc họp đã dời sang chiều thứ Năm. Vui lòng báo cho những người khác và mang theo bản kế hoạch đã in.", terms: [], error: nil, loading: false)]
        for (name, act) in [("translate", { (p: TranslatePanel) in p.showSlots(source: text, slots: slots, entry: entry, direction: L("English → Vietnamese", "Anh → Việt"), speech: "en-US", notice: nil) }),
                            ("decode", { p in if let d = SelectionDecode.decode("1767225600", disabled: []) { p.showDecoded(source: "1767225600", d, takeKeys: false) } })] {
            let p = TranslatePanel(); p.onEngines = { _, _ in }; act(p)
            RunLoop.main.run(until: Date().addingTimeInterval(0.9))
            if let v = app.windows.first(where: { $0 is TranslatePanelWindow && $0.isVisible })?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("panel-\(name)-\(lang.rawValue)-\(dark ? "dark" : "light").png"))
            }
            p.close()
        }
    } }
}
if let i = args.firstIndex(of: "--panels") { MainActor.assumeIsolated { Beyond.start(); panels(URL(fileURLWithPath: args[i + 1])) }; exit(0) }
if let i = args.firstIndex(of: "--badges") {
    MainActor.assumeIsolated { badges(URL(fileURLWithPath: args[i + 1])); badges(URL(fileURLWithPath: args[i + 1]), only: "net") }; exit(0)
}
if args.contains("--made-up-habits") {
    let m = CopyMemory(defaults: .standard)
    m.set("com.apple.Notes", on: false)
    UserDefaults.standard.synchronize(); exit(0)
}
BadgePlace.below = !args.contains { $0.hasPrefix("--") }   // tried by hand: the installed app shows its card above the pointer
if args.contains("--live") || args.contains("--offscreen") {   // before the app looks at the clipboard for the first time
    method_exchangeImplementations(class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general))!, class_getClassMethod(NSPasteboard.self, #selector(NSPasteboard.ownBoard))!)
}
if args.contains("--offscreen") {
    MainActor.assumeIsolated {
        Beyond.start()
        let clip = ClipController()
        clip.watchCopies()
        Task { @MainActor in await live(nil, clip) }
    }
    app.run()
}
let delegate = AppDelegate()
app.delegate = delegate
/// By hand: while ⌘ is down and a second more, what CopyKeys has to go by, into keys.log in the trial's own folder. Numbers only: no key, no text.
@MainActor enum KeyLog {
    static var last = "", lines = 0, timer: Timer?, command = -10.0
    static func start() {
        let file = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("keys.log"), s = CGEventSourceStateID.combinedSessionState
        FileManager.default.createFile(atPath: file.path, contents: Data("accessibility \(AXIsProcessTrusted()), input monitoring \(CGPreflightListenEventAccess())\n".utf8))
        guard let out = try? FileHandle(forWritingTo: file) else { return }
        _ = try? out.seekToEnd()
        let t = Timer(timeInterval: 0.02, repeats: true) { _ in MainActor.assumeIsolated {
            let up = ProcessInfo.processInfo.systemUptime, held = CGEventSource.flagsState(s).contains(.maskCommand)
            if held { command = up }
            guard up - command < 1, lines < 5_000 else { return }
            let now = "⌘ \(held) down \(CGEventSource.counterForEventType(s, eventType: .keyDown)) up \(CGEventSource.counterForEventType(s, eventType: .keyUp)) clipboard \(NSPasteboard.general.changeCount) active \(NSApp.isActive) key window \(NSApp.keyWindow != nil)"
            guard now != last else { return }
            last = now; lines += 1
            out.write(Data((String(format: "%.2f ", ProcessInfo.processInfo.systemUptime) + now + "\n").utf8))
        } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
}
if BadgePlace.below { MainActor.assumeIsolated { KeyLog.start() } }
if BadgePlace.below { MainActor.assumeIsolated {   // by hand: the real network, and made-up answers about example.org (five days old) and example.net (nobody answers)
    let real = NetWires.real
    func made(_ s: String) -> Bool { s.hasSuffix("example.org") || s.hasSuffix("example.net") }
    delegate.clipController.netLookup = NetLookup(wires: NetWires(get: { u in
        guard made(u.path) else { return await real.get(u) }
        try? await Task.sleep(for: .seconds(1.2))
        let f = ISO8601DateFormatter()
        return u.path.hasSuffix("net") ? .silent : .ok(Data(#"{"ldhName":"example.org","events":[{"eventAction":"registration","eventDate":"\#(f.string(from: Date().addingTimeInterval(-5 * 86_400)))"}],"entities":[{"roles":["registrar"],"vcardArray":["vcard",[["fn",{},"text","Made Up Registrar"]]]}]}"#.utf8))
    }, dns: { q in q.name.hasSuffix("example.net") ? nil : await real.dns(q) }, quad: { q, filtered in q.name.hasSuffix("example.net") ? nil : await real.quad(q, filtered) }),
    popular: { made($0) ? nil : PopularSites.shared.among($0) })
} }
if args.contains("--live") { Task { @MainActor in await live(delegate, delegate.clipController) } }
app.run()
