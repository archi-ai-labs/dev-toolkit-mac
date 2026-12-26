import AppKit

// Dragging tabs, screens and servers about in the window. What each drag does is on a menu or a key as well.

extension TermWindow {
    /// What is held.
    enum Load { case tab(TermSpace), screen(TermSession), place(TermSession.Kind) }
    private enum Drop {
        case nothing, full
        case into(TermSpace)
        /// A tab of its own, between two others.
        case between(Int)
        /// Among the screens in front.
        case among(Int)
    }

    /// Follows the pointer until the button is let go of. Esc leaves everything as it was.
    func drag(_ load: Load, _ start: NSEvent) {
        guard attachedSheet == nil else { return }
        let (icon, name): (String, String) = switch load {
        case .tab(let t): (t.panes.count > 1 ? "square.grid.2x2" : "macwindow", Self.name(t))
        case .screen(let s): (s.kind == .local ? "laptopcomputer" : "server.rack", Self.name(s))
        case .place(let k): (k == .local ? "laptopcomputer" : "server.rack", k.server ?? L("This Mac", "Máy này"))
        }
        let ghost = TermGhost(look, icon: icon, name: name)
        root.addSubview(ghost)
        NSCursor.closedHand.push()
        var drop = Drop.nothing, done = false
        // The screens in front as they would be.
        func foresee(_ i: Int) {
            guard let t = space else { return }
            func one(_ s: TermSession, _ mine: Bool) -> (id: String, name: String, mine: Bool) { ("\(ObjectIdentifier(s))", Self.name(s), mine) }
            var list = t.panes.map { one($0, false) }
            switch load {
            case .tab(let o): list.insert(contentsOf: o.panes.map { one($0, true) }, at: min(i, list.count))
            case .place: list.insert(("new", name, true), at: min(i, list.count))
            case .screen(let s): if let k = t.panes.firstIndex(where: { $0 === s }) { list.remove(at: k); list.insert(one(s, true), at: i > k ? i - 1 : i) }
            }
            stage.foresee(list)
        }
        func follow(_ e: NSEvent) {
            let p = root.convert(e.locationInWindow, from: nil)
            drop = target(load, at: e.locationInWindow)
            switch drop {
            case .nothing: ghost.says = ""
            case .full: ghost.says = L("No room: \(TermTiling.most) screens at most", "Hết chỗ: tối đa \(TermTiling.most) màn")
            case .into(let t): ghost.says = L("Into “\(short(Self.name(t)))”", "Gộp vào “\(short(Self.name(t)))”")
            case .between: if case .tab = load { ghost.says = L("Move here", "Chuyển tới đây") } else { ghost.says = L("A tab of its own", "Thành tab riêng") }
            case .among: if case .screen = load { ghost.says = L("Move here", "Chuyển tới đây") } else { ghost.says = L("Side by side", "Mở cạnh nhau") }
            }
            if case .into(let t) = drop { strip.light(tab: tabs.firstIndex { $0 === t }, gap: nil) } else if case .between(let g) = drop { strip.light(tab: nil, gap: g) } else { strip.light(tab: nil, gap: nil) }
            if case .among(let i) = drop { foresee(i) } else { stage.foresee(nil) }
            ghost.setFrameOrigin(NSPoint(x: min(max(4, p.x + 10), root.bounds.width - ghost.frame.width - 4), y: min(max(4, p.y + 12), root.bounds.height - ghost.frame.height - 4)))
        }
        follow(start)
        while !done, let e = nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
            switch e.type {
            case .leftMouseDragged: follow(e)
            case .keyDown: if e.keyCode == 53 { drop = .nothing; done = true }
            default: follow(e); done = true
            }
        }
        NSCursor.pop()
        ghost.removeFromSuperview()
        strip.light(tab: nil, gap: nil); stage.foresee(nil)
        settle(load, drop)
    }
    private func short(_ s: String) -> String { s.count > 24 ? s.prefix(23) + "…" : s }

    private func target(_ load: Load, at point: NSPoint) -> Drop {
        let s = strip.convert(point, from: nil), m = stage.convert(point, from: nil)
        // Its program may have ended while it was held.
        switch load {
        case .tab(let t): if !tabs.contains(where: { $0 === t }) { return .nothing }
        case .screen(let p): if !sessions.contains(where: { $0 === p }) { return .nothing }
        case .place: break
        }
        if strip.bounds.contains(s) {
            if let i = strip.tab(at: s), tabs.indices.contains(i) {
                let t = tabs[i]
                switch load {
                case .tab(let mine):
                    if t === mine { return .nothing }
                    if !mine.panes.isEmpty, t.body != .files { return t.room >= mine.panes.count ? .into(t) : .full }
                case .screen(let p):
                    if t.panes.contains(where: { $0 === p }) { return .nothing }
                    if t.body != .files { return t.room > 0 ? .into(t) : .full }
                case .place: if t.body != .files { return t.room > 0 ? .into(t) : .full }
                }
            }
            guard let g = strip.gap(at: s) else { return .nothing }
            switch load {
            case .tab(let t): let i = tabs.firstIndex { $0 === t }!; return g == i || g == i + 1 ? .nothing : .between(g)
            case .screen(let p): return tabs.first { $0.panes.contains { $0 === p } }!.panes.count > 1 ? .between(g) : .nothing
            case .place: return .between(g)
            }
        }
        guard let front = space, front.body != .files, let o = stage.opening(at: m) else { return .nothing }
        switch load {
        case .tab(let t):
            if t === front || t.panes.isEmpty { return .nothing }
            return front.room >= t.panes.count ? .among(o) : .full
        case .screen(let p):
            guard let i = front.panes.firstIndex(where: { $0 === p }) else { return .nothing }
            return o == i || o == i + 1 ? .nothing : .among(o)
        case .place: return front.room > 0 ? .among(o) : .full
        }
    }

    private func settle(_ load: Load, _ drop: Drop) {
        switch (load, drop) {
        case (_, .nothing): focusScreen()
        case (_, .full): full()
        case (.tab(let t), .into(let o)): merge(t, into: o)
        case (.tab(let t), .among(let i)): if let front = space { merge(t, into: front, at: i) }
        case (.tab(let t), .between(let g)):
            guard let i = tabs.firstIndex(where: { $0 === t }), let front = space else { return }
            tabs.remove(at: i); tabs.insert(t, at: g > i ? g - 1 : g)
            at = tabs.firstIndex { $0 === front } ?? 0
            refresh(); focusScreen()
        case (.screen(let s), .into(let o)):
            guard let from = tabs.first(where: { $0.panes.contains { $0 === s } }) else { return }
            from.take(s); o.add([s])
            tabs.removeAll { $0 === from && from.panes.isEmpty }
            showing(o)
        case (.screen(let s), .among(let i)): space?.move(s, to: i); arrange(moves: true); focusScreen()
        case (.screen(let s), .between(let g)): apart(s, at: g)
        case (.place(let k), .into(let o)):
            at = tabs.firstIndex { $0 === o } ?? at
            arrange(); open([k])
        case (.place(let k), .among(let i)): open([k], at: i)
        case (.place(let k), .between(let g)):
            let n = tabs.count
            newTab(k)
            if tabs.count > n, g < n { let t = tabs.removeLast(); tabs.insert(t, at: g); at = g; refresh() }
        }
    }
}
