import AppKit

/// Lies over a screen while its server has not said anything yet: where it is connecting to, how far it has come and for how long; then why
/// it did not work. The terminal under it keeps the keyboard and gets every key, and this goes the moment there is something to read there.
final class TermWaitView: NSView {
    var onStop: () -> Void = {}, onAgain: () -> Void = {}, onEdit: () -> Void = {}, onFocus: () -> Void = {}
    private let look: FormLook
    private let name = NSTextField(labelWithString: ""), place = NSTextField(labelWithString: ""), track = TermTrack(), tile = NSImageView(), spin = NSProgressIndicator(), sign = NSImageView()
    private let step = NSTextField(wrappingLabelWithString: ""), time = NSTextField(labelWithString: ""), hint = NSTextField(wrappingLabelWithString: ""), line = NSTextField(wrappingLabelWithString: "")
    private var stop: FormButton!, again: FormButton!, first: FormButton!, edit: FormButton!, more: FormButton!, logs: FormButton!
    private var log: NSScrollView?, text: NSTextView?
    private var now: TermConnect?, saved = false, many = false, timer: Timer?
    /// The clock; a picture sets its own.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor; layer?.masksToBounds = true
        func dress(_ t: NSTextField, _ f: NSFont, _ c: NSColor) { t.font = f; t.textColor = c }
        dress(name, look.font(20, .medium), look.ink); dress(place, look.font(13), look.quiet)
        dress(step, look.font(15, .medium), look.ink); dress(time, .monospacedDigitSystemFont(ofSize: 14, weight: .regular), look.quiet)
        dress(hint, look.font(14), look.quiet); dress(line, .monospacedSystemFont(ofSize: 12, weight: .regular), look.quiet)
        name.lineBreakMode = .byTruncatingMiddle; place.lineBreakMode = .byTruncatingMiddle
        step.isSelectable = false; hint.isSelectable = false; line.isSelectable = true; line.maximumNumberOfLines = 3; line.cell?.truncatesLastVisibleLine = true
        spin.style = .spinning; spin.controlSize = .small; spin.isDisplayedWhenStopped = false; spin.setAccessibilityElement(false)
        sign.setAccessibilityElement(false); track.look = look
        tile.wantsLayer = true; tile.layer?.backgroundColor = look.tile(.server).cgColor; tile.layer?.cornerRadius = min(look.corner, 12)
        tile.image = look.icon("server.rack", 20, look.hue(.server)); tile.setAccessibilityElement(false)
        stop = FormButton(L("Cancel", "Huỷ"), .plain, look) { [weak self] in self?.onStop() }
        again = FormButton(L("Try again", "Thử lại"), .plain, look) { [weak self] in self?.onAgain() }
        first = FormButton(L("Try again", "Thử lại"), .primary, look) { [weak self] in self?.onAgain() }
        edit = FormButton(L("Edit server", "Sửa server"), .plain, look) { [weak self] in self?.onEdit() }
        more = FormButton("", .link, look) { [weak self] in self?.flip() }
        logs = FormButton("", .plain, look) { [weak self] in self?.flip() }
        for v in [tile, name, place, track, spin, sign, step, time, hint, line, stop, again, first, edit, more, logs] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { onFocus() }

    /// `many`: the screen has a bar of its own with the name on it.
    func show(_ kind: TermSession.Kind, _ c: TermConnect, many: Bool) {
        self.many = many; now = c
        name.stringValue = kind.server ?? ""
        if case .saved(let s) = kind { saved = true; place.stringValue = s.place == s.name ? "SSH" : "SSH " + s.place } else { saved = false; place.stringValue = "SSH" }
        switch c.end {
        case nil: step.stringValue = c.step.words(through: c.through)
        case .stopped: step.stringValue = L("Connecting was cancelled.", "Đã huỷ kết nối.")
        case .failed(let f): step.stringValue = f.words
        }
        sign.image = look.icon(c.end == .stopped ? "stop.circle" : "exclamationmark.triangle", 14, c.end == .stopped ? look.quiet : look.warn)
        track.show(c.step, c.end)
        if let text, text.string != words { text.string = words; text.scrollToEndOfDocument(nil) }
        tick(); beat()
    }
    func hide() { now = nil; beat(); shut() }
    private var words: String { now?.log.joined(separator: "\n") ?? "" }
    private var isSlow: Bool { now.map { $0.end == nil && clock() - $0.began >= TermConnect.patience } ?? false }

    /// Seconds are counted only while somebody can see them.
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); beat() }
    private func beat() {
        let on = window != nil && now != nil && now?.end == nil
        if on { spin.startAnimation(nil) } else { spin.stopAnimation(nil) }
        track.turns = on
        guard on != (timer != nil) else { return }
        timer?.invalidate(); timer = nil
        guard on else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func tick() {
        guard let c = now else { return }
        let s = Int(clock() - c.began)
        time.stringValue = c.end == nil && s > 0 ? Self.time(s) : ""
        hint.stringValue = switch c.end { case .failed(let f): f.advice; case .stopped: ""; case nil: isSlow ? c.step.slow(through: c.through) : "" }
        line.stringValue = if case .failed = c.end { c.line } else { "" }
        setAccessibilityLabel([name.stringValue, step.stringValue, hint.stringValue].filter { !$0.isEmpty }.joined(separator: ", "))
        needsLayout = true
    }
    static func time(_ s: Int) -> String { s < 60 ? L("\(s) s", "\(s) giây") : L("\(s / 60) min \(s % 60) s", "\(s / 60) phút \(s % 60) giây") }

    // MARK: All that ssh said

    private func flip() { log == nil ? unfold() : shut() }
    private func unfold() {
        let t = NSTextView(), s = NSScrollView()
        t.isEditable = false; t.drawsBackground = false; t.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular); t.textColor = look.quiet
        t.textContainerInset = NSSize(width: 8, height: 8); t.autoresizingMask = .width; t.isVerticallyResizable = true
        t.setAccessibilityLabel(L("Details of the connection", "Chi tiết kết nối"))
        s.documentView = t; s.drawsBackground = true; s.backgroundColor = look.field; s.hasVerticalScroller = true; s.scrollerStyle = .overlay; s.autohidesScrollers = true
        s.wantsLayer = true; s.layer?.cornerRadius = min(look.small, 8)
        t.string = words
        log = s; text = t
        addSubview(s); needsLayout = true; layoutSubtreeIfNeeded()
        t.scrollToEndOfDocument(nil)
    }
    private func shut() { log?.removeFromSuperview(); log = nil; text = nil; needsLayout = true }

    // MARK: Where it stands

    override func layout() {
        super.layout()
        guard let c = now, bounds.width > 0 else { return }
        let pad: CGFloat = bounds.width < 340 ? 22 : 40, w = max(0, min(520, bounds.width - pad * 2)), ends = c.end != nil, tight = bounds.height < 340
        for b in [more, logs] as [FormButton] {
            let t = log == nil ? L("Show details", "Xem chi tiết") : L("Hide details", "Ẩn chi tiết")
            if b.title != t { b.title = t; b.setAccessibilityLabel(t); b.invalidateIntrinsicContentSize(); b.needsDisplay = true }
        }
        // Cancel is there from the start and stays where it is when Try again comes beside it.
        let buttons = ends ? [first!] + (saved ? [edit!] : []) : [stop!] + (isSlow ? [again!] : [])
        func tall(_ t: NSTextField, _ w: CGFloat) -> CGFloat { t.stringValue.isEmpty ? 0 : t.sizeThatFits(NSSize(width: w, height: 400)).height.rounded(.up) }

        // What there is, from the top; `last`: goes sooner the higher it is, where the screen is too small for all.
        enum Part { case head, track, step, hint, line, buttons, more }
        var parts: [(part: Part, gap: CGFloat, tall: CGFloat, last: Int)] = []
        func gap(_ g: CGFloat) -> CGFloat { tight ? (g * 0.6).rounded() : g }
        let beside = !many && w >= 340   // the details' button has room in the first row
        if !many { parts.append((.head, 0, 48, 3)) }
        parts.append((.track, gap(22), TermTrack.tall, 5))
        parts.append((.step, gap(14), 20, 0))
        if !hint.stringValue.isEmpty { parts.append((.hint, 6, tall(hint, w + 4), 2)) }
        if !line.stringValue.isEmpty { parts.append((.line, 12, min(tall(line, w + 4), 48), 4)) }
        parts.append((.buttons, tight ? 10 : 24, 32, 1))
        if !c.log.isEmpty, !beside { parts.append((.more, 12, 24, 6)) }
        let room = bounds.height - (bounds.height < 160 ? 12 : tight ? 14 : 32)
        func all() -> CGFloat { parts.enumerated().reduce(0) { $0 + $1.element.tall + ($1.offset == 0 ? 0 : $1.element.gap) } }
        func drop(_ ok: (Int) -> Bool) -> Bool {
            guard let k = parts.indices.filter({ ok(parts[$0].last) }).max(by: { parts[$0].last < parts[$1].last }) else { return false }
            parts.remove(at: k); return true
        }
        /// The step has the wheel or the sign beside it only where the line above, which shows the same, had no room.
        func mark() -> CGFloat { parts.contains { $0.part == .track } ? 0 : 26 }
        time.isHidden = time.stringValue.isEmpty || w < 200   // the step needs what room there is
        let secs = time.isHidden ? 0 : time.intrinsicContentSize.width.rounded(.up) + 14
        func fit() { if let i = parts.firstIndex(where: { $0.part == .step }) { parts[i].tall = max(20, tall(step, max(40, w - mark() - secs) + (mark() == 0 ? 2 : 0))); if mark() > 0 { parts[i].gap = 16 } } }
        fit()
        while all() > room, drop({ $0 > 0 }) { fit() }
        // The details take the place of what they say too; no button for them where they would not fit even so.
        let least = parts.filter { $0.last <= 1 || $0.part == .head || $0.part == .more }.reduce(0) { $0 + $1.tall + $1.gap } + 78
        let can = !c.log.isEmpty && least <= room
        if !can { parts.removeAll { $0.part == .more } }
        let opened = log != nil && can && (beside || parts.contains { $0.part == .more })
        if opened { while room - all() < 150, drop({ [2, 4, 5].contains($0) }) { fit() } }

        for v in [tile, name, place, track, hint, line, more, logs] as [NSView] { v.isHidden = true }
        for b in [stop, again, first, edit] as [FormButton] { b.isHidden = true }
        log?.isHidden = !opened
        let x = ((bounds.width - w) / 2).rounded(), side = mark()
        spin.isHidden = side == 0
        var y = opened ? 16 : ((bounds.height - all()) * 0.42).rounded()
        for (i, p) in parts.enumerated() {
            if i > 0 { y += p.gap }
            func put(_ v: NSView) { v.isHidden = false; v.frame = NSRect(x: x - 2, y: y, width: w + 4, height: p.tall) }   // a label sets its letters 2 in
            switch p.part {
            case .head:
                let l = beside && can ? logs.intrinsicContentSize.width : 0, tx = x + 62, tw = max(0, w - 62 - (l > 0 ? l + 16 : 0))
                tile.isHidden = false; tile.frame = NSRect(x: x, y: y, width: 48, height: 48)
                name.isHidden = false; name.frame = NSRect(x: tx - 2, y: y, width: tw + 2, height: 26)
                place.isHidden = false; place.frame = NSRect(x: tx - 2, y: y + 28, width: tw + 2, height: 18)
                if l > 0 { logs.isHidden = false; logs.frame = NSRect(x: x + w - l, y: y + 8, width: l, height: 32) }
            case .track: track.isHidden = false; track.frame = NSRect(x: x - TermTrack.over, y: y, width: w + TermTrack.over, height: p.tall)
            case .step:
                spin.frame = NSRect(x: x, y: y + 2, width: 16, height: 16); sign.frame = NSRect(x: x - 1, y: y + 1, width: 18, height: 18); sign.isHidden = !ends || side == 0
                step.frame = NSRect(x: x + side - (side == 0 ? 2 : 0), y: y, width: max(40, w - side - secs) + (side == 0 ? 2 : 0), height: p.tall)
                time.frame = NSRect(x: x + w - secs + 12, y: y + 1, width: max(0, secs - 10), height: 18)
            case .hint: put(hint)
            case .line: put(line)
            case .buttons:
                var bx = x
                for b in buttons {
                    let s = b.intrinsicContentSize.width
                    guard bx + s <= x + w + 1 else { break }
                    b.isHidden = false; b.frame = NSRect(x: bx, y: y, width: s, height: 32); bx += s + 10
                }
            case .more: let s = more.intrinsicContentSize.width; more.isHidden = false; more.frame = NSRect(x: x - 6, y: y, width: s, height: 24)
            }
            y += p.tall
        }
        if opened { log!.frame = NSRect(x: x, y: y + 12, width: w, height: max(0, bounds.height - y - 28)) }
    }
}

/// From this Mac to the server's prompt: a plug with a ring turning round it, a line, and the prompt at the far end. The line is coloured as
/// far as `ssh` has said it came, one dot for each step behind; not a part of the time, which nobody knows.
private final class TermTrack: NSView {
    static let tall: CGFloat = 44, over: CGFloat = 8   // the ring stands out to the left of the edge that all else keeps to
    var look: FormLook!
    private var at = TermStep.unknown, end: TermConnect.End?
    private let ring = CAShapeLayer(), wheel = NSView()
    var turns = false { didSet { if turns != oldValue { turn() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wheel.wantsLayer = true; wheel.layer?.addSublayer(ring); addSubview(wheel)
        ring.fillColor = nil; ring.lineWidth = 4
        let p = CGMutablePath(); p.addArc(center: CGPoint(x: 22, y: 22), radius: 20, startAngle: 0.9, endAngle: .pi * 2 - 0.6, clockwise: false)
        ring.path = p; ring.bounds = CGRect(x: 0, y: 0, width: 44, height: 44); ring.position = CGPoint(x: 22, y: 22)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); wheel.frame = NSRect(x: 0, y: 0, width: 44, height: 44) }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); turn() }

    func show(_ step: TermStep, _ e: TermConnect.End?) {
        guard step != at || e != end || ring.strokeColor == nil else { return }
        at = step; end = e; ring.strokeColor = look.accent.cgColor; needsDisplay = true
    }
    private func turn() {
        ring.removeAllAnimations(); wheel.isHidden = !turns
        guard turns, window != nil else { return }
        // With less motion asked for it still has to look alive: it fades slowly in and out.
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, a = CABasicAnimation(keyPath: still ? "opacity" : "transform.rotation.z")
        a.fromValue = still ? 1 : 0; a.toValue = still ? 0.35 : -Double.pi * 2; a.duration = still ? 1.2 : 1.1; a.autoreverses = still
        a.repeatCount = .infinity; a.isRemovedOnCompletion = false
        ring.add(a, forKey: "turn")
    }

    override func draw(_ dirtyRect: NSRect) {
        let behind = switch at { case .unknown, .address: 0; case .reach, .answer: 1; case .key: 2; case .sign: 3; case .shell: 4 }
        let y = bounds.midY, r: CGFloat = 14, a = Self.over + r, b = bounds.width - r, rest = look.shade(0.3)
        let done = end == nil ? look.accent : look.quiet, start = switch end { case nil: look.accent; case .stopped: look.quiet; case .failed: look.warn }
        func bar(_ from: CGFloat, _ to: CGFloat, _ c: NSColor) { c.setFill(); NSRect(x: from, y: y - 1.5, width: max(0, to - from), height: 3).fill() }
        func round(_ x: CGFloat, _ r: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill() }
        func stop(_ i: Int) -> CGFloat { a + (b - a) * CGFloat(i) / 5 }
        bar(a, b, rest); bar(a, stop(behind), done)
        for i in 1...4 { round(stop(i), 4, i <= behind ? done : rest) }
        if turns { round(a, 18, look.ground) }   // a little air inside the ring
        round(a, r, start); round(b, r, rest)
        func sign(_ n: String, _ x: CGFloat, _ c: NSColor) {
            guard let i = look.icon(n, 12, c, .semibold) else { return }
            i.draw(in: NSRect(x: x - i.size.width / 2, y: y - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        sign(end == nil ? "powerplug.fill" : end == .stopped ? "xmark" : "exclamationmark", a, end == nil ? look.onAccent : look.ground)
        let t = NSAttributedString(string: ">_", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold), .foregroundColor: look.ink]), s = t.size()
        t.draw(at: NSPoint(x: b - s.width / 2, y: y - s.height / 2))
    }
}

/// The small wheel that stands in for an icon while a connection is on its way.
final class TermSpin: NSProgressIndicator {
    init() {
        super.init(frame: .zero)
        style = .spinning; controlSize = .small; isDisplayedWhenStopped = false; isHidden = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    var turns = false { didSet { guard turns != oldValue else { return }; isHidden = !turns; if turns { startAnimation(nil) } else { stopAnimation(nil) } } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
