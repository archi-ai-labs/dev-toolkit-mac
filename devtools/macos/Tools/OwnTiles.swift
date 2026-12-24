import AppKit

/// The Overview's tiles about Dev Buddy itself and about the day: what the page asks for, and only while it shows them.
/// `use` every few seconds, `page` when the Overview opens and once a minute.
enum OwnTiles {
    private static let queue = DispatchQueue(label: "devtools.use", qos: .utility)
    nonisolated(unsafe) private static var meter = UseMeter(), disk: (at: Double, app: Int64, now: Int64)?
    /// Walking the data folders takes a moment, and their size changes slowly.
    private static let diskEvery = 600.0

    static func use(_ done: @escaping ([String: Any]) -> Void) {
        queue.async {
            let now = Date().timeIntervalSince1970
            meter.take(AppMemory.reading(), at: now)
            let cores = ProcessInfo.processInfo.activeProcessorCount, shares = meter.shares(cores: cores)
            var out: [String: Any] = ["mb": Double(meter.bytes) / 1_048_576, "high": meter.high, "keeps": UseMeter.keeps,
                                      "parts": Dictionary(uniqueKeysWithValues: meter.parts.map { k, p in (k, ["mb": Double(p.bytes) / 1_048_576].merging(shares?.parts[k].map { ["cpu": $0] } ?? [:]) { $1 }) }),
                                      "points": meter.points.map { [$0.at - now, $0.cpu / Double(cores), Double($0.bytes) / 1_048_576] }]
            if let s = shares { out["cpu"] = s.cpu }
            if let s = AppMemory.startedAt { out["up"] = now - s }
            if let d = disk { out["disk"] = ["app": d.app, "now": d.now] }
            DispatchQueue.main.async { done(out) }
            if disk == nil || now - disk!.at > diskEvery {
                disk = (now, BuddyStorage.measure().total, BuddyStorage.size(URL(fileURLWithPath: NSHomeDirectory() + "/.now-dashboard")))
            }
        }
    }

    /// `faces`: the look whose pictures the page already holds, "" for none; nil when no tile draws them.
    @MainActor static func page(faces have: String?, outside: BuddyOutside?, _ done: @escaping ([String: Any]) -> Void) {
        let look = BuddySettings.look, key = "\(look.character.rawValue) \(look.tint)"
        var out: [String: Any] = ["sky": sky(outside)]
        if let have, have != key { out["faces"] = faces(look).merging(["look": key]) { $1 } }
        DispatchQueue.global(qos: .userInitiated).async {
            let now = Date()
            out["ai"] = AISpend.shared.page()
            out["hands"] = HandsCount.week(UsageLog.shared.events(since: now.addingTimeInterval(-8 * 86400)), end: now)
            let ready = out
            DispatchQueue.main.async { done(ready) }
        }
    }

    /// The person's own buddy: well, under load, and resting while NOW is off.
    @MainActor private static func faces(_ look: BuddyLook) -> [String: String] {
        let moods: [(String, Mood, Double)] = [("ok", .happy, 0), ("high", .worried, 0.4), ("off", .sleepy, 0.5)]
        return Dictionary(uniqueKeysWithValues: moods.compactMap { name, mood, beat in
            guard let p = BuddyArt.portrait(look, mood, beat: beat, scale: 1.3), let png = NSBitmapImageRep(cgImage: p).representation(using: .png, properties: [:]) else { return nil }
            return (name, "data:image/png;base64," + png.base64EncodedString())
        })
    }

    /// The forecast the buddy already has. Nothing is fetched for the page.
    @MainActor private static func sky(_ o: BuddyOutside?) -> [String: Any] {
        guard let o else { return ["state": "nobuddy"] }
        guard BuddyOutside.isOn(.weather) else { return ["state": "off", "told": OutsidePart.weather.told] }
        let now = Date().timeIntervalSince1970
        guard let w = o.weather, !w.old(now) else { return ["state": "wait"] }
        let next = w.hours.filter { $0.at > now - 1800 }
        var out: [String: Any] = ["state": "on", "city": w.city.name, "temp": Weather.degrees(w.temp), "words": Weather.words(w.code), "day": w.daylight, "raining": w.raining,
                                  "hours": stride(from: 0, to: min(next.count, 8), by: 1).map { ["h": w.clock(next[$0].at), "rain": next[$0].rain] }]
        if !w.raining, let r = next.first(where: { $0.rain >= Weather.likely && $0.at < now + 12 * 3600 }) { out["rainAt"] = w.clock(r.at) }
        return out
    }
}
