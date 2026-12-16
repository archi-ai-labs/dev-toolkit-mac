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
    var menu: () -> NSMenu = { NSMenu() }

    private var strip: BesidePanel<InfoStrip>?, bubble: BesidePanel<Bubble>?
    private var rows: [InfoRow] = [], style = BuddySettings.infoStyle
    private var reading = BuddyReading(), facts = BuddyFacts()
    private var news = BuddyNews(told: UserDefaults.standard.dictionary(forKey: BuddySettings.toldKey) as? [String: Double] ?? [:])
    private var notice: BuddyNotice?, closing: Timer?
    private var battery: (at: Double, level: Int?, onAC: Bool) = (-.infinity, nil, false), criticalSince: Double?
    private var checkedHealth = -Double.infinity, rightClicks: Any?

    init(panel: BuddyPanel, view: BuddyView, chat: BuddyChat) {
        self.panel = panel; self.view = view; self.chat = chat
        // SwiftUI has no plain right-click; the strip offers the same menu as the buddy.
        rightClicks = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] e in
            guard let self, let strip = self.strip, e.window === strip, let v = strip.contentView else { return e }
            NSMenu.popUpContextMenu(self.menu(), with: e, for: v)
            return nil
        }
    }

    func stop() {
        dismiss()
        strip?.close(); strip = nil; rows = []
        if let rightClicks { NSEvent.removeMonitor(rightClicks) }
        rightClicks = nil
    }

    var windows: [NSPanel] { [strip, bubble].compactMap { $0 as NSPanel? } }
    var stripFrame: CGRect? { strip.flatMap { $0.isVisible ? $0.frame : nil } }

    // MARK: What the app measured

    /// Network and disk are read less often, or not at all, while the panel is closed; somebody is looking at them here.
    static var wantsNetAndDisk: Bool { BuddySettings.on && BuddySettings.info && BuddySettings.infoItems.contains { $0 == .network || $0 == .disk } }

    func feed(_ new: BuddyReading, waiting: [BuddyFacts.Session]?, quotaLeft: Double?, rest: (level: String, say: String)?) {
        let now = ProcessInfo.processInfo.systemUptime
        reading = new
        if BuddySettings.info, BuddySettings.infoItems.contains(.battery) {
            if now - battery.at >= 30 { let b = BatterySampler.read(); battery = (now, b?.percent, b?.onAC ?? false) }
            reading.battery = battery.level; reading.onAC = battery.onAC
        }
        // A spike of a second or two is not worth a word.
        if new.pressure < 4 { criticalSince = nil } else if criticalSince == nil { criticalSince = now }
        facts.memoryCritical = criticalSince.map { now - $0 >= 20 } ?? false
        facts.waiting = waiting; facts.quotaLeft = quotaLeft; facts.rest = rest
        guard view?.ticking == true else { return }   // nobody can see it
        refresh()
        checkHealth(now)
        speak()
    }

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
        guard BuddySettings.info, !BuddySettings.infoItems.isEmpty else { strip?.close(); strip = nil; rows = []; return place() }
        let now = InfoRow.rows(BuddySettings.infoItems, reading, now: Date()), look = BuddySettings.infoStyle
        guard now != rows || look != style || strip == nil else { return }
        rows = now; style = look
        let content = InfoStrip(rows: rows, style: style, open: { [weak self] in self?.open($0) })
        let new = strip == nil
        if new { strip = BesidePanel(content, shadow: false) }
        guard let strip else { return }
        let size = strip.show(content)
        if new || size != strip.frame.size { strip.setContentSize(size); place() }
        if new { strip.orderFrontRegardless() }
    }

    private var body: CGRect? { panel.map { CGRect(origin: view?.home ?? $0.frame.origin, size: $0.frame.size) } }
    private var area: CGRect? {
        guard let b = body else { return nil }
        let middle = CGPoint(x: b.midX, y: b.midY)
        return (NSScreen.screens.first { $0.frame.contains(middle) } ?? panel?.screen ?? NSScreen.main)?.visibleFrame
    }

    /// Both windows follow the buddy, not its swinging.
    func place() {
        guard let b = body, let area else { return }
        if let strip { strip.setFrameOrigin(BesidePlace.strip(strip.frame.size, buddy: b, area: area).origin) }
        if let bubble, let notice { put(bubble, notice, b, area) }
    }

    private func put(_ w: BesidePanel<Bubble>, _ n: BuddyNotice, _ b: CGRect, _ area: CGRect) {
        let to = BesidePlace.bubble(w.frame.size, buddy: b, strip: stripFrame, area: area)
        if (w.contentView as? NSHostingView<Bubble>)?.rootView.tail != to.tail { _ = w.show(words(n, tail: to.tail)) }
        w.setFrameOrigin(to.frame.origin)
    }

    // MARK: Speaking up

    /// Away from the keyboard: it waits, so nothing is said to an empty chair.
    private static var away: Bool { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 60 }

    private func speak() {
        // Switched off, it keeps looking in silence, so switching it on is not a flood of old news.
        guard BuddySettings.news else { _ = news.next(facts, wants: [], free: false, now: Date().timeIntervalSince1970); return }
        let free = notice == nil && chat?.free == true && chat?.choosing == false && view?.home == nil && !Self.away
        let before = news.told
        let next = news.next(facts, wants: BuddySettings.topics, free: free, now: Date().timeIntervalSince1970)
        if news.told != before { UserDefaults.standard.set(news.told, forKey: BuddySettings.toldKey) }
        if let next { say(next) }
    }

    private func say(_ n: BuddyNotice) {
        notice = n
        view?.react(n.topic == .quota || n.topic == .health ? .worried : .asking, for: 3)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: n.title + ". " + n.detail, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        if chatOpen() { chat?.notice = n; return }
        guard let b = body, let area else { return }
        let content = words(n, tail: Bubble.width / 2), w = BesidePanel(content, shadow: true)
        w.setContentSize(w.show(content))
        bubble = w
        put(w, n, b, area)
        w.orderFrontRegardless()
        close(after: 14)
    }

    private func words(_ n: BuddyNotice, tail: CGFloat?) -> Bubble {
        Bubble(notice: n, tail: tail, act: { [weak self] in self?.act() }, close: { [weak self] in self?.dismiss() },
               hover: { [weak self] inside in inside ? self?.closing?.invalidate() : self?.close(after: 5) })
    }

    private func close(after seconds: Double) {
        closing?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.dismiss() } }
        RunLoop.main.add(t, forMode: .common)
        closing = t
    }

    func act() { if let n = notice { dismiss(); go(n.place) } }

    func dismiss() {
        closing?.invalidate(); closing = nil
        bubble?.close(); bubble = nil; notice = nil
        chat?.notice = nil
    }

    /// The chat was opened: what the bubble says moves into it.
    func chatOpened() {
        guard let n = notice, bubble != nil else { return }
        closing?.invalidate(); closing = nil
        bubble?.close(); bubble = nil
        chat?.notice = n
    }
    /// The chat was closed with the words still in it: they were seen.
    func chatClosed() { if bubble == nil, notice != nil { dismiss() } }
}
