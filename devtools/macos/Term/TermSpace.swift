import CoreGraphics
import Foundation

/// Where the screens of one tab go: rows and columns worked out from how many there are and how much room there is, so
/// nobody has to drag dividers.
enum TermTiling {
    static let most = 16
    /// Narrower than this a log line is cut too often to read: about 60 letters.
    private static let readable: CGFloat = 420

    static func columns(_ n: Int, in size: CGSize) -> Int {
        guard n > 1, size.width > 0, size.height > 0 else { return 1 }
        // Side by side while each is wide enough: a log reads best tall.
        if n <= 3, size.width / CGFloat(n) >= readable { return n }
        func score(_ c: Int) -> CGFloat {
            let rows = (n + c - 1) / c, shape = (size.width / CGFloat(c)) / (size.height / CGFloat(rows))
            return abs(log(shape / 1.6)) + CGFloat(rows * c - n) * 0.08   // about as wide as a page of a terminal, few gaps to fill
        }
        return (1...n).min(by: { score($0) < score($1) }) ?? 1
    }

    /// One place for each, row by row from the top left. A last row with fewer in it shares the whole width.
    static func frames(_ n: Int, in size: CGSize, gap: CGFloat) -> [CGRect] {
        guard n > 0 else { return [] }
        let c = columns(n, in: size), rows = (n + c - 1) / c
        func cut(_ whole: CGFloat, _ parts: Int, _ i: Int) -> (CGFloat, CGFloat) {
            let each = (whole - gap * CGFloat(parts - 1)) / CGFloat(parts)
            let a = ((each + gap) * CGFloat(i)).rounded(), b = i == parts - 1 ? whole : ((each + gap) * CGFloat(i) + each).rounded()
            return (a, max(0, b - a))
        }
        return (0..<n).map { i in
            let r = i / c, here = r == rows - 1 ? n - c * (rows - 1) : c
            let (x, w) = cut(size.width, here, i % c), (y, h) = cut(size.height, rows, r)
            return CGRect(x: x, y: y, width: w, height: h)
        }
    }

    /// The one that lies in that direction; nil at the edge.
    static func next(from i: Int, dx: Int, dy: Int, in f: [CGRect]) -> Int? {
        guard f.indices.contains(i) else { return nil }
        let a = f[i]
        return f.indices.filter { k in
            k != i && (dx > 0 ? f[k].minX >= a.maxX : dx < 0 ? f[k].maxX <= a.minX : dy > 0 ? f[k].minY >= a.maxY : f[k].maxY <= a.minY)
        }.min(by: { p, q in
            func far(_ k: Int) -> CGFloat { abs(f[k].midX - a.midX) * (dx == 0 ? 3 : 1) + abs(f[k].midY - a.midY) * (dy == 0 ? 3 : 1) }
            return far(p) < far(q)
        })
    }
}

/// One tab: the page for a new one, one to sixteen screens side by side, or the files of a server.
final class TermSpace {
    enum Body { case start, screens, files }
    var body: Body
    private(set) var panes: [TermSession] = [] { didSet { if (panes.count > 1) != (oldValue.count > 1) { side = nil } } }
    /// The list on the left, when the person put it away in this tab or took it back.
    var side: Bool?
    /// The screen that has the keyboard.
    private(set) var focus = 0
    /// One screen over all the others.
    var big = false
    /// What is typed goes to every screen of the tab. Only the person turns it on, for the screens that are there: one that comes later or
    /// is started again turns it off, so nothing is typed into a server nobody had in mind.
    var together = false { didSet { if panes.count < 2 { together = false } } }
    /// The name of the saved group it was opened from.
    var name = "", saved: String?
    /// What a page of files is about.
    var page: AnyObject?

    init(_ body: Body) { self.body = body }
    /// The list is for the Station's pages and for screens seen together. One terminal, or files, get the whole width.
    var showsSide: Bool { body == .start || (panes.count > 1 && side != false) }
    var current: TermSession? { panes.indices.contains(focus) ? panes[focus] : nil }
    var room: Int { body == .files ? 0 : TermTiling.most - panes.count }
    /// Who gets what is typed: the screen in front first. With all of them typed in, those whose program has ended or whose server is lost are left out.
    var typists: [TermSession] {
        guard let c = current else { return [] }
        let up = together ? ([c] + panes.filter { $0 !== c }).filter(\.takes) : []
        return up.isEmpty ? [c] : up
    }
    /// So many screens get what is typed; 0 while each has its own.
    var reach: Int { together ? panes.count(where: \.takes) : 0 }

    func focus(on s: TermSession) { if let i = panes.firstIndex(where: { $0 === s }) { focus = i } }
    /// Puts them in at that place; the first of them gets the keyboard. False when there is no room.
    @discardableResult
    func add(_ list: [TermSession], at i: Int? = nil) -> Bool {
        guard !list.isEmpty, list.count <= room else { return false }
        let to = min(max(i ?? panes.count, 0), panes.count)
        panes.insert(contentsOf: list, at: to)
        body = .screens; focus = to; big = false; together = false
        return true
    }
    /// The screen itself goes on running.
    func take(_ s: TermSession) {
        guard let i = panes.firstIndex(where: { $0 === s }) else { return }
        panes.remove(at: i)
        if i < focus || focus >= panes.count { focus = max(0, focus - 1) }
        if panes.count < 2 { together = false; big = false }
    }
    /// `to` counts the places as they are before the move.
    func move(_ s: TermSession, to: Int) {
        guard let i = panes.firstIndex(where: { $0 === s }) else { return }
        panes.remove(at: i)
        panes.insert(s, at: min(max(to > i ? to - 1 : to, 0), panes.count))
        big = false
        focus(on: s)
    }
}

/// What two clicks on the top of a window do, as the person has set it for every app (System Settings, Desktop & Dock).
enum TermTopClick: Equatable {
    case zoom, minimize, nothing
    /// `action` is AppleActionOnDoubleClick, `old` the switch it took the place of.
    init(action: String?, old: Bool) {
        switch action?.lowercased() {
        case "none"?: self = .nothing
        case "minimize"?: self = .minimize
        case nil: self = old ? .minimize : .zoom
        default: self = .zoom   // Maximize, Fill, and whatever comes next
        }
    }
}
