import AppKit

/// Lies over a screen while its server has not said anything yet: where it is connecting to, how far it has come and for how long; then why
/// it did not work. The terminal under it keeps the keyboard and gets every key, and this goes the moment there is something to read there.
final class TermWaitView: NSView {
    var onStop: () -> Void = {}, onAgain: () -> Void = {}, onEdit: () -> Void = {}, onFocus: () -> Void = {}
    private let look: FormLook
    private let name = NSTextField(labelWithString: ""), place = NSTextField(labelWithString: ""), bars = TermSteps(), spin = NSProgressIndicator(), sign = NSImageView()
    private let step = NSTextField(wrappingLabelWithString: ""), time = NSTextField(labelWithString: ""), hint = NSTextField(wrappingLabelWithString: ""), line = NSTextField(wrappingLabelWithString: "")
    private var stop: FormButton!, again: FormButton!, first: FormButton!, edit: FormButton!, more: FormButton!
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
        dress(name, look.font(20, .semibold), look.ink); dress(place, look.font(13), look.quiet)
        dress(step, look.font(15, .medium), look.ink); dress(time, .monospacedDigitSystemFont(ofSize: 14, weight: .regular), look.quiet)
        dress(hint, look.font(14), look.quiet); dress(line, .monospacedSystemFont(ofSize: 12, weight: .regular), look.quiet)
        name.lineBreakMode = .byTruncatingMiddle; place.lineBreakMode = .byTruncatingMiddle
        step.isSelectable = false; hint.isSelectable = false; line.isSelectable = true; line.maximumNumberOfLines = 3; line.cell?.truncatesLastVisibleLine = true
        spin.style = .spinning; spin.controlSize = .small; spin.isDisplayedWhenStopped = false; spin.setAccessibilityElement(false)
        sign.setAccessibilityElement(false); bars.look = look
        stop = FormButton(L("Cancel", "Huỷ"), .plain, look) { [weak self] in self?.onStop() }
        again = FormButton(L("Try again", "Thử lại"), .plain, look) { [weak self] in self?.onAgain() }
        first = FormButton(L("Try again", "Thử lại"), .primary, look) { [weak self] in self?.onAgain() }
        edit = FormButton(L("Edit server", "Sửa server"), .plain, look) { [weak self] in self?.onEdit() }
        more = FormButton("", .link, look) { [weak self] in self?.flip() }
        for v in [name, place, bars, spin, sign, step, time, hint, line, stop, again, first, edit, more] as [NSView] { addSubview(v) }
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
        if case .saved(let s) = kind { saved = true; place.stringValue = s.place == s.name ? "" : s.place } else { saved = false; place.stringValue = "" }
        switch c.end {
        case nil: step.stringValue = c.step.words(through: c.through)
        case .stopped: step.stringValue = L("Connecting was cancelled.", "Đã huỷ kết nối.")
        case .failed(let f): step.stringValue = f.words
        }
        sign.image = look.icon(c.end == .stopped ? "stop.circle" : "exclamationmark.triangle", 14, c.end == .stopped ? look.quiet : look.warn)
        bars.at = c.step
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
        let pad: CGFloat = bounds.width < 340 ? 14 : 32, w = max(0, min(460, bounds.width - pad * 2)), ends = c.end != nil
        let title = more.title, open = log == nil ? L("Show details", "Xem chi tiết") : L("Hide details", "Ẩn chi tiết")
        if title != open { more.title = open; more.setAccessibilityLabel(open); more.invalidateIntrinsicContentSize(); more.needsDisplay = true }
        let buttons = ends ? [first!] + (saved ? [edit!] : []) : isSlow ? [again!, stop!] : []
        func tall(_ t: NSTextField, _ w: CGFloat) -> CGFloat { t.stringValue.isEmpty ? 0 : t.sizeThatFits(NSSize(width: w, height: 400)).height.rounded(.up) }
        time.isHidden = time.stringValue.isEmpty || w < 200   // the step needs what room there is
        let secs = time.isHidden ? 0 : time.intrinsicContentSize.width.rounded(.up) + 14, stepWide = max(40, w - 28 - secs), stepTall = max(20, tall(step, stepWide))

        // What there is, from the top; `last`: goes sooner the higher it is, where the screen is too small for all.
        enum Part { case name, place, bars, step, hint, line, buttons, more }
        var parts: [(part: Part, gap: CGFloat, tall: CGFloat, last: Int)] = []
        if !many { parts.append((.name, 0, 26, 3)); if !place.stringValue.isEmpty { parts.append((.place, 2, 18, 6)) } }
        if !ends { parts.append((.bars, 18, 3, 5)) }
        parts.append((.step, 16, stepTall, 0))
        if !hint.stringValue.isEmpty { parts.append((.hint, 8, tall(hint, w), 2)) }
        if !line.stringValue.isEmpty { parts.append((.line, 12, min(tall(line, w), 48), 4)) }
        if !buttons.isEmpty { parts.append((.buttons, 18, 32, 1)) }
        if !c.log.isEmpty { parts.append((.more, 12, 24, 7)) }
        let room = bounds.height - (bounds.height < 160 ? 12 : 32)
        func all() -> CGFloat { parts.enumerated().reduce(0) { $0 + $1.element.tall + ($1.offset == 0 ? 0 : $1.element.gap) } }
        while all() > room, let k = parts.indices.max(by: { parts[$0].last < parts[$1].last }), parts[k].last > 0 { parts.remove(at: k) }
        let logs = log != nil && room - all() > 70 && parts.contains { $0.part == .more }

        for v in [name, place, bars, hint, line, more] as [NSView] { v.isHidden = true }
        for b in [stop, again, first, edit] as [FormButton] { b.isHidden = true }
        log?.isHidden = !logs
        let x = ((bounds.width - w) / 2).rounded()
        var y = logs ? 16 : ((bounds.height - all()) * 0.42).rounded()
        for (i, p) in parts.enumerated() {
            if i > 0 { y += p.gap }
            func put(_ v: NSView) { let l: CGFloat = v is NSTextField ? 2 : 0; v.isHidden = false; v.frame = NSRect(x: x - l, y: y, width: w + l * 2, height: p.tall) }   // a label sets its letters 2 in
            switch p.part {
            case .name: put(name)
            case .place: put(place)
            case .bars: put(bars)
            case .step:
                spin.frame = NSRect(x: x, y: y + 2, width: 16, height: 16); sign.frame = NSRect(x: x - 1, y: y + 1, width: 18, height: 18); sign.isHidden = !ends
                step.frame = NSRect(x: x + 26, y: y, width: stepWide, height: p.tall)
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
        if logs { log!.frame = NSRect(x: x, y: y + 8, width: w, height: max(0, bounds.height - y - 24)) }
    }
}

/// Five short lines, one for each step that is behind or under way. None is lit where the step is not known.
private final class TermSteps: NSView {
    var look: FormLook!
    var at = TermStep.unknown { didSet { if at != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let n = switch at { case .unknown: 0; case .address: 1; case .reach, .answer: 2; case .key: 3; case .sign: 4; case .shell: 5 }
        let gap: CGFloat = 5, w = (bounds.width - gap * 4) / 5
        for i in 0..<5 {
            (i < n ? look.accent : look.shade(0.16)).setFill()
            NSBezierPath(roundedRect: NSRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
        }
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
