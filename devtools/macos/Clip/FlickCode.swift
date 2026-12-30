import CoreGraphics

/// ⌥⌘ as a code: touch the two keys alone for a moment and three names stand around the pointer; a flick of the pointer up, left or
/// right opens one; down leaves what is open. Held ⌥⌘ and a flick opens it without waiting. Pure: events come with their own time, nothing is read here.
///
/// Only which modifier keys are down, that *some* other key or button was pressed, and where the pointer is. Never which key.
struct FlickCode {
    enum Way: String, CaseIterable { case up, left, right, down }
    enum Event: Equatable {
        case mods(command: Bool, option: Bool, other: Bool)
        /// Another key or a mouse button: this was ⌥⌘ for somebody else.
        case press
        /// An arrow, heard only while the names stay (`isWaiting`).
        case arrow(Way)
        case close
        case at(CGPoint)
        case tick
    }
    enum Result: Equatable { case show, hide, pick(Way) }

    /// Longest touch, how long held ⌥⌘ waits before it shows the names, how far a flick goes, how long the names stay.
    static let touch = 0.3, peek = 0.22, reach: CGFloat = 45, stay = 4.0

    private enum Step { case idle, one, held, waiting, spent }
    private var step = Step.idle, began = 0.0, armed = 0.0, from: CGPoint?
    private(set) var isShowing = false
    /// Something of ours is in front, so down goes back from it. Otherwise down means never mind.
    var hasBack = false
    /// The names stay with no key down: arrows and Esc belong to them now.
    var isWaiting: Bool { step == .waiting }
    /// Nothing under way: looking at the modifier keys now and then is enough.
    var isIdle: Bool { step == .idle }

    mutating func feed(_ event: Event, at now: Double) -> Result? {
        switch step {
        case .waiting: return wait(event, now)
        case .idle, .one, .held, .spent: return hold(event, now)
        }
    }

    private mutating func hold(_ event: Event, _ now: Double) -> Result? {
        switch event {
        case .mods(false, false, false):
            if step == .held, now - began <= Self.touch {
                step = .waiting; from = nil
                if isShowing { return nil }
                isShowing = true
                return .show
            }
            return end(.idle)
        case .mods(_, _, true): return end(.spent)
        case .mods(let command, let option, false):
            if step == .spent { return nil }
            if step == .idle { step = .one; began = now }
            if command, option, step == .one { step = .held; armed = now; from = nil }
            return nil   // the two keys come down, and go up, one after the other
        case .press, .close, .arrow: return step == .idle ? nil : end(.spent)
        case .at(let p): return step == .held ? flick(p, then: .spent) : nil
        case .tick:
            guard step == .held, !isShowing, now - armed >= Self.peek else { return nil }
            isShowing = true
            return .show
        }
    }

    private mutating func wait(_ event: Event, _ now: Double) -> Result? {
        switch event {
        case .arrow(.down) where !hasBack: return end(.idle)
        case .arrow(let way): _ = end(.idle); return .pick(way)
        case .at(let p): return flick(p, then: .idle)
        case .mods(false, false, false): return nil
        case .mods: return end(.spent)
        case .press, .close: return end(.idle)
        case .tick: return now - began > Self.stay ? end(.idle) : nil
        }
    }

    /// y grows upwards, as on the screen of a Mac.
    private mutating func flick(_ p: CGPoint, then next: Step) -> Result? {
        guard let from else { self.from = p; return nil }
        let dx = p.x - from.x, dy = p.y - from.y
        guard hypot(dx, dy) >= Self.reach else { return nil }
        let hidden = end(next)
        if abs(dy) > abs(dx) { return dy > 0 ? .pick(.up) : hasBack ? .pick(.down) : hidden }
        return .pick(dx < 0 ? .left : .right)
    }

    private mutating func end(_ next: Step) -> Result? {
        defer { step = next; isShowing = false; from = nil }
        return isShowing ? .hide : nil
    }
}
