import AppKit
import SwiftUI

/// The strip of numbers and the bubble: what they show, when, and where they stand. Holds no timer of its own except the
/// one that closes a bubble; the app hands in readings it takes anyway.
@MainActor final class BuddyCompany {
    private weak var panel: BuddyPanel?
    private weak var view: BuddyView?
    private weak var chat: BuddyChat?
    /// The chat window's frame while it is open: the bubble's words then go to the top of the chat.
    var chatOpen: () -> Bool = { false }
    var go: (BuddyNotice.Place) -> Void = { _ in }
    var open: (InfoItem) -> Void = { _ in }
    /// The right-click panel, on the strip's own page.
    var menu: () -> Void = {}

    private var strip: BesidePanel<InfoStrip>?, bubble: BesidePanel<Bubble>?
    private var rows: [InfoRow] = [], style = BuddySettings.infoStyle, drawn = BuddySettings.infoDraw
    private var reading = BuddyReading(), facts = BuddyFacts(), watch = InfoWatch()
    private var notice: BuddyNotice?, closing: Timer?
    private var near = false, waited = false   // the pointer is on the bubble; it already got its second chance
    private var battery: (at: Double, level: Int?, onAC: Bool) = (-.infinity, nil, false), criticalSince: Double?
    private var checkedHealth = -Double.infinity, rightClicks: Any?

    init(panel: BuddyPanel, view: BuddyView, chat: BuddyChat) {
        self.panel = panel; self.view = view; self.chat = chat
        view.quiet = BuddySettings.energy == .quiet
        // SwiftUI has no plain right-click; the strip offers the same menu as the buddy.
        rightClicks = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] e in
            guard let self, let strip = self.strip, e.window === strip else { return e }
            self.menu()
            return nil
        }
    }

    func stop() {
        dismiss(); hideBadge(); dot?.close(); dot = nil
        strip?.close(); strip = nil; rows = []
        if let rightClicks { NSEvent.removeMonitor(rightClicks) }
        rightClicks = nil
        Self.mutedNow = [:]   // switched off: nothing is kept quiet any more, and Settings has nobody to unmute
    }

    /// The theme changed: both windows are drawn anew.
    func restyle() {
        strip?.close(); strip = nil; rows = []
        refresh()
        if let bubble, let n = notice {
            bubble.appearance = BuddyTheme.now.appearance
            bubble.setContentSize(bubble.show(words(n, tail: (bubble.contentView as? NSHostingView<Bubble>)?.rootView.tail)))
            place()
        }
    }

    var windows: [NSPanel] { [strip, bubble].compactMap { $0 as NSPanel? } }
    var stripFrame: CGRect? { strip.flatMap { $0.isVisible ? $0.frame : nil } }

    // MARK: What the app measured

    /// Network and disk are read less often, or not at all, while the panel is closed; somebody is looking at them here.
    static var wantsNetAndDisk: Bool { BuddySettings.on && BuddySettings.info && BuddySettings.infoItems.contains { $0 == .network || $0 == .disk } }

    func feed(_ new: BuddyReading, waiting: [BuddyFacts.Session]?, quotaLeft: Double?, rest: (level: String, say: String)?) {
        let now = ProcessInfo.processInfo.systemUptime
        reading = new
        reading.weather = outside?.shown
        let wait = BuddySettings.infoWait
        let shows = BuddySettings.info && (BuddySettings.infoItems.contains(.battery) || wait.contains(.battery))
        let warns = BuddySettings.news && BuddySettings.topics.contains(.health)
        if shows || warns {
            if now - battery.at >= 30 { let b = BatterySampler.read(); battery = (now, b?.percent, b?.onAC ?? false) }
            reading.battery = battery.level; reading.onAC = battery.onAC
        }
        facts.battery = warns ? battery.level : nil; facts.onAC = battery.onAC
        // A spike of a second or two is not worth a word.
        if new.pressure < 4 { criticalSince = nil } else if criticalSince == nil { criticalSince = now }
        facts.memoryCritical = criticalSince.map { now - $0 >= 20 } ?? false
        facts.waiting = waiting; facts.quotaLeft = quotaLeft; facts.rest = rest
        if !wait.isEmpty || BuddySettings.infoStyle == .bar { watch.see(InfoAlarm.items(reading), at: now) }
        guard view?.ticking == true else { return }   // nobody can see it
        outside?.tick()
        onReading?(reading)
        refresh()
        checkHealth(now)
        speak()
    }

    /// Other limits were set (Health › Limits): what is past them now shows, or goes, without the usual wait.
    func limitsChanged() { watch.jump(InfoAlarm.items(reading), at: ProcessInfo.processInfo.systemUptime) }

    /// The Health tab's own alerts, from the readings its agent stored. Every 15 minutes, as often as that agent measures.
    private func checkHealth(_ now: Double) {
        guard BuddySettings.news, BuddySettings.topics.contains(.health), now - checkedHealth >= 900 else { return }
        checkedHealth = now
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard FileManager.default.fileExists(atPath: HealthStore.dbURL.path), let store = HealthStore() else { return }
            let since = Date().timeIntervalSince1970
            let history = store.samples(since: since - 31 * HealthRules.day)
            // Old readings say nothing about today: the agent was switched off.
            let alerts = history.last.map { since - $0.ts < 3600 } == true ? HealthRules.alerts(history, HealthStore.loadThresholds()) : []
            let troubles = alerts.sorted { $0.level == .bad && $1.level != .bad }.map { BuddyFacts.Trouble(key: $0.key, title: $0.title, advice: $0.advice) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.facts.troubles = troubles } }
        }
    }

    // MARK: The strip

    /// Redraws only when a shown word changed.
    func refresh() {
        if let f = focusUntil, f <= Date() { focusUntil = nil }
        settle()
        let look = BuddySettings.infoStyle, draw = BuddySettings.infoDraw, items = watch.shown(BuddySettings.infoItems, waiting: BuddySettings.infoWait)
        // The pointer left while the strip was drawn anew: no word of it came.
        if over, look != .bar || strip.map({ !$0.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) }) ?? true { over = false; under = nil }
        let info = BuddySettings.info && !items.isEmpty
        // Said beside it, so it is never a guess whether it is keeping quiet.
        let hush: Hush? = snoozedUntil.map { .until($0, from: hushFrom ?? Date()) } ?? (level == .quiet ? .always : nil)
        guard info || focusUntil != nil || hush != nil else { strip?.close(); strip = nil; rows = []; shownFocus = nil; shownHush = nil; return place() }
        // VoiceOver has no pointer to rest on it: everything is there from the start.
        let wide = look == .bar && info && (over || NSWorkspace.shared.isVoiceOverEnabled)
        var known = reading
        if look != .card || draw != .blocks { known.beat = [] }   // drawn there alone: elsewhere it would only redraw the strip
        var now = info ? InfoRow.rows(wide ? BuddySettings.infoItems : items, known, now: Date()) : []
        if look == .bar { now = wide ? InfoRow.whole(now) : InfoRow.brief(now, on: watch.on) }
        guard now != rows || wide != shownWide || look != style || draw != drawn || strip == nil || focusUntil != shownFocus || hush != shownHush else { return }
        rows = now; style = look; drawn = draw; shownWide = wide; shownFocus = focusUntil; shownHush = hush
        let content = InfoStrip(rows: rows, style: style, draw: draw, open: { [weak self] in self?.open($0) }, focus: focusUntil, focusFrom: focusFrom, hush: hush,
                                tapFocus: { [weak self] in self?.menu() }, wide: wide, hover: { [weak self] in self?.pointer($0) })
        let new = strip == nil
        if new { strip = BesidePanel(content, shadow: false); strip?.steps = true }
        guard let strip else { return }
        let size = strip.show(content)
        if new || size != strip.frame.size {
            // Size and place in one step: grown first and moved after, a new row seemed to fall from above the buddy.
            if let s = stays, let area { strip.setFrame(BesidePlace.strip(size, buddy: s, area: area, under: under), display: true) } else { strip.setContentSize(size) }
            place()
        }
        if new { strip.orderFrontRegardless() }
    }

    /// The pointer rests on the one bar: it opens up, on the side of the buddy where it stands. Passing over it does nothing.
    private var over = false, shownWide = false, under: Bool?, resting: Timer?
    private func pointer(_ on: Bool) {
        resting?.invalidate(); resting = nil
        guard BuddySettings.infoStyle == .bar, on != over else { return }
        resting = .scheduledTimer(withTimeInterval: on ? 0.2 : 0.3, repeats: false) { [weak self] _ in MainActor.assumeIsolated {
            guard let self, let strip = self.strip, let s = self.stays else { return }
            self.over = on; self.under = on ? strip.frame.midY < s.midY : nil
            self.refresh()
        } }
    }

    private var body: CGRect? { panel.map { CGRect(origin: view?.home ?? $0.frame.origin, size: $0.frame.size) } }
    /// Where the buddy belongs while it walks or sits on a window by itself (BuddyLife): the strip stays there.
    var anchor: CGPoint?
    /// Out for a stroll: what it has to say waits until it is back.
    var moving = false
    private var stays: CGRect? { anchor.flatMap { a in panel.map { CGRect(origin: a, size: $0.frame.size) } } ?? body }
    private var area: CGRect? {
        guard let b = body else { return nil }
        let middle = CGPoint(x: b.midX, y: b.midY)
        return (NSScreen.screens.first { $0.frame.contains(middle) } ?? panel?.screen ?? NSScreen.main)?.visibleFrame
    }

    /// Other windows that stand beside the buddy (the share sheet): told to move with it.
    var follow: (() -> Void)?
    /// Where a window of this size stands beside the buddy: over its head, or next to it near the top of the screen.
    func beside(_ size: CGSize) -> CGPoint? {
        guard let b = body, let area else { return nil }
        return BesidePlace.bubble(size, buddy: b, strip: stripFrame, area: area).frame.origin
    }

    /// The same, out of the way of other windows that stand there already.
    func beside(_ size: CGSize, clear others: [CGRect]) -> CGPoint? {
        guard let at = beside(size), let area else { return nil }
        return BesidePlace.clear(size, at: at, of: others, area: area)
    }

    /// Both windows follow the buddy, not its swinging.
    func place() {
        follow?()
        guard let b = body, let area else { return }
        if let strip, let s = stays { strip.setFrameOrigin(BesidePlace.strip(strip.frame.size, buddy: s, area: area, under: under).origin) }
        if let bubble, let notice { put(bubble, notice, b, area) }
        if let badge { badge.setFrameOrigin(BesidePlace.bubble(badge.frame.size, buddy: b, strip: stripFrame, area: area).frame.origin) }
        if let dot { dot.setFrameOrigin(Self.dotSpot(dot.frame.size, b)) }
    }

    // MARK: The mail dot

    private var dot: BesidePanel<MailDot>?, dotAct: (() -> Void)?

    /// A small round mark on the buddy's shoulder while messages wait: their number, orange while a Mac waits for your
    /// yes. Stays until they are read; one click opens them. Nothing when `count` is 0.
    func mail(_ count: Int, waiting: Bool, act: @escaping () -> Void) {
        dotAct = act
        guard count > 0, let b = body else { dot?.close(); dot = nil; return }
        let content = MailDot(count: count, waiting: waiting) { [weak self] in self?.dotAct?() }
        let w = dot ?? BesidePanel(content, shadow: true)
        w.steps = true
        w.setContentSize(w.show(content))
        w.setFrameOrigin(Self.dotSpot(w.frame.size, b))
        w.orderFrontRegardless()
        dot = w
    }

    /// The top right corner of the buddy, the mark half over its edge.
    private static func dotSpot(_ size: CGSize, _ b: CGRect) -> CGPoint {
        CGPoint(x: (b.maxX - size.width * 0.7).rounded(), y: (b.maxY - size.height * 0.75).rounded())
    }

    private func put(_ w: BesidePanel<Bubble>, _ n: BuddyNotice, _ b: CGRect, _ area: CGRect) {
        let to = BesidePlace.bubble(w.frame.size, buddy: b, strip: stripFrame, area: area)
        if (w.contentView as? NSHostingView<Bubble>)?.rootView.tail != to.tail { _ = w.show(words(n, tail: to.tail)) }
        w.setFrameOrigin(to.frame.origin)
    }

    /// The readings in words, for a question about the Mac. Battery and disk are read now when the strip does not show them.
    func state() -> String { BuddyMind.state(now(), facts, now: Date()) }
    /// The latest numbers, with battery and free disk read now if the strip does not show them.
    func now() -> BuddyReading {
        var r = reading
        if r.battery == nil, let b = BatterySampler.read() { r.battery = b.percent; r.onAC = b.onAC }
        if r.diskFree == nil, let d = SystemSampler.disk() { r.diskFree = Double(d.free); r.diskTotal = Double(d.total) }
        return r
    }

    // MARK: Speaking up

    /// Away from the keyboard: it waits, so nothing is said to an empty chair.
    var away: () -> Bool = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 60 }
    /// A call or slides in front, or the screen mirrored: set by the controller.
    var presenting: () -> Bool = { false }
    /// A scene stands where the strip of numbers is: the strip steps back until it is over.
    func scene(_ on: Bool) {
        guard let strip, let buddy = panel?.frame, let view else { return }
        let covered = on && HolidayStage.frame(buddy, zoom: view.zoom).intersects(strip.frame)
        strip.alphaValue = covered ? 0 : 1
    }
    /// The one gate: everything said unasked goes through it (BuddyEnergy.swift).
    private(set) var herald = BuddyHerald(manners: BuddyManners(level: BuddySettings.energy),
                                          news: BuddyNews(told: UserDefaults.standard.dictionary(forKey: BuddySettings.toldKey) as? [String: Double] ?? [:]))
    /// What the shown words' buttons do when they act on the spot (`Place.here`), and their extra choices.
    private var onMain: (() -> Void)?, onPick: ((Int) -> Void)?, onGone: (() -> Void)?
    private var badge: BesidePanel<Badge>?, badgeAct: (() -> Void)?, badgeNear = false, badgeLate = false

    var level: BuddyEnergy {
        get { herald.manners.level }
        set { herald.manners.level = newValue; refresh(); if newValue == .quiet { hideBadge() } }
    }

    func moment() -> BuddyMoment {
        var m = BuddyMoment(now: Date().timeIntervalSince1970)
        m.typing = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 2
        m.away = away()
        m.presenting = presenting() || StepBack.on
        m.watching = StepBack.on
        m.busy = notice != nil || chat?.free != true || chat?.choosing == true || view?.home != nil || moving || calling
        m.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        m.eased = Ease.now > .full
        return m
    }
    /// A call with another buddy is on: its card stands where words would, so those wait.
    var calling = false { didSet { if calling { hideBadge() } else if oldValue { speak() } } }
    /// A ping or a call from another buddy should make no sound now.
    var hushed: Bool { herald.manners.hushed(moment()) }
    /// Another buddy called or pinged: it looks up, glad.
    func nudged() { view?.react(.surprised, for: 2.5) }
    func allows(_ c: BuddyCue) -> BuddyManners.Verdict { herald.manners.verdict(c, moment()) }
    /// Said outside the queue (a clipboard sign): counted like the rest.
    func spoke(_ c: BuddyCue, _ form: BuddyManners.Form) { herald.manners.said(c, form, now: Date().timeIntervalSince1970) }
    /// Each reading, for the face (BuddyLife).
    var onReading: ((BuddyReading) -> Void)?

    /// Something happened that you asked to hear about, or that needs you: said now or as soon as it may be.
    func post(_ c: BuddyCue, title: String, detail: String) {
        herald.post(c, title: title, detail: detail, now: Date().timeIntervalSince1970)
        speak()
    }

    /// Words that answer what you just did (something dropped on it): shown at once, with their own buttons.
    /// `gone`: it went away with no button pressed (closed, timed out, or other words took its place).
    func answer(_ n: BuddyNotice, main: (() -> Void)? = nil, pick: ((Int) -> Void)? = nil, gone: (() -> Void)? = nil) {
        dismiss()
        say(n); onMain = main; onPick = pick; onGone = gone
    }

    /// The same with no button: a short word about what just happened.
    func say(_ title: String, _ detail: String) {
        answer(BuddyNotice(topic: nil, title: title, detail: detail, button: "", place: .none, cue: .dropped))
    }

    /// The words on screen change in place (a file on its way): same buttons, and the time to go away starts again.
    /// False when what is shown is no longer `title`.
    @discardableResult func reword(_ title: String, to n: BuddyNotice) -> Bool {
        guard notice?.title == title else { return false }
        notice = n; waited = false
        close(after: 30)
        if chatOpen() { chat?.notice = n; return true }
        if let w = bubble, let b = body, let area { w.setContentSize(w.show(words(n, tail: Bubble.width / 2))); put(w, n, b, area) }
        return true
    }

    var canSign: Bool { !calling && body != nil && area != nil }
    /// The sign beside the buddy for what you copied. One at a time, gone in six seconds.
    func sign(_ text: String, icon: String, act: @escaping () -> Void) {
        hideBadge()
        guard !calling, let b = body, let area else { return }
        badgeAct = act
        let content = Badge(text: text, icon: icon, act: { [weak self] in let a = self?.badgeAct; self?.hideBadge(); a?() }, hover: { [weak self] on in
            guard let self else { return }
            self.badgeNear = on
            if !on, self.badgeLate { self.hideBadge() }   // it stayed while you pointed at it, and goes when you leave
        })
        let w = BesidePanel(content, shadow: true)
        w.setContentSize(w.show(content))
        w.setFrameOrigin(BesidePlace.bubble(w.frame.size, buddy: b, strip: stripFrame, area: area).frame.origin)
        w.orderFrontRegardless()
        badge = w
        let t = Timer(timeInterval: 6, repeats: false) { [weak self, weak w] _ in MainActor.assumeIsolated {
            guard let self, let w, self.badge === w else { return }
            if self.badgeNear { self.badgeLate = true } else { self.hideBadge() }
        } }
        RunLoop.main.add(t, forMode: .common)
    }
    func hideBadge() { badge?.close(); badge = nil; badgeAct = nil; badgeNear = false; badgeLate = false }

    func speak() {
        let before = herald.news.told
        let next = herald.next(facts, wants: BuddySettings.news ? BuddySettings.topics : [], moment())
        if herald.news.told != before { UserDefaults.standard.set(herald.news.told, forKey: BuddySettings.toldKey) }
        guard let next else { return }
        switch next.form {
        case .face: view?.react(.happy, for: 2)
        case .badge:
            sign(next.title + (next.detail.isEmpty ? "" : " · " + next.detail), icon: next.cue == .reminder ? "bell" : "checkmark.circle") {}
        case .bubble:
            say(next.notice ?? notice(for: next))
            if next.notice == nil, next.cue == .focusEnd { onMain = { [weak self] in self?.startFocus?() } }
            if next.cue == .rain { onMain = { [weak self] in self?.showWeather?() } }
            if next.cue == .follow { onMain = { [weak self] in self?.showFollows?() } }
        }
    }
    /// Starts another focus round from the "time is up" words. Set by the controller.
    var startFocus: (() -> Void)?
    /// Weather, news and what you follow. Read only while the buddy can be seen.
    var outside: BuddyOutside?
    /// Shows the weather, or what is new in what you follow. Set by the controller.
    var showWeather: (() -> Void)?, showFollows: (() -> Void)?

    private func notice(for w: BuddyHerald.Word) -> BuddyNotice {
        switch w.cue {
        case .port: BuddyNotice(topic: nil, title: w.title, detail: w.detail, button: L("Open Ports", "Mở Cổng"), place: .ports, cue: w.cue)
        case .focusEnd: BuddyNotice(topic: nil, title: w.title, detail: w.detail, button: L("Another 25 minutes", "Thêm 25 phút"), place: .here, cue: w.cue)
        case .rain: BuddyNotice(topic: nil, title: w.title, detail: w.detail, button: L("See the weather", "Xem thời tiết"), place: .here, cue: w.cue)
        case .follow: BuddyNotice(topic: nil, title: w.title, detail: w.detail, button: L("Show me", "Xem tin mới"), place: .here, cue: w.cue)
        default: BuddyNotice(topic: nil, title: w.title, detail: w.detail, button: "", place: .none, cue: w.cue)
        }
    }

    private func say(_ n: BuddyNotice) {
        view?.endScene()
        let gone = onGone
        notice = n; onMain = nil; onPick = nil; onGone = nil
        gone?()
        let cue = BuddyHerald.cue(n)
        let face: Mood = switch cue {
        case .quota, .health, .memory, .battery: .worried
        case .done, .focusEnd, .dropped: .happy
        default: .asking
        }
        // Worked too long: it shows a break (pull-ups, a drink) while the words say why.
        if cue == .stretch, view?.exercising == false, view?.workout() == true {}
        else { view?.react(n.cue == .done && n.title == DoneNote(ok: false, title: "").headline ? .worried : face, for: 3) }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: n.title + ". " + n.detail, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        close(after: cue == .dropped ? 30 : BuddyNews.shownFor)
        if chatOpen() { chat?.notice = n; return }
        guard let b = body, let area else { return }
        let content = words(n, tail: Bubble.width / 2), w = BesidePanel(content, shadow: true)
        w.setContentSize(w.show(content))
        bubble = w
        put(w, n, b, area)
        w.orderFrontRegardless()
    }

    private func words(_ n: BuddyNotice, tail: CGFloat?) -> Bubble {
        Bubble(notice: n, tail: tail, act: { [weak self] in self?.act() }, close: { [weak self] in self?.closedByYou() },
               hover: { [weak self] in self?.near = $0 }, pick: { [weak self] in self?.pick($0) })
    }

    /// Goes away by itself after a fixed time. Someone about to click it gets that time once more; a pointer that just
    /// happens to lie there doesn't keep it up.
    private func close(after seconds: Double) {
        closing?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            if self.near, !self.waited { self.waited = true; self.close(after: seconds) } else { self.unread() }
        } }
        RunLoop.main.add(t, forMode: .common)
        closing = t
    }

    /// It went away unread: that kind waits longer next time.
    private func unread() {
        if let n = notice { herald.manners.unseen(BuddyHerald.cue(n)) }
        dismiss()
    }

    func act() {
        guard let n = notice else { return }
        herald.manners.used(BuddyHerald.cue(n))
        let main = onMain
        onGone = nil
        dismiss()
        if n.place == .here { main?() } else { go(n.place) }
    }
    func pick(_ i: Int) {
        guard let n = notice else { return }
        herald.manners.used(BuddyHerald.cue(n))
        let p = onPick
        onGone = nil
        dismiss()
        p?(i)
    }

    /// Closed with ×. The third time in a row for the same kind, it says once that it will keep quiet about it.
    func closedByYou() {
        guard let n = notice else { return dismiss() }
        let cue = BuddyHerald.cue(n)
        dismiss()
        guard herald.manners.closed(cue, now: Date().timeIntervalSince1970) else { return }
        Self.mutedNow = herald.manners.muted; onMuted()
        say(BuddyNotice(topic: nil, title: L("Got it: no more \(cue.name.lowercased()) until tomorrow", "Đã hiểu: tôi thôi nhắc về \(cue.name.lowercased()) tới mai"),
                        detail: L("Switch it back on in Settings › Experimental.", "Bật lại trong Cài đặt › Thử nghiệm."), button: "", place: .none, cue: .petted))
    }

    func dismiss() {
        let gone = onGone
        closing?.invalidate(); closing = nil
        bubble?.close(); bubble = nil; notice = nil; near = false; waited = false; onMain = nil; onPick = nil; onGone = nil
        chat?.notice = nil
        gone?()
    }

    /// The chat was opened: what the bubble says moves into it.
    func chatOpened() {
        guard let n = notice, bubble != nil else { return }
        bubble?.close(); bubble = nil; near = false
        chat?.notice = n
        close(after: BuddyNews.shownFor)
    }
    /// The chat was closed with the words still in it: they were seen.
    func chatClosed() { if bubble == nil, notice != nil { dismiss() } }

    // MARK: Snooze and focus

    func snooze(until t: Date?) { hushFrom = t == nil ? nil : Date(); if let t { herald.manners.snooze(until: t.timeIntervalSince1970); dismiss(); hideBadge() } else { herald.manners.wake(); speak() }; refresh() }
    /// Quiet, snoozed or focusing: it stands still and dozes off instead of bobbing about.
    private func settle() { view?.quiet = level == .quiet || snoozedUntil != nil || focusUntil != nil; view?.focused = focusUntil != nil }
    var snoozedUntil: Date? { let t = Date().timeIntervalSince1970; return herald.manners.snoozing(t) ? Date(timeIntervalSince1970: herald.manners.snoozed) : nil }
    func focus(until t: Date?) {
        herald.manners.focus(until: t?.timeIntervalSince1970 ?? -.infinity)
        focusFrom = t == nil ? nil : Date(); focusUntil = t; refresh()
    }
    private var focusFrom: Date?
    /// The countdown beside the buddy, shown even with the strip of numbers off.
    private(set) var focusUntil: Date?
    private var shownFocus: Date?
    private var shownHush: Hush?
    private var hushFrom: Date?
    var mutedCues: [BuddyCue] { herald.manners.mutedCues.filter { herald.manners.muted[$0].map { $0 > Date().timeIntervalSince1970 } ?? false } }
    func unmute(_ c: BuddyCue) { herald.manners.unmute(c); Self.mutedNow = herald.manners.muted; onMuted() }
    /// What it keeps quiet about and until when, for Settings (read off the main thread while the page is built).
    nonisolated(unsafe) static var mutedNow: [BuddyCue: Double] = [:]
    /// The kinds still kept quiet now: a day's quiet that ran out is not listed.
    nonisolated static func stillMuted(now: Double = Date().timeIntervalSince1970) -> [BuddyCue] {
        mutedNow.filter { $0.value > now }.map(\.key).sorted { $0.rawValue < $1.rawValue }
    }
    var onMuted: () -> Void = {}
}
