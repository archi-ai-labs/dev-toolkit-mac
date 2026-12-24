import Foundation

// The small strip of numbers beside the buddy. Pure: the app hands in what it already measured. Tested in Tests/Buddy.

/// What the app knows at this moment. nil: not known, shown as a dash.
struct BuddyReading: Equatable {
    var cpu: Double?, ram: Double?
    /// macOS's own verdict on memory: 1 normal, 2 warning, 4 critical.
    var pressure = 1
    var battery: Int?, onAC = false
    var down: Double?, up: Double?          // bytes per second
    var diskFree: Double?                   // bytes
    /// Claude quota as the menu bar writes it: 5 hours · 7 days. `quotaShort`: at this pace the week runs out early.
    var quota: String?, quotaFresh = true, quotaShort = false
    /// Claude sessions that finished their turn and wait for the person.
    var waiting: Int?
    /// Outside, when that part is on (BuddyOutside.swift).
    var weather: Weather?
}

enum InfoItem: String, CaseIterable {
    case clock, cpu, ram, battery, network, disk, quota, sessions, weather
    static let most = 4
    static let usual: [InfoItem] = [.clock, .cpu, .ram]

    var name: String {
        switch self {
        case .clock: L("Time and date", "Giờ và ngày")
        case .cpu: "CPU"
        case .ram: "RAM"
        case .battery: L("Battery", "Pin")
        case .network: L("Network speed", "Tốc độ mạng")
        case .disk: L("Free disk space", "Ổ đĩa còn trống")
        case .quota: L("Claude quota (5 hours · 7 days)", "Hạn mức Claude (5 giờ · 7 ngày)")
        case .sessions: L("Claude sessions waiting for you", "Phiên Claude chờ bạn")
        case .weather: L("Weather (from Open-Meteo)", "Thời tiết (lấy từ Open-Meteo)")
        }
    }

    var short: String { self == .weather ? L("Weather", "Thời tiết") : name }

    /// The rows that can be set to show only when their number is high.
    static let canWait: [InfoItem] = [.cpu, .ram, .battery, .disk, .quota]
    /// Saved names to items, in the order they are listed; unknown ones and those past the limit are dropped.
    static func read(_ saved: [String]?) -> [InfoItem] {
        guard let saved else { return usual }
        return Array(allCases.filter { saved.contains($0.rawValue) }.prefix(most))
    }
}

enum InfoStyle: String, CaseIterable {
    case line, card, big
    var name: String {
        switch self {
        case .line: L("One line", "Một dòng")
        case .card: L("Small table", "Bảng nhỏ")
        case .big: L("Big number", "Số to")
        }
    }
    var about: String {
        switch self {
        case .line: L("everything side by side", "các mục nằm cạnh nhau")
        case .card: L("one row each, with bars", "mỗi mục một hàng, có thanh mức")
        case .big: L("the first item large, the rest below", "mục đầu hiện to, các mục khác ở dưới")
        }
    }
}

struct InfoRow: Equatable, Identifiable {
    enum Tone { case normal, warn, dim }
    var item: InfoItem, label: String, value: String
    var more: String?          // only where there is room
    var share: Double?         // 0...1, drawn as a bar
    var tone = Tone.normal
    /// Past the warning line into real trouble: the row pulses faster.
    var urgent = false
    /// What is wrong, in words: a colour alone does not say it.
    var trouble: InfoAlarm.Trouble?
    var id: InfoItem { item }

    static func rows(_ items: [InfoItem], _ r: BuddyReading, now: Date, calendar: Calendar = .current) -> [InfoRow] {
        func percent(_ v: Double?) -> String { v.map { Fmt.percent($0) } ?? "—" }
        func part(_ v: Double?) -> Double? { v.map { min(max($0 / 100, 0), 1) } }
        func plain(_ item: InfoItem) -> InfoRow {
            switch item {
            case .clock:
                let c = calendar.dateComponents([.hour, .minute, .day, .month, .weekday], from: now), d = (c.weekday ?? 1) - 1
                let day = L(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d], ["CN", "Th 2", "Th 3", "Th 4", "Th 5", "Th 6", "Th 7"][d])
                return InfoRow(item: item, label: day + String(format: " %02d/%02d", c.day ?? 0, c.month ?? 0), value: String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
            case .cpu: return InfoRow(item: item, label: "CPU", value: percent(r.cpu), share: part(r.cpu), tone: r.cpu == nil ? .dim : .normal,
                                      urgent: (r.cpu ?? 0) >= InfoAlarm.cpuUrgent)
            case .ram: return InfoRow(item: item, label: "RAM", value: percent(r.ram), share: part(r.ram), tone: r.ram == nil ? .dim : .normal,
                                      urgent: r.ram.map { r.pressure >= 4 || $0 >= InfoAlarm.ramUrgent } ?? false)
            case .battery:
                return InfoRow(item: item, label: r.onAC && r.battery != nil ? L("Battery, plugged in", "Pin, cắm sạc") : L("Battery", "Pin"), value: r.battery.map { "\($0)%" } ?? "—",
                               share: r.battery.map { Double($0) / 100 }, tone: r.battery == nil ? .dim : .normal,
                               urgent: !r.onAC && (r.battery ?? 100) <= InfoAlarm.batteryUrgent)
            case .network:
                return InfoRow(item: item, label: L("Network", "Mạng"), value: r.down.map { "↓ " + MacFacts.rate($0) } ?? "—", more: r.up.map { "↑ " + MacFacts.rate($0) }, tone: r.down == nil ? .dim : .normal)
            case .disk: return InfoRow(item: item, label: L("Disk free", "Ổ đĩa trống"), value: r.diskFree.map { MacFacts.bytes($0) } ?? "—",
                                       tone: r.diskFree == nil ? .dim : .normal, urgent: (r.diskFree ?? .infinity) < InfoAlarm.diskUrgent)
            case .quota: return InfoRow(item: item, label: "Claude", value: r.quota ?? "—", tone: r.quota == nil || !r.quotaFresh ? .dim : .normal)
            case .sessions: return InfoRow(item: item, label: L("Waiting for you", "Phiên chờ bạn"), value: r.waiting.map(String.init) ?? "—", tone: r.waiting == nil ? .dim : r.waiting! > 0 ? .warn : .normal)
            case .weather:
                // An old number says so by being grey.
                return InfoRow(item: item, label: r.weather?.city.name ?? item.short, value: r.weather.map { Weather.degrees($0.temp) } ?? "—",
                               more: r.weather?.today.rain.map { L("rain \($0)%", "mưa \($0)%") }, tone: r.weather?.old(now.timeIntervalSince1970) ?? true ? .dim : .normal)
            }
        }
        return items.map { item in
            var row = plain(item)
            row.trouble = InfoAlarm.trouble(item, r)
            if row.trouble != nil { row.tone = .warn }
            return row
        }
    }
}

/// What is wrong in a reading, and what to do about it. The strip, the cards and "only when high" all ask here. Pure. Tested in Tests/Buddy.
enum InfoAlarm {
    struct Trouble: Equatable { var word: String, advice: String }

    static let cpu = 80.0, ram = 85.0, battery = 20, disk = 10e9
    /// Past these the row pulses fast: the Mac is close to stalling, dying or running out of room.
    static let cpuUrgent = 95.0, ramUrgent = 95.0, batteryUrgent = 5, diskUrgent = 2e9

    static func items(_ r: BuddyReading) -> Set<InfoItem> { Set(InfoItem.canWait.filter { trouble($0, r) != nil }) }

    static func trouble(_ item: InfoItem, _ r: BuddyReading) -> Trouble? {
        switch item {
        case .cpu:
            guard let c = r.cpu, c >= cpu else { return nil }
            return Trouble(word: L("Busy", "Bận"), advice: L("An app is working hard. The Mac may feel slow.", "Có app đang chạy nặng. Máy có thể chậm."))
        case .ram:
            // The worse of the two, as Level.memory: how much is in use, and macOS's word, which may come earlier.
            let used = r.ram ?? 0
            guard r.pressure >= 2 || used >= ram else { return nil }
            if r.pressure < 2, used < ramUrgent { return Trouble(word: L("High", "Cao"), advice: L("Most of the memory is in use. Close apps you are not using.", "Đã dùng gần hết bộ nhớ. Đóng app không dùng.")) }
            return r.pressure >= 4 || used >= ramUrgent
                ? Trouble(word: L("Almost full", "Sắp đầy"), advice: L("The Mac may freeze. Close a large app now.", "Máy có thể bị đứng. Đóng ngay một app nặng."))
                : Trouble(word: L("Tight", "Căng"), advice: L("Memory is short. Close apps you are not using.", "Máy đang thiếu bộ nhớ. Đóng app không dùng."))
        case .battery:
            // The same 20% at which macOS warns.
            guard let b = r.battery, !r.onAC, b <= battery else { return nil }
            return Trouble(word: L("Low", "Yếu"), advice: L("Plug the Mac in.", "Cắm sạc cho máy."))
        case .disk:
            guard let d = r.diskFree, d < disk else { return nil }
            return Trouble(word: L("Low", "Sắp hết"), advice: L("Delete large files or empty the Trash.", "Xoá file lớn hoặc dọn Thùng rác."))
        case .quota:
            guard r.quotaFresh, r.quotaShort else { return nil }
            return Trouble(word: L("Runs out early", "Hết sớm"), advice: L("At this pace it ends before the week does.", "Cứ đà này sẽ hết trước cuối tuần."))
        case .clock, .network, .sessions, .weather: return nil
        }
    }
}

/// Each "only when high" row: on once its number stays high for `rise` seconds, off `fall` seconds after it is back.
/// A spike of a second or two shows nothing; a number that wobbles around the line does not blink.
struct InfoWatch {
    var rise = 10.0, fall = 60.0
    private var since: [InfoItem: Double] = [:], last: [InfoItem: Double] = [:]
    private(set) var on: Set<InfoItem> = []
    mutating func see(_ bad: Set<InfoItem>, at t: Double) {
        for i in InfoItem.allCases {
            if bad.contains(i) { if since[i] == nil { since[i] = t }; last[i] = t } else { since[i] = nil }
            if !on.contains(i), let s = since[i], t - s >= rise { on.insert(i) }
            if on.contains(i), !bad.contains(i), let l = last[i], t - l >= fall { on.remove(i) }
        }
    }
    /// The rows to draw: every chosen row, except those that wait and are fine.
    func shown(_ items: [InfoItem], waiting: Set<InfoItem>) -> [InfoItem] { items.filter { !waiting.contains($0) || on.contains($0) } }
}

/// Where the strip, the bubble and the chat go around the buddy. Pure. Tested in Tests/Buddy.
enum BesidePlace {
    /// Under the feet when there is room, otherwise over the head.
    static func strip(_ s: CGSize, buddy b: CGRect, area: CGRect) -> CGRect {
        let y = b.minY - s.height - 2 >= area.minY + 2 ? b.minY - s.height - 2 : min(b.maxY + 2, area.maxY - s.height - 4)
        return CGRect(x: clamp(b.midX - s.width / 2, area.minX + 8, area.maxX - s.width - 8), y: y, width: s.width, height: s.height)
    }
    /// Over the head, and over the strip if that is there; beside the buddy when the top of the screen is too near.
    static func bubble(_ s: CGSize, buddy b: CGRect, strip: CGRect?, area: CGRect) -> (frame: CGRect, tail: CGFloat?) {
        let top = max(b.maxY, strip.map { $0.minY > b.midY ? $0.maxY + 2 : b.maxY } ?? b.maxY)
        if top + s.height <= area.maxY - 4 {
            let x = clamp(b.midX - s.width / 2, area.minX + 8, area.maxX - s.width - 8)
            return (CGRect(x: x, y: top, width: s.width, height: s.height), clamp(b.midX - x, 24, s.width - 24))
        }
        let y = clamp(b.maxY - s.height - 10, area.minY + 8, area.maxY - s.height - 4)
        // A small buddy is shorter than the bubble, which then reaches down to the strip: stand clear of both.
        let near = strip.flatMap { $0.minY < y + s.height && $0.maxY > y ? $0 : nil }
        let left = min(b.minX, near?.minX ?? b.minX) - s.width - 4, x = left >= area.minX + 8 ? left : max(b.maxX, near?.maxX ?? b.maxX) + 4
        return (CGRect(x: x, y: y, width: s.width, height: s.height), nil)
    }
    /// Where a card goes when other windows already stand by the buddy: `at` when that is free, else over, under, left or
    /// right of the one in the way, the nearest that fits.
    static func clear(_ s: CGSize, at: CGPoint, of others: [CGRect], area: CGRect) -> CGPoint {
        func free(_ p: CGPoint) -> Bool { let r = CGRect(origin: p, size: s); return area.contains(r) && !others.contains { $0.intersects(r) } }
        if free(at) { return at }
        let spots = others.flatMap { o in
            [CGPoint(x: at.x, y: o.maxY + 8), CGPoint(x: at.x, y: o.minY - s.height - 8), CGPoint(x: o.minX - s.width - 8, y: at.y), CGPoint(x: o.maxX + 8, y: at.y)]
                .map { CGPoint(x: clamp($0.x, area.minX + 8, area.maxX - s.width - 8), y: clamp($0.y, area.minY + 8, area.maxY - s.height - 8)) }
        }
        return spots.filter(free).min { hypot($0.x - at.x, $0.y - at.y) < hypot($1.x - at.x, $1.y - at.y) } ?? at
    }
    /// Left of the buddy and of its strip, or right of them when there is no room.
    static func chat(_ s: CGSize, buddy b: CGRect, strip: CGRect?, area: CGRect) -> CGPoint {
        let y = clamp(b.minY + 12, area.minY + 8, area.maxY - s.height - 8)
        // Only a strip the chat would actually run into pushes it further away.
        let near = strip.flatMap { $0.minY < y + s.height && $0.maxY > y ? $0 : nil }
        var x = min(b.minX + 8, near.map { $0.minX - 6 } ?? .infinity) - s.width
        if x < area.minX + 8 { x = max(b.maxX - 8, near.map { $0.maxX + 6 } ?? -.infinity) }
        return CGPoint(x: clamp(x, area.minX + 8, area.maxX - s.width - 8), y: y)
    }
    private static func clamp(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max(v, low), max(low, high)) }
}
