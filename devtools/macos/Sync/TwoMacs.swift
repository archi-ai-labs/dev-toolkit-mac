import AppKit
import WebKit

// Two Macs in step, put together: the pair (SyncPair) with this Mac's settings (SyncSettings), the buddy's port (ShareHub),
// the moments at which something may have changed, and the page Settings › Sync.

/// The other Mac over the buddy's port, by its key.
@MainActor final class HubRoad: SyncRoad {
    private let hub: ShareHub
    init(_ hub: ShareHub) { self.hub = hub }

    var me: String { ShareSelf.me.id }
    private func open(_ m: SyncBook.Mac) async throws -> ShareChannel {
        guard let t = ShareHub.target(id: m.id, name: m.name, trust: m.mine ? .mine : .friend, route: m.route, host: m.host) else { throw ShareError.closed }
        return try await hub.connect(t)
    }
    func pair(_ m: SyncBook.Mac, _ w: SyncWord) async throws {
        let ch = try await open(m); defer { ch.line.close() }
        try await ShareTalk.pair(ch, w)
    }
    func match(_ m: SyncBook.Mac, _ d: Data, take: @escaping @MainActor (Data) -> Bool) async throws {
        let ch = try await open(m); defer { ch.line.close() }
        try await ShareTalk.match(ch, send: d) { await take($0) }
    }
    func find(_ id: String) async -> SyncBook.Mac? { await macs().first { $0.id == id } }
    /// Your own Macs, and friends, whose buddy is on now.
    func macs() async -> [SyncBook.Mac] { Self.macs(await hub.scan()) }
    private static func macs(_ all: [ShareTarget]) -> [SyncBook.Mac] {
        all.compactMap { t in
            guard let id = t.id, t.trust == .mine || t.trust == .friend, !t.host.isEmpty else { return nil }
            return SyncBook.Mac(id: id, name: t.name, host: t.host, route: t.route, mine: t.trust == .mine)
        }
    }
    /// Your own Macs that are on while their buddy is not: shown, and not to be picked.
    func all() async -> (on: [SyncBook.Mac], off: [String]) {
        let t = await hub.scan()
        return (Self.macs(t), t.filter { $0.id == nil && $0.trust == .mine }.map(\.name))
    }
    /// What the other side asks goes to `pair`.
    fileprivate func answer(with pair: SyncPair) {
        hub.pair = { w, p in
            guard p.trust == .mine || p.trust == .friend else { return false }
            return await pair.heard(w, from: .init(id: p.id, name: p.device ?? p.name, host: p.host, route: p.route, mine: p.trust == .mine))
        }
        hub.match = SyncDesk(may: { p in await pair.may(p.id) }, take: { d, p in await pair.take(d, from: p.id) }, done: { p in await pair.done(p.id) })
    }
}

@MainActor final class TwoMacs {
    static let shared = TwoMacs()
    let settings = SyncSettings()
    private(set) lazy var pair = SyncPair(source: settings, file: SupportFolder.url.appendingPathComponent("sync.json"))
    private(set) var road: HubRoad?
    private var due = false, eyes: [NSObjectProtocol] = []

    func join(_ r: HubRoad) { road = r; r.answer(with: pair); pair.road = r }
    func leave(_ r: HubRoad) { if road === r { pair.road = nil; road = nil } }

    func start() {
        guard eyes.isEmpty else { return }
        eyes = [NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.touched() } },
                NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.pair.soon(8) } }]
        TermStore.saved = { DispatchQueue.main.async { MainActor.assumeIsolated { TwoMacs.shared.touched() } } }
        touched()   // edits made while the app was closed, or by NOW
    }
    /// A setting may have changed. Looked at once in a while, and not at all without a pair.
    func touched() {
        guard pair.book != nil, !due else { return }
        due = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { self.due = false; self.pair.look() } }
    }

    // MARK: The page

    var page: [String: Any] {
        var out: [String: Any] = ["here": ShareTalk.validName(Host.current().localizedName), "ready": road != nil && ShareHub.receiving, "buddy": road != nil, "working": pair.working, "stepBack": StepBack.wanted]
        if let a = pair.asking { out["asking"] = a.mac.name }
        if let a = pair.asked { out["asked"] = ["name": a.mac.name, "leads": a.leads] }
        if let r = pair.refused { out["refused"] = r.rawValue }
        if let t = pair.trouble { out["trouble"] = t.rawValue }
        if let b = pair.book {
            out["pair"] = [
                "name": b.mac.name, "stopped": b.stopped, "last": b.last ?? 0, "waiting": pair.waiting, "joining": b.joining, "held": Dictionary(grouping: settings.now().held.filter { !$0.hasPrefix("folder.") && !$0.hasPrefix("station.") }) { SyncGroup.of($0)?.rawValue ?? "" }.mapValues(\.count),
                "groups": b.groups.map(\.rawValue), "theirs": b.theirGroups ?? SyncGroup.allCases.map(\.rawValue),
                "lines": b.lines.map { ["id": $0.id, "title": SyncSettings.title($0.key, $0.after ?? $0.before), "at": $0.at, "theirs": $0.theirs, "gone": $0.after == nil, "clash": $0.clash] as [String: Any] },
            ] as [String: Any]
        }
        return out
    }
    private var found: [SyncBook.Mac] = []

    func take(_ b: [String: Any]) async -> [String: Any] {
        if b["scan"] != nil {
            let all = await road?.all() ?? (on: [], off: [])
            found = all.on
            return ["macs": found.map { ["id": $0.id, "name": $0.name, "mine": $0.mine] as [String: Any] } + all.off.map { ["name": $0, "mine": true] }]
        }
        if let id = b["ask"] as? String, let m = found.first(where: { $0.id == id }) { await pair.ask(m, leads: b["leads"] as? Bool ?? true) }
        if b["cancel"] != nil { pair.cancelAsk() }
        if let yes = b["answer"] as? Bool { await pair.answer(yes) }
        if let g = (b["group"] as? String).flatMap(SyncGroup.init), let on = b["on"] as? Bool { pair.set(g, on) }
        if b["stop"] != nil { pair.stop() }
        if b["goOn"] != nil { pair.goOn() }
        if b["now"] != nil { await pair.run() }
        if let id = b["undo"] as? String { pair.undo(id) }
        if b["undoAll"] != nil { pair.undoAll() }
        if b["forget"] != nil { pair.forget() }
        if let on = b["stepBack"] as? Bool { StepBack.shared.set(wanted: on) }
        return page
    }
}

/// Settings › Sync → app.
final class TwoMacsBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        Task { @MainActor in replyHandler(await TwoMacs.shared.take(body), nil) }
    }
}

extension AppDelegate {
    func startTwoMacs() {
        let two = TwoMacs.shared
        two.settings.doors = .init(
            language: { [weak self] in self?.setLanguage($0) },
            theme: { AppSettings.setTheme($0) },   // the watcher of that file paints it
            bar: { [weak self] in self?.takeBar($0) },
            keys: { [weak self] in self?.takeKeys($0) },
            flick: { [weak self] in self?.takeFlick($0) },
            buddy: buddy,
            cast: { [weak self] in self?.web.evaluateJavaScript("window.appLoad && appLoad()") })
        var asked: String?
        two.pair.onChange = { [weak self] in
            self?.web.evaluateJavaScript("window.macsLoad && macsLoad()")
            let now = two.pair.asked?.mac
            if let now, now.id != asked {
                self?.buddy.company?.sign(L("\(now.name) wants to sync settings", "\(now.name) muốn đồng bộ cài đặt"), icon: "macbook.and.iphone") { [weak self] in self?.openTwoMacs() }
            }
            asked = now?.id
        }
        two.start()
    }
    func openTwoMacs() { openSettings("macs") }
}
