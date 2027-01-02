import Foundation

/// One timer for everybody who looks at the keys again and again (CopyKeys, FlickSign). It goes at the pace of whoever needs it
/// fastest and everybody looks each time, so nobody ever looks later than with a timer of their own. Nobody there: no timer.
@MainActor final class KeyLoop {
    static let shared = KeyLoop()
    private struct Looker { let id: ObjectIdentifier; var every: Double, slack: Double; let look: () -> Void }
    private var lookers: [Looker] = [], timer: Timer?
    /// Seconds between two looks now; nil while it stands still.
    private(set) var every: Double?

    /// Comes in, or changes its pace. `slack`: how late a look may be.
    func join(_ who: AnyObject, every: Double, slack: Double, _ look: @escaping () -> Void) {
        let id = ObjectIdentifier(who), new = Looker(id: id, every: every, slack: slack, look: look)
        if let i = lookers.firstIndex(where: { $0.id == id }) { lookers[i] = new } else { lookers.append(new) }
        pace()
    }
    func leave(_ who: AnyObject) {
        lookers.removeAll { $0.id == ObjectIdentifier(who) }
        pace()
    }

    private func pace() {
        let next = lookers.map(\.every).min()
        guard next != every else { return }
        timer?.invalidate(); timer = nil; every = next
        guard let next else { return }
        let t = Timer(timeInterval: next, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = lookers.filter { $0.every == next }.map(\.slack).min() ?? 0
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    /// One look may bring others in or send them away.
    func tick() {
        for l in lookers where lookers.contains(where: { $0.id == l.id }) { l.look() }
    }
}
