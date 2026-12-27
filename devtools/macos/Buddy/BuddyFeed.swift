import AppKit

/// What the buddy needs from the rest of the app. Nothing here measures anything new, except macOS's one-number verdict on memory.
extension AppDelegate {
    func feedBuddy() {
        guard buddy.isOn else { return }
        var r = BuddyReading()
        r.cpu = cpu?.total; r.beat = cpuHistory.values; r.ram = memory?.usedPercent
        var level: Int32 = 0, size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0, level > 0 { r.pressure = Int(level) }
        if net != nil { r.down = rxRate; r.up = txRate }
        r.diskFree = disk.map { Double($0.free) }; r.diskTotal = disk.map { Double($0.total) }
        let b = nowBadge, live = AppControl.serverOn && b.live, sure = live && b.fresh
        if live { r.quota = b.quotaText; r.quotaFresh = b.fresh; r.waiting = b.waiting }
        let left = sure && b.weekKnown ? b.weekExhaustMs.map { $0 / 1000 } : nil
        r.quotaShort = left != nil
        if live, let used = b.weekUsed {
            r.week = QuotaWeek(used: used, elapsed: b.weekElapsed, projected: b.weekKnown ? b.weekProjected : nil, runsOut: left.map { Date().addingTimeInterval($0) }, level: b.fresh ? b.weekLevel.rawValue : 0)
        }
        buddy.company?.feed(r, waiting: live ? b.waitingList.map { .init(id: $0.id, title: $0.title, open: $0.open) } : nil, quotaLeft: left,
                            rest: sure ? b.alertLevel.flatMap { l in b.alertSay.map { (l, $0) } } : nil)
    }

    func openFromBuddy(_ item: InfoItem) {
        switch item {
        case .clock: if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(u) }
        case .cpu, .ram, .battery, .network, .disk: switchTab("sys"); show(via: "buddy")
        case .quota: switchTab("now"); show(via: "buddy")
        case .sessions: switchTab("nowsess"); show(via: "buddy")
        case .weather: break   // the three lines beside the buddy (BuddyController)
        }
    }

    func openNotice(_ place: BuddyNotice.Place) {
        switch place {
        case .session(let id): open(.session(id), kind: "buddy", via: "buddy")
        case .sessions: open(.sessions, kind: "buddy", via: "buddy")
        case .ai: TermWindow.stepBack(); openFromBuddy(.quota)
        case .system: TermWindow.stepBack(); openFromBuddy(.ram)
        case .health(let key): open(.health(key), kind: "buddy", via: "buddy")
        case .ports: open(.ports, kind: "buddy", via: "buddy")
        case .here, .none: break
        }
    }

    /// False: nothing on this Mac can show it.
    func openClaudeSession(_ id: String) -> Bool {
        // The session lives in another app (OpenMausBot, Cursor…): Claude Desktop would not find it.
        if id.hasPrefix("host:") { return HostApp.open(String(id.dropFirst(5))) }
        return Notice.link(session: id).map(NSWorkspace.shared.open) ?? false
    }
}
