import AppKit
import CryptoKit
import UniformTypeIdentifiers
import Vision

/// What the buddy does besides the chat and the strip: your reminders, the focus timer, finished commands, what you
/// copied, the ports you watch, the Mac's state in its face, holiday hats, petting, things dropped on it, strolls and
/// sitting on your window. It only notices things and holds the timers: every word goes through the company's one gate
/// (BuddyManners), so how lively it is decides what you see. Exists only while the buddy is on.
@MainActor final class BuddyLife {
    private weak var company: BuddyCompany?, view: BuddyView?, panel: BuddyPanel?, chat: BuddyChat?
    var decodedKind: (String) -> String? = { _ in nil }
    var openDecoded: (String) -> Void = { _ in }
    var translate: (String) -> Void = { _ in }
    var showChat: () -> Void = {}
    /// Sends a file to a paired buddy (BuddyShare).
    var sendFile: (URL) -> Void = { _ in }
    /// A window of the buddy's is open: the chat, messages, news or the right-click panel.
    var occupied: () -> Bool = { false }
    var onChange: () -> Void = {}

    private var book = ReminderBook(BuddySettings.reminders), due: Timer?
    private var focusEnds: Timer?
    private(set) var focusUntil: Date?
    private var doneLimit = DoneLimit(), clip = ClipSense(), ports = PortWatch(), portTimer: Timer?, mac = MacMood(), heldMood: Mood?
    private var dayAt = -Double.infinity
    private var walkPlan: Timer?, stepper: Stepper?, walkFrom: CGPoint?, perchTimer: Timer?, perchedAt: CGPoint?, perchPause = -Double.infinity
    private var streak = WorkStreak(), workTimer: Timer?
    private var woke: NSObjectProtocol?

    init(company: BuddyCompany, view: BuddyView, panel: BuddyPanel, chat: BuddyChat) {
        self.company = company; self.view = view; self.panel = panel; self.chat = chat
        company.startFocus = { [weak self] in self?.focus(minutes: 25) }
        company.onReading = { [weak self] in self?.read($0) }
        view.onPet = { [weak self] in self?.petted() }
        view.onDrop = { [weak self] in self?.dropped($0) }
        view.onScene = { [weak self] on in self?.company?.scene(on); if !on { self?.sceneWatch?.invalidate(); self?.sceneWatch = nil; self?.sceneOver = ProcessInfo.processInfo.systemUptime; self?.onSceneOver() } }
        view.maySurprise = { [weak self] in self?.surpriseSide() }
        view.surprise = { [weak self] in self?.surprise() }
        plan.started(now: now)
        // A reminder due while the Mac slept is said when it wakes.
        woke = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
        schedule()
        watchPorts()
        watchWork()
        levelChanged()
    }

    func stop() {
        for t in [due, focusEnds, portTimer, walkPlan, perchTimer, workTimer] { t?.invalidate() }
        due = nil; focusEnds = nil; portTimer = nil; walkPlan = nil; perchTimer = nil; workTimer = nil
        endWalk(); view?.endScene()
        if let woke { NSWorkspace.shared.notificationCenter.removeObserver(woke) }
        woke = nil
        view?.day = nil
    }

    private var now: Double { Date().timeIntervalSince1970 }
    private func allowed(_ c: BuddyCue) -> BuddyManners.Form? {
        if case .now(let f) = company?.allows(c) { return f }
        return nil
    }

    /// The level or the perch switch changed: the wordless things start or stop. `picked`: you chose the level just now,
    /// so the first stroll comes soon and you see what it does.
    func levelChanged(picked: Bool = false) {
        dayAt = -.infinity
        if allowed(.dayHat) == nil || !BuddySettings.holidays { view?.day = nil }
        if allowed(.macMood) == nil, let m = heldMood, view?.mood == m { view?.mood = nil; heldMood = nil }
        if allowed(.stroll) == nil { endWalk() }
        if stepper == nil { planWalk(picked ? BuddyWalk.first : BuddyWalk.every) }
        watchPerch()
    }

    // MARK: Reminders you set

    var reminders: [BuddyReminder] { book.items }

    /// "nhắc tôi 15:30 gọi anh A" in the chat: set here, nothing sent anywhere. nil when it is not a reminder.
    func remind(_ text: String) -> String? {
        guard let r = ReminderWords.read(text, now: Date()) else { return nil }
        let item = BuddyReminder(id: UUID().uuidString, at: r.at.timeIntervalSince1970, what: r.what)
        guard book.add(item) else {
            return L("You already have \(ReminderBook.most) reminders. Remove one first: right-click the buddy › Your reminders.",
                     "Bạn đã có \(ReminderBook.most) lời hẹn. Xoá bớt một cái trước: chuột phải vào nhân vật › Lời hẹn.")
        }
        save(); schedule(); onChange()
        let what = r.what.isEmpty ? "" : ": " + r.what
        return L("Set for \(Self.when(r.at))\(what). It stays on this Mac; remove it with right-click › Your reminders.",
                 "Đã hẹn \(Self.when(r.at))\(what). Lời hẹn chỉ nằm trên máy này; xoá trong chuột phải › Lời hẹn.")
    }

    func forget(_ id: String) { book.remove(id); save(); schedule(); onChange() }
    /// Undo of a removal. False when the list is full again.
    func restore(_ r: BuddyReminder) -> Bool {
        guard book.add(r) else { return false }
        save(); schedule(); onChange()
        return true
    }

    static func when(_ d: Date, cal: Calendar = .current) -> String {
        let f = DateFormatter(); f.dateFormat = "H:mm"
        let t = f.string(from: d)
        if cal.isDateInToday(d) { return L("\(t) today", "\(t) hôm nay") }
        if cal.isDateInTomorrow(d) { return L("\(t) tomorrow", "\(t) ngày mai") }
        f.dateFormat = "d/M"
        return "\(t) \(f.string(from: d))"
    }

    private func save() { BuddySettings.reminders = book.items }

    /// Says what is due (late ones as missed) and sets the one timer for the next.
    private func schedule() {
        due?.invalidate(); due = nil
        let items = book.due(now)
        if !items.isEmpty {
            save(); BuddyToday.shared.said(items.map(\.item)); onChange()
            for (r, late) in items {
                company?.post(.reminder, title: ReminderBook.title(r, late: late),
                              detail: r.what.isEmpty ? L("The time you set has come.", "Đã tới giờ bạn hẹn.") : r.what)
            }
        }
        guard let at = book.nextAt else { return }
        let t = Timer(fire: Date(timeIntervalSince1970: at), interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.schedule() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        due = t
    }

    // MARK: Focus

    /// nil stops it. While it runs, tips and things that can wait wait; your reminders still come.
    func focus(minutes: Int?) {
        focusEnds?.invalidate(); focusEnds = nil
        guard let m = minutes else { focusUntil = nil; company?.focus(until: nil); onChange(); return }
        let until = Date().addingTimeInterval(Double(m) * 60)
        focusUntil = until
        company?.focus(until: until)
        view?.react(.working, for: 2)
        let t = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.focusDone(m) } }
        RunLoop.main.add(t, forMode: .common)
        focusEnds = t
        onChange()
    }

    private func focusDone(_ minutes: Int) {
        focusUntil = nil; focusEnds = nil
        company?.focus(until: nil)
        company?.post(.focusEnd, title: L("\(minutes) minutes of focus are up", "Hết \(minutes) phút tập trung"),
                      detail: L("Stand up and rest your eyes for 5 minutes.", "Đứng dậy, cho mắt nghỉ 5 phút nhé."))
        onChange()
    }

    // MARK: A command you marked

    func done(_ url: URL) {
        guard let n = DoneNote.read(url), doneLimit.allow(now) else { return }
        company?.post(.done, title: n.headline, detail: n.detail)
    }

    // MARK: What you copied

    func copied(_ text: String) {
        // Copied inside Dev Buddy (the chat, a decoded value): it knows already.
        guard !NSRunningApplication.current.isActive, let company, let form = allowed(.clipboard),
              let h = clip.offer(text, decoded: decodedKind(text), level: company.level, now: now) else { return }
        let open: () -> Void = h.ask ? { [weak self] in self?.ask(L("Explain this error:", "Giải thích lỗi này giúp tôi:"), text) }
                                     : { [weak self] in self?.openDecoded(text) }
        company.spoke(.clipboard, form)
        if form == .badge {
            company.sign("\(h.kind) · \(h.action)", icon: h.ask ? "text.bubble" : "wand.and.stars", act: open)
        } else {
            company.answer(BuddyNotice(topic: nil, title: L("You copied: \(h.kind)", "Bạn vừa chép: \(h.kind)"), detail: "",
                                       button: h.action, place: .here, cue: .clipboard), main: open)
        }
    }

    /// Puts it in the chat box with a question in front. You send it yourself, or not.
    private func ask(_ question: String, _ text: String) {
        guard let chat else { return }
        chat.mode = .talk
        chat.draft = question + "\n" + String(text.prefix(20_000))
        showChat()
    }

    // MARK: Ports you watch

    func portsChanged() { ports = PortWatch(); watchPorts() }

    private func watchPorts() {
        portTimer?.invalidate(); portTimer = nil
        guard !BuddySettings.ports.isEmpty else { return }
        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.lookAtPorts() } }
        t.tolerance = 3
        RunLoop.main.add(t, forMode: .common)
        portTimer = t
        lookAtPorts()
    }

    private func lookAtPorts() {
        guard view?.ticking == true else { return }   // nobody can see it: the next look after it is seen again
        let pins = Set(BuddySettings.ports)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let open = Ports.listening()
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self else { return }
                for e in self.ports.see(open, pinned: pins) { self.company?.post(.port, title: e.title, detail: "") }
            } }
        }
    }

    // MARK: The Mac in the face, and the day

    /// Every reading the strip gets (no timer of its own).
    private func read(_ r: BuddyReading) {
        guard let view, let chat else { return }
        let t = ProcessInfo.processInfo.systemUptime
        if now - dayAt >= 3600 { dayAt = now; view.day = allowed(.dayHat) != nil && BuddySettings.holidays ? BuddyDay.on(Date()) : nil }
        guard allowed(.macMood) != nil else { return }
        // Late nights make it sleepy only when it is lively: a sleeping buddy all evening is too much otherwise.
        let hour = company?.level == .lively ? Calendar.current.component(.hour, from: Date()) : 12
        let (hold, flash) = mac.read(cpu: r.cpu, battery: r.battery, onAC: r.onAC, online: nil, hour: hour, now: t)
        // The chat's own moods come first; this only fills the quiet in between.
        if chat.free, !chat.busy, view.mood == nil || view.mood == heldMood, view.mood != hold {
            view.mood = hold; heldMood = hold
        }
        if let flash, chat.free { view.react(flash, for: 2) }
    }

    // MARK: Petting

    private func petted() {
        BuddySettings.pets += 1
        view?.react(.happy, for: 2.5)
    }

    // MARK: Dropped on it

    private func dropped(_ d: BuddyDrop) {
        let thing: DropThing, name: String
        switch d {
        case .text(let s): thing = .text(s); name = L("Text", "Đoạn chữ")
        case .image: thing = .image; name = L("Picture", "Ảnh")
        case .file(let u):
            let bytes = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let isText = (try? u.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .text) ?? false
            thing = .file(name: u.lastPathComponent, bytes: bytes, isText: isText); name = u.lastPathComponent
        }
        let decodable: Bool = if case .text(let s) = d { decodedKind(s) != nil } else { false }
        let offers = DropAction.offers(for: thing, decodable: decodable, file: Self.fileOf(d) != nil)
        view?.react(.happy, for: 1.5)
        company?.answer(BuddyNotice(topic: nil, title: L("What shall I do with it?", "Làm gì với cái này?"), detail: name, button: "", place: .none,
                                    cue: .dropped, choices: offers.map(\.title)),
                        pick: { [weak self] i in if offers.indices.contains(i) { self?.run(offers[i], d) } })
    }

    private func run(_ a: DropAction, _ d: BuddyDrop) {
        switch (a, d) {
        case (.decode, .text(let s)): openDecoded(s)
        case (.translate, .text(let s)): translate(s)
        case (.ask, .text(let s)): ask(L("About this:", "Về đoạn này:"), s)
        case (.ask, .file(let u)):
            guard let s = try? String(contentsOf: u, encoding: .utf8) else { company?.say(L("It is not plain text", "File này không phải chữ thường"), u.lastPathComponent); return }
            ask(L("About the file \(u.lastPathComponent):", "Về file \(u.lastPathComponent):"), s)
        case (.readText, .image(let img, _)): readText(img)
        case (.hash, .file(let u)): hash(u)
        case (.send, _): if let u = Self.fileOf(d) { sendFile(u) }
        default: break
        }
    }
    private static func fileOf(_ d: BuddyDrop) -> URL? {
        switch d {
        case .file(let u), .image(_, let u?): u
        default: nil
        }
    }

    /// Words on a picture, read on this Mac (Vision); nothing is sent.
    private func readText(_ img: NSImage) {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate; r.usesLanguageCorrection = true
            r.recognitionLanguages = ["vi-VN", "en-US"]
            try? VNImageRequestHandler(cgImage: cg).perform([r])
            let text = (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self else { return }
                guard !text.isEmpty else { self.company?.say(L("No text found in it", "Không thấy chữ trong ảnh"), ""); return }
                self.company?.answer(BuddyNotice(topic: nil, title: L("Text in the picture", "Chữ trong ảnh"), detail: String(text.prefix(240)),
                                                 button: L("Copy all", "Chép hết"), place: .here, cue: .dropped),
                                     main: { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) })
            } }
        }
    }

    /// Size and SHA-256, read on this Mac in pieces (a big file is not loaded whole).
    private func hash(_ u: URL) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var h = SHA256(), size = 0
            if let f = try? FileHandle(forReadingFrom: u) {
                while let chunk = try? f.read(upToCount: 1 << 20), !chunk.isEmpty { h.update(data: chunk); size += chunk.count }
                try? f.close()
            }
            let hex = h.finalize().map { String(format: "%02x", $0) }.joined()
            let sizeText = BuddyStorage.bytes(Int64(size))
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self?.company?.answer(BuddyNotice(topic: nil, title: u.lastPathComponent, detail: "\(sizeText) · SHA-256 \(hex.prefix(12))…\(hex.suffix(6))",
                                                  button: L("Copy SHA-256", "Chép SHA-256"), place: .here, cue: .dropped),
                                      main: { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(hex, forType: .string) })
            } }
        }
    }

    // MARK: Strolls (lively)

    private func planWalk(_ wait: ClosedRange<Double> = BuddyWalk.every) {
        walkPlan?.invalidate(); walkPlan = nil
        guard company?.level == .lively else { return }
        let t = Timer(timeInterval: Double.random(in: wait), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stroll() } }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        walkPlan = t
    }

    /// A walk along the bottom of its screen and back, when nothing else is going on: it steps, bobs and leans, the
    /// window moves with every frame of the screen, and the strip stays where it was.
    private func stroll() {
        guard let panel, let view, allowed(.stroll) != nil, !view.quiet, stepper == nil, view.ticking, view.home == nil, !view.exercising, !view.busy,
              chat?.shown != true, let area = panel.screen?.visibleFrame else { return planWalk(BuddyWalk.retry) }
        planWalk()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        // Up on a window or in the air it cannot walk, so it does a few pull-ups instead; on the ground, now and then too.
        if perchedAt != nil || !BuddyWalk.grounded(panel.frame, area: area) || Double.random(in: 0...1) < BuddyWalk.workoutShare { view.workout(); return }
        let start = panel.frame.origin, width = Double(panel.frame.width)
        let toRight = Double(start.x) + width / 2 < Double(area.midX)   // toward the middle of the screen
        let length = BuddyWalk.reach(area: area, pick: .random(in: 0...1)), leg = length / Walking.speed, pause = 1.6
        let lo = Double(area.minX) + 8, hi = Double(area.maxX) - width - 8, way = toRight ? 1.0 : -1.0
        walkFrom = start
        company?.anchor = start; company?.moving = true
        view.walking = toRight
        let began = CACurrentMediaTime()
        stepper = Stepper(view: view) { [weak self] time in
            guard let self, let panel = self.panel, let view = self.view else { return false }
            if view.home != nil { self.endWalk(home: false); return false }   // picked up: it stays in the hand
            let t = time - began, out: Double
            if t < leg { out = Walking.along(t / leg); view.walking = toRight }
            else if t < leg + pause { out = 1; if view.walking != nil { view.walking = nil; view.react(.curious, for: pause) } }   // looks around
            else if t < 2 * leg + pause { out = 1 - Walking.along((t - leg - pause) / leg); view.walking = !toRight }
            else { self.endWalk(said: true); return false }
            let x = min(hi, max(lo, Double(start.x) + way * length * out))
            panel.setFrameOrigin(CGPoint(x: x, y: start.y)); self.company?.place()
            return true
        }
    }

    /// The walk ends: back where it started (or left where it was put down), the strip and its words free again.
    /// `said`: it came back by itself, so what waited may be said now (not when the chat or the menu is opening).
    private func endWalk(home: Bool = true, said: Bool = false) {
        stepper?.stop(); stepper = nil
        guard let from = walkFrom else { return }
        walkFrom = nil
        view?.walking = nil
        if home { panel?.setFrameOrigin(from) }
        company?.anchor = perchedAt == nil ? nil : company?.anchor; company?.moving = false; company?.place()
        if said { company?.speak() }
    }

    /// The chat opens or it is clicked: a walk under way ends at once, back at its place.
    func stopWalk() { endWalk(); view?.endScene() }

    /// Picked up: any walk or perch stops where it is, and perching waits two minutes.
    func carried() {
        endWalk(home: false)
        if perchedAt != nil { perchedAt = nil; company?.anchor = nil }
        perchPause = now + 120
    }

    // MARK: Holiday scenes (BuddyHoliday)

    private var plan = BuddySettings.holidayPlan
    private var sceneWatch: Timer?, sceneOver = -Double.infinity

    /// Looked at every half minute with the work clock, so nothing runs between scenes: plays the day's next scene when it is
    /// due and nothing else is going on; else it waits for a better moment.
    private func celebrate() {
        guard BuddySettings.holidays, let view else { return }
        let d = Date(), c = HolidaySeason.calendar, was = plan
        let scene = plan.due(HolidaySeason.on(d), day: c.ordinality(of: .day, in: .era, for: d) ?? 0, hour: c.component(.hour, from: d), now: now, pick: .random(in: 0...1))
        defer { if plan != was { BuddySettings.holidayPlan = plan } }
        guard let scene, stepper == nil, view.canPlay(asked: false), free() else { return }
        if start(scene, asked: false) { plan.played(scene, now: now, pick: .random(in: 0...1)) }
    }

    /// By itself: nobody else is looking, and not in Remote mode, where every frame goes over the network.
    private func free() -> Bool { allowed(.holiday) != nil && !WorkMode.shared.isRemote && undisturbed() }
    /// The front window does not fill the screen, and nothing of the buddy's is open.
    private func undisturbed() -> Bool { !occupied() && !Self.fullScreen(on: panel?.screen) }

    /// The pointer rests on the buddy on a holiday: the side its scene would play on, or nil. At any level and hour, in Remote mode too, but not
    /// while you type, present, focus or have asked for quiet, nor right after another scene.
    private func surpriseSide() -> CGFloat? {
        guard BuddySettings.holidays, HolidaySeason.on(Date()) != nil, let view, let panel, let company, stepper == nil, view.canPlay(asked: true),
              ProcessInfo.processInfo.systemUptime - sceneOver >= HolidayVisit.pause, company.snoozedUntil == nil, company.focusUntil == nil else { return nil }
        let m = company.moment()
        guard !m.eased, !m.presenting, !m.typing, !m.busy, undisturbed() else { return nil }
        return HolidayRoom.around(panel.frame, area: panel.screen?.visibleFrame ?? panel.frame, avoid: company.stripFrame, zoom: view.zoom).side
    }
    private func surprise() {
        guard let day = HolidaySeason.on(Date()), let scene = plan.turn(day), start(scene, asked: true, disturbs: false) else { return }
        plan.asked(scene, now: now); BuddySettings.holidayPlan = plan
    }

    /// A scene is over, or was cut short.
    var onSceneOver: () -> Void = {}

    /// You asked for it: plays now, at any level, on any day, with the switch off too, and does not count toward the day's.
    /// Never over slides or a call. `room`: where, when the chat stays open beside it.
    func show(_ scene: HolidayScene, room: HolidayRoom? = nil) -> HolidayAnswer {
        if view?.staging == true { return .already }
        if company?.moment().presenting == true { return .presenting }
        stopWalk()
        if perchedAt != nil { comeHome() }
        defer { BuddySettings.holidayPlan = plan }
        guard start(scene, asked: true, room: room) else { return .notNow }
        plan.asked(scene, now: now)
        return .playing
    }

    private func which(_ scene: HolidayScene) -> Int {
        switch scene {
        case .gift, .spring, .moon: plan.unwrap()
        case .countdown: HolidaySeason.year(Date())
        case .snow: 0
        }
    }

    private func start(_ scene: HolidayScene, asked: Bool, room: HolidayRoom? = nil, disturbs: Bool? = nil) -> Bool {
        let polite = !(disturbs ?? asked)   // ends when something else fills the screen
        guard let view, view.canPlay(asked: asked) else { return false }
        guard view.play(scene, gift: which(scene), avoid: company?.stripFrame, room: room, asked: asked) else { return false }
        let open = occupied()   // the chat it was asked in may stay
        // Slides, a call or a full screen window that comes up meanwhile ends it.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            if (!open && self.occupied()) || self.company?.moment().presenting == true || (polite && !self.undisturbed()) { self.view?.endScene() }
        } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        sceneWatch = t
        return true
    }

    /// The front app's window covers the whole of this screen, menu bar and all. Bounds and owner only: no permission.
    private static func fullScreen(on screen: NSScreen?) -> Bool {
        guard let screen, let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid(), let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let s = screen.frame
        // Under the notch a full screen window may stop short of the top, just where a maximized one does; then the menu bar tells.
        let short = s.height - screen.safeAreaInsets.top
        func on(_ w: [String: Any]) -> CGRect? {
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat], let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"] else { return nil }
            let f = CGRect(x: x, y: top - y - height, width: width, height: height)
            return s.contains(CGPoint(x: f.midX, y: f.midY)) ? f : nil
        }
        let bar = list.contains { ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.mainMenuWindow)) && on($0) != nil }
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? Int32) == front.processIdentifier, (w[kCGWindowLayer as String] as? Int) == 0, let f = on(w) else { return false }
            return f.width >= s.width && (f.height >= s.height || (f.height >= short && !bar))
        }
    }

    // MARK: Working a long time without a break

    private func watchWork() {
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkWork() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        workTimer = t
    }

    private var night = NightOwl()
    /// Fed from how long the keyboard and mouse have been still: no permission, nothing read but the time.
    private func checkWork() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        // Moping when left alone, and coffee after midnight, are wordless things like a stroll.
        let lively = allowed(.stroll) != nil
        view?.mopes = lively
        if lively, view?.canYawn == true {
            let c = Calendar.current, d = Date()
            if night.due(day: c.ordinality(of: .day, in: .era, for: d) ?? 0, hour: c.component(.hour, from: d), idle: idle) { view?.lateNight() }
        }
        celebrate()
        guard streak.feed(idle: idle, now: now), BuddySettings.news, BuddySettings.topics.contains(.rest) else { return }
        let n = streak.minutes(now: now)
        company?.post(.stretch, title: L("\(n) minutes without a break", "Bạn làm liền \(n) phút rồi"),
                      detail: L("Stand up, stretch and drink some water, then carry on.", "Đứng dậy vươn vai, uống ngụm nước rồi làm tiếp nhé."))
    }

    // MARK: Sitting on your window (lively, its own switch)

    private func watchPerch() {
        perchTimer?.invalidate(); perchTimer = nil
        guard BuddySettings.perch, company?.level == .lively else { return comeHome() }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.perch() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        perchTimer = t
    }

    private func perch() {
        guard let panel, let view, view.ticking, view.home == nil, !view.busy, stepper == nil, now >= perchPause else { return }
        guard allowed(.perch) != nil, chat?.shown != true, let seat = seat(size: panel.frame.size) else { return comeHome() }
        guard perchedAt.map({ hypot($0.x - seat.x, $0.y - seat.y) > 2 }) ?? true else { return }
        if perchedAt == nil { company?.anchor = panel.frame.origin }   // the strip stays at its place while it sits up there
        perchedAt = seat
        panel.setFrameOrigin(seat); company?.place()
    }

    private func comeHome() {
        guard perchedAt != nil, let panel else { return }
        perchedAt = nil; company?.anchor = nil
        panel.setFrameOrigin(BuddyPlace.restored(UserDefaults.standard.array(forKey: BuddyPlace.key) as? [Double],
                                                 screens: NSScreen.screens.map(\.visibleFrame), size: panel.frame.size))
        company?.place()
    }

    /// The front window's frame from the window list: bounds and owner only, which need no permission.
    private func seat(size: CGSize) -> CGPoint? {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid(),
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let w = list.first(where: { ($0[kCGWindowOwnerPID as String] as? Int32) == front.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }),
              let b = w[kCGWindowBounds as String] as? [String: CGFloat],
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let frame = CGRect(x: b["X"] ?? 0, y: top - (b["Y"] ?? 0) - (b["Height"] ?? 0), width: b["Width"] ?? 0, height: b["Height"] ?? 0)
        guard let area = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.maxY - 1)) })?.visibleFrame else { return nil }
        return BuddyWalk.perch(on: frame, area: area, size: size)
    }
}

/// Calls `step` with the time of each frame of the screen the view is on, until it returns false.
@MainActor final class Stepper: NSObject {
    private var link: CADisplayLink?
    private let step: (Double) -> Bool
    init(view: NSView, step: @escaping (Double) -> Bool) {
        self.step = step
        super.init()
        let l = view.displayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)   // smooth enough; 120 on ProMotion costs twice
        l.add(to: .main, forMode: .common)
        link = l
    }
    @objc private func tick(_ l: CADisplayLink) { if !step(l.timestamp) { stop() } }
    func stop() { link?.invalidate(); link = nil }
}
