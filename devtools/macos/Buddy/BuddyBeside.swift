import AppKit
import SwiftUI

// The two small windows that keep the buddy company: the strip of numbers and the speech bubble.

/// Never takes the keyboard, follows the buddy to every Space.
final class BesidePanel<Content: View>: NSPanel {
    /// Buttons answer the first click although Dev Buddy is not the active app.
    private final class Host: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    init(_ content: Content, shadow: Bool) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = shadow
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        appearance = BuddyTheme.now.appearance
        let host = Host(rootView: content)
        host.sizingOptions = []   // the controller sizes the window, so it can keep it beside the buddy
        contentView = host
    }
    override var canBecomeKey: Bool { false }
    func show(_ content: Content) -> CGSize {
        guard let host = contentView as? Host else { return .zero }
        host.rootView = content
        host.sizingOptions = [.intrinsicContentSize]
        let s = host.fittingSize
        host.sizingOptions = []
        return CGSize(width: s.width.rounded(.up), height: s.height.rounded(.up))
    }
}

// MARK: The strip

struct InfoStrip: View {
    var rows: [InfoRow], style: InfoStyle, draw = InfoDraw.usual
    var open: (InfoItem) -> Void
    /// Focusing until then: a countdown that keeps itself up to date. Clicking it opens the menu, where it can be stopped.
    var focus: Date? = nil
    var focusFrom: Date? = nil
    /// Keeping quiet: shown so the quiet is never a guess.
    var hush: Hush? = nil
    var tapFocus: () -> Void = {}
    /// The one bar with every chosen row: the pointer rests on it.
    var wide = false
    var hover: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 6) {
            if !rows.isEmpty { numbers }
            // Quiet and focus side by side, on one line, under the numbers: the strip hangs below the buddy,
            // so starting focus adds to the bottom and the numbers stay where they were.
            if hush != nil || focus != nil {
                // As wide as the numbers under them, split evenly, so the two lines meet at both ends.
                HStack(spacing: 6) {
                    if let hush { quiet(hush).frame(maxWidth: .infinity) }
                    if let focus { countdown(focus).frame(maxWidth: .infinity) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .fixedSize()
        .contentShape(Rectangle()).onHover(perform: hover)
    }

    @ViewBuilder private func quiet(_ h: Hush) -> some View {
        Button(action: tapFocus) {
            HStack(spacing: 5) {
                Image(systemName: "moon.zzz.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.accent)
                switch h {
                case .always: Text(L("Quiet", "Im lặng")).foregroundStyle(Tone.quiet)
                case .until(let t, _): Text(timerInterval: Date()...max(t, Date()), countsDown: true).fontWeight(.medium).monospacedDigit().foregroundStyle(Tone.quiet)
                }
            }
            .font(.system(size: 11, design: BuddyTheme.now.mono ? .monospaced : .default))
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 26)
            .background(alignment: .leading) { if case .until(let t, let from) = h { FocusDrain(from: from, until: t) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).buddySurface(radius: corner).fixedSize(horizontal: false, vertical: true)
        .help(L("Keeping quiet. Click to change.", "Đang im lặng. Bấm để đổi."))
    }

    private func countdown(_ until: Date) -> some View {
        Button(action: tapFocus) {
            HStack(spacing: 5) {
                Image(systemName: "timer").font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.accent)
                Text(timerInterval: Date()...max(until, Date()), countsDown: true).fontWeight(.medium).monospacedDigit().foregroundStyle(Tone.quiet)
            }
            .font(.system(size: 11, design: BuddyTheme.now.mono ? .monospaced : .default))
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 26)
            .background(alignment: .leading) { FocusDrain(from: focusFrom ?? Date(), until: until) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).buddySurface(radius: corner).fixedSize(horizontal: false, vertical: true)
        .help(L("Focusing. Click for options, or to stop.", "Đang tập trung. Bấm để xem tuỳ chọn hoặc dừng."))
        .accessibilityLabel(L("Focusing until \(until.formatted(date: .omitted, time: .shortened))", "Tập trung tới \(until.formatted(date: .omitted, time: .shortened))"))
    }

    private var numbers: some View {
        Group {
            switch style {
            case .bar: one
            case .line: line(rows)
            case .card: card
            case .big: big
            }
        }
        .font(.system(size: 12, design: BuddyTheme.now.mono ? .monospaced : .default)).foregroundStyle(Tone.ink).monospacedDigit()
        .buddySurface(radius: corner)
        .fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(L("Information", "Thông tin"))
    }

    /// A pill in the glass look when it is one line; the cards keep their corners.
    private var corner: CGFloat {
        switch BuddyTheme.now { case .glass, .smoke, .graphite, .dial: style == .line || style == .bar ? 13 : 14; case .compact: 6; case .warm: 12 }
    }

    private func button(_ r: InfoRow, @ViewBuilder _ label: () -> some View) -> some View {
        Button { open(r.item) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain).help((r.trouble.map { "\(r.label): \($0.word). \($0.advice)\n" } ?? "") + r.item.hint)
            .accessibilityLabel("\(r.label): \(style == .bar ? r.short ?? r.value : r.value)" + week(r) + (r.trouble.map { ", \($0.word). \($0.advice)" } ?? (r.tone == .warn ? L(", needs attention", ", cần chú ý") : "")))
    }

    /// The Claude bar in words.
    private func week(_ r: InfoRow) -> String {
        (r.mark.map { L(", \(Fmt.percent($0 * 100)) of the week gone", ", đã qua \(Fmt.percent($0 * 100)) tuần") } ?? "")
            + (r.next.map { L(", heading for \($0) at the reset", ", dự đoán \($0) lúc hết tuần") } ?? "") + (r.ends.map { ", " + $0 } ?? "")
    }

    private func value(_ r: InfoRow) -> some View {
        HStack(spacing: 3) {
            if r.tone == .warn { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(Tone.alarm(r.urgent)).pulse(r) }
            Text(r.value).fontWeight(.semibold)
            if let t = r.trouble, !(style == .card && r.item == .cpu) { Text(t.word).fontWeight(.medium) }
        }
        .foregroundStyle(r.tone == .warn ? Tone.alarmText(r.urgent) : r.tone == .dim ? Tone.quiet : Tone.ink)
    }

    private func line(_ rows: [InfoRow]) -> some View {
        HStack(spacing: 0) {
            ForEach(rows) { r in
                if r.id != rows.first?.id { Tone.line.frame(width: 1, height: 12) }
                button(r) {
                    HStack(spacing: 4) {
                        // The time says what it is; every other number needs its name.
                        if r.item != .clock { Text(r.label).foregroundStyle(Tone.quiet) }
                        value(r)
                    }
                    .padding(.horizontal, 8).frame(minHeight: 26)
                    .background { if r.tone == .warn { Tone.alarm(r.urgent).opacity(0.2).pulse(r) } }
                }
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder private var card: some View {
        if draw == .columns { columns } else { table(rows).lineLimit(1).padding(.vertical, 4).frame(width: rows.contains { $0.more != nil || shown($0) != nil } ? 246 : 174) }
    }

    /// This Mac's numbers as upright columns side by side, each with its number and name under it; what is wrong in words
    /// under them all, then Claude's row and the rest as in the table.
    private var columns: some View {
        let (up, rest) = InfoRow.columns(rows), bad = up.filter { shown($0) != nil }
        let width: CGFloat = up.count > 3 || !bad.isEmpty || rest.contains { $0.more != nil || shown($0) != nil } ? 246 : 174
        // Even whole widths, so that every column stands on whole points.
        let each = up.isEmpty ? 0 : ((width - 20) / CGFloat(up.count) / 2).rounded(.down) * 2
        return VStack(spacing: 0) {
            if !up.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(up) { r in
                        button(r) {
                            VStack(spacing: 0) {
                                Column(row: r).overlay(alignment: .topTrailing) { beside(r).frame(width: 12).offset(x: 14) }.padding(.bottom, 4)
                                Text(r.value).fontWeight(.semibold).foregroundStyle(r.tone == .warn ? Tone.alarmText(r.urgent) : r.tone == .dim ? Tone.quiet : Tone.ink).minimumScaleFactor(0.8)
                                Text(r.brief).font(.system(size: 11, design: BuddyTheme.now.mono ? .monospaced : .default)).foregroundStyle(Tone.quiet).minimumScaleFactor(0.8)
                            }
                            .frame(width: each)
                        }
                    }
                }
                .padding(.top, 6).padding(.bottom, bad.isEmpty && rest.isEmpty ? 2 : 6)
                ForEach(bad) { r in
                    button(r) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(r.label) · \(shown(r)!.word)").fontWeight(.medium).foregroundStyle(Tone.alarmText(r.urgent))
                            Text(shown(r)!.advice).font(.system(size: 11)).foregroundStyle(Tone.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 4)
                        .background { Tone.alarm(r.urgent).opacity(0.2).pulse(r) }
                    }
                }
                if !rest.isEmpty { Tone.line.frame(height: 1).padding(.horizontal, bad.isEmpty ? 10 : 0).padding(.bottom, 3) }
            }
            table(rest)
        }
        .lineLimit(1).padding(.vertical, 4).frame(width: width)
    }
    /// Beside a column, where it takes no width from the number: the sign of trouble, or the bolt of the charger.
    @ViewBuilder private func beside(_ r: InfoRow) -> some View {
        if r.tone == .warn { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(Tone.alarm(r.urgent)).pulse(r) }
        else if r.plugged { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(Tone.quiet) }
    }

    private func table(_ rows: [InfoRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                button(r) {
                    VStack(spacing: 3) {
                        HStack(spacing: 10) {
                            Text(r.label).foregroundStyle(Tone.quiet)
                            Spacer(minLength: 0)
                            value(r)
                            if let more = r.more { Text(more).foregroundStyle(Tone.quiet) }
                        }
                        switch r.item {
                        case .cpu where draw == .blocks: CPUBeat(row: r)
                        case .ram, .disk, .battery: if r.share != nil { if draw == .blocks { Blocks(row: r) } else { Meter(row: r) } }
                        default: if r.share != nil { Meter(row: r, levelled: r.item == .cpu) }
                        }
                        if let t = shown(r) {
                            Text(t.advice).font(.system(size: 11)).foregroundStyle(Tone.ink).lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, shown(r) == nil ? 0 : 4).padding(.bottom, shown(r) != nil ? 0 : r.item == .cpu && draw == .blocks ? 4 : r.share != nil ? 2 : 0).frame(minHeight: 26)
                    .background { if r.tone == .warn { Tone.alarm(r.urgent).opacity(0.2).pulse(r) } }
                }
            }
        }
    }
    /// What a row of the table says is wrong. A busy CPU says nothing: its beat has the colour, VoiceOver and the tooltip the words.
    private func shown(_ r: InfoRow) -> InfoAlarm.Trouble? { r.item == .cpu ? nil : r.trouble }

    private var big: some View {
        VStack(spacing: 0) {
            if let first = rows.first {
                button(first) {
                    VStack(spacing: 0) {
                        HStack(spacing: 5) {
                            if first.tone == .warn { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(Tone.alarm(first.urgent)).pulse(first) }
                            Text(first.value).font(.system(size: 26, weight: .semibold))
                        }
                        .foregroundStyle(first.tone == .warn ? Tone.alarmText(first.urgent) : first.tone == .dim ? Tone.quiet : Tone.ink)
                        Text(first.trouble.map { "\(first.label) · \($0.word)" } ?? first.label).font(.system(size: 11)).foregroundStyle(first.tone == .warn ? Tone.alarmText(first.urgent) : Tone.quiet)
                        if first.item != .cpu, let t = first.trouble { Text(t.advice).font(.system(size: 11)).foregroundStyle(Tone.ink).multilineTextAlignment(.center).frame(width: 150) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                }
            }
            if rows.count > 1 { Tone.line.frame(height: 1); line(Array(rows.dropFirst())) }
        }
        .fixedSize()
    }

    // MARK: One bar

    /// Claude's week and nothing else while all is well. Under the pointer: the other numbers above it, on the same bar.
    @ViewBuilder private var one: some View {
        if let main = rows.first {
            let rest = Array(rows.dropFirst())
            VStack(spacing: 0) {
                if wide {
                    if !rest.isEmpty {
                        HStack(spacing: 12) { ForEach(rest) { r in button(r) { HStack(spacing: 4) { name(r); number(r) }.frame(minHeight: 24) } } }.padding(.horizontal, 10).padding(.top, 2)
                    }
                    button(main) {
                        VStack(spacing: 1) {
                            HStack(spacing: 5) {
                                name(main); Spacer(minLength: 12); number(main)
                            }
                            if main.share != nil { Meter(row: main) }
                        }
                        .padding(.horizontal, 10).padding(.top, rest.isEmpty ? 5 : 1).padding(.bottom, 6)
                    }
                } else {
                    button(main) {
                        VStack(spacing: 1) {
                            HStack(spacing: 5) { name(main); Spacer(minLength: 8); number(main) }
                            if main.share != nil { Meter(row: main) }
                        }
                        .padding(.horizontal, 10).padding(.top, 5).padding(.bottom, 6)
                    }
                    ForEach(rest) { r in
                        Tone.line.frame(height: 1)
                        button(r) {
                            HStack(spacing: 5) {
                                name(r)
                                Spacer(minLength: 8)
                                Text(r.value).fontWeight(.semibold)
                            }
                            .padding(.horizontal, 10).frame(minHeight: 24)
                        }
                    }
                }
            }
            .lineLimit(1).frame(minWidth: wide ? 216 : 132).fixedSize()
        }
    }

    private func tint(_ r: InfoRow) -> Color { r.tone == .warn ? Tone.alarmText(r.urgent) : Tone.quiet }
    /// Its name, with a "!" when something is wrong: the colour alone does not say it.
    private func name(_ r: InfoRow) -> some View {
        HStack(spacing: 3) {
            Text(r.label).foregroundStyle(Tone.quiet)
            if r.tone == .warn { Text("!").fontWeight(.heavy).foregroundStyle(tint(r)).pulse(r) }
        }
    }
    /// Used now. Where it is heading is on the bar, and in words for VoiceOver only.
    private func number(_ r: InfoRow) -> some View {
        Text(r.short ?? r.value).font(.system(size: 13, weight: .semibold, design: BuddyTheme.now.mono ? .monospaced : .default)).foregroundStyle(r.tone == .dim ? Tone.quiet : Tone.ink)
    }
}

/// A level. On the Claude week: used in full colour, where it is heading in a middle one, the rest pale, and a thin red
/// line for today, a little taller, with a gap on both sides. On whole points, so it is sharp on a plain screen too.
private struct Meter: View {
    var row: InfoRow
    /// The processor in the table: its bar takes the colour of its level though the row is not in trouble.
    var levelled = false
    var body: some View {
        let fill = row.tone == .warn || levelled && row.level != .normal ? Tone.alarm(row.urgent) : Tone.meter, today = Tone.today, empty = Tone.ink.opacity(0.15), dim = row.tone == .dim
        Canvas { c, size in
            let w = size.width, y: CGFloat = 2, tall: CGFloat = 5
            func part(_ share: Double) -> Path { Path(roundedRect: CGRect(x: 0, y: y, width: min(w, max(tall, (w * share).rounded())), height: tall), cornerRadius: tall / 2) }
            var bar = c
            if let m = row.mark {
                let x = min(max((w * m).rounded(.down), 0), w - 1)
                c.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(today))
                var sides = Path(CGRect(x: 0, y: 0, width: max(x - 1, 0), height: size.height))
                sides.addRect(CGRect(x: x + 2, y: 0, width: max(w - x - 2, 0), height: size.height))
                bar.clip(to: sides)
            }
            bar.fill(part(1), with: .color(empty))
            if let a = row.ahead { bar.fill(part(a), with: .color(fill.opacity(0.45))) }
            if let s = row.share, s > 0 { bar.fill(part(s), with: .color(fill)) }
        }
        .frame(height: 9).opacity(dim ? 0.5 : 1).accessibilityHidden(true)
    }
}

/// The processor's last readings as a thin line, newest at the right, on a scale that is always 0 to 100%: a quiet Mac is a
/// quiet line. Past the person's limits it is amber or red, and that is all. Nothing here moves by itself: it is drawn again
/// only when a new reading comes in. Without readings there is only the ground line.
private struct CPUBeat: View {
    var row: InfoRow
    var body: some View {
        let ink = row.level == .normal ? Tone.machine : Tone.alarm(row.level == .hot), ground = Tone.ink.opacity(0.15)
        Canvas { c, size in
            c.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(ground))
            let step: CGFloat = 4, line: CGFloat = 1.5, v = row.beat.suffix(Int(size.width / step) + 1)
            guard v.count > 1 else { return }
            var p = Path(), x = size.width - step * CGFloat(v.count - 1)
            for (i, s) in v.enumerated() {
                // The lower edge of a level stretch lies on a whole point, so it is sharp on a plain screen too.
                let base = size.height - 1, at = CGPoint(x: x, y: (base - (base - line) * min(max(s, 0), 1)).rounded() - line / 2)
                if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
                x += step
            }
            c.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: line, lineCap: .butt, lineJoin: .round))
        }
        .frame(height: 16).opacity(row.tone == .dim ? 0.5 : 1).accessibilityHidden(true)
    }
}

/// How full something of this Mac is: twelve separate blocks, so that it never looks like Claude's bar. All on whole points:
/// the table is 154 or 226 points wide inside, which is twelve blocks and the gaps of 2 between them.
private struct Blocks: View {
    var row: InfoRow
    var body: some View {
        let ink = row.level == .normal ? Tone.machine : Tone.alarm(row.level == .hot), empty = Tone.ink.opacity(0.15), count = 12, lit = litBlocks(row.share ?? 0, of: count)
        Canvas { c, size in
            let gap: CGFloat = 2, pitch = ((size.width + gap) / CGFloat(count)).rounded(.down)
            for i in 0..<count {
                c.fill(Path(roundedRect: CGRect(x: CGFloat(i) * pitch, y: 2, width: pitch - gap, height: 5), cornerRadius: 1), with: .color(i < lit ? ink : empty))
            }
        }
        .frame(height: 9).opacity(row.tone == .dim ? 0.5 : 1).accessibilityHidden(true)
    }
}

/// The same level standing up: six blocks filled from the bottom, 18 wide and 34 high, on whole points.
private struct Column: View {
    var row: InfoRow
    var body: some View {
        let ink = row.level == .normal ? Tone.machine : Tone.alarm(row.level == .hot), empty = Tone.ink.opacity(0.15), lit = litBlocks(row.share ?? 0, of: 6)
        Canvas { c, size in
            for i in 0..<6 {
                c.fill(Path(roundedRect: CGRect(x: 0, y: size.height - 4 - CGFloat(i) * 6, width: size.width, height: 4), cornerRadius: 1), with: .color(i < lit ? ink : empty))
            }
        }
        .frame(width: 18, height: 34).opacity(row.tone == .dim ? 0.5 : 1).accessibilityHidden(true)
    }
}

/// A row in trouble breathes so the eye finds it: slow and soft when it is only high, quicker and deeper when it is
/// urgent, three times and then it rests. Rows that are fine stay still, and so does everything under Reduce Motion.
private struct Pulse<Content: View>: View {
    var row: InfoRow, content: Content
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if row.tone != .warn || still {
            content
        } else {
            let low = row.urgent ? 0.3 : 0.55, half = row.urgent ? 0.5 : 1.2
            // `content` keeps its place in the layout, unseen; the copy on top of it is the one that breathes.
            content.hidden().overlay { Breathing(content: content, low: low, half: half).accessibilityHidden(true) }
        }
    }
}

private extension View {
    func pulse(_ row: InfoRow) -> some View { Pulse(row: row, content: self) }
}

/// Fades its content in and out with Core Animation, which runs in the window server. A SwiftUI animation lays the whole
/// strip out again for every frame, which kept the app at several percent of a CPU core.
/// It also caught the row's place: a row that appeared slid in from the top edge instead of standing where it belongs.
private struct Breathing<Content: View>: NSViewRepresentable {
    var content: Content, low: Double, half: Double

    final class Host: NSView {
        private let inner: NSHostingView<Content>
        private var pace: (low: Double, half: Double)?
        init(_ content: Content) {
            inner = NSHostingView(rootView: content)
            super.init(frame: .zero)
            wantsLayer = true
            inner.sizingOptions = []   // it is given its size by the overlay
            inner.autoresizingMask = [.width, .height]
            addSubview(inner)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the row's button
        func show(_ content: Content, low: Double, half: Double) {
            inner.rootView = content
            guard pace?.low != low || pace?.half != half else { return }   // new numbers do not restart the breath
            pace = (low, half); breathe()
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); breathe() }
        private func breathe() {
            guard window != nil, let pace, let layer else { return }
            let a = CABasicAnimation(keyPath: "opacity"), whole = pace.half * 2
            a.fromValue = 1; a.toValue = pace.low; a.duration = pace.half
            a.autoreverses = true; a.repeatCount = 3
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.beginTime = (CACurrentMediaTime() / whole).rounded(.down) * whole   // every part of a row in step
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            layer.add(a, forKey: "breathe")
        }
    }

    func makeNSView(context: Context) -> Host { Host(content) }
    func updateNSView(_ v: Host, context: Context) { v.show(content, low: low, half: half) }
}

extension InfoItem {
    var hint: String {
        switch self {
        case .clock: L("Open Calendar", "Mở Lịch")
        case .cpu, .ram, .battery, .network, .disk: L("Open the System tab", "Mở tab Hệ thống")
        case .quota: L("Open Claude quota", "Mở hạn mức Claude")
        case .sessions: L("Open Claude sessions", "Mở trang Phiên Claude")
        case .weather: L("Weather, news and what you follow", "Xem thời tiết, tin, theo dõi")
        }
    }
}

// MARK: What the buddy says by itself

/// The words and the two buttons. In the bubble, and at the top of the chat when that is open.
struct NoticeView: View {
    var notice: BuddyNotice, act: () -> Void, close: () -> Void
    /// One of `notice.choices` was picked, by its place in the list.
    var pick: (Int) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                Text(notice.title).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                Spacer(minLength: 0)
                IconButton("xmark", L("Dismiss", "Bỏ qua"), action: close)
            }
            if !notice.detail.isEmpty { Text(notice.detail).font(.system(size: 13)).foregroundStyle(Tone.quiet).lineLimit(4).fixedSize(horizontal: false, vertical: true).padding(.trailing, 8) }
            if notice.place != .none || !notice.choices.isEmpty {
                // Several choices wrap onto as many lines as they need; each stays one tap.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { buttons }
                    VStack(alignment: .leading, spacing: 6) { buttons }
                }
            }
        }
        .foregroundStyle(Tone.ink)
    }

    @ViewBuilder private var buttons: some View {
        if notice.place != .none { Choice(notice.button, main: true, action: act) }
        ForEach(Array(notice.choices.enumerated()), id: \.offset) { i, c in Choice(c, main: notice.place == .none && i == 0, action: { pick(i) }) }
    }
}

/// A small sign beside the buddy: what kind of thing you just copied, and one click to open it. No words of its own
/// beyond that, no face pulled, gone in a few seconds.
struct Badge: View {
    var text: String, icon: String
    var act: () -> Void, hover: (Bool) -> Void
    var body: some View {
        Button(action: act) {
            Label(text, systemImage: icon).font(.system(size: 12, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 10).frame(minHeight: 26)
                .background(Tone.solid, in: Capsule()).overlay(Capsule().stroke(Tone.line, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).foregroundStyle(Tone.ink).fixedSize()
        .environment(\.colorScheme, BuddyTheme.now.scheme)
        .onHover(perform: hover)
        .accessibilityLabel(text)
    }
}

/// Messages waiting on the buddy's shoulder: the number unread, orange while a Mac asks to write.
struct MailDot: View {
    var count: Int, waiting: Bool
    var act: () -> Void
    var body: some View {
        let words = waiting ? L("A Mac asks to message you", "Có máy xin nhắn tin với bạn") : L("\(count) unread messages", "\(count) tin nhắn chưa đọc")
        Button(action: act) {
            Text(count > 99 ? "99+" : "\(count)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Tone.onFill)
                .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                .background(waiting ? Tone.warn : Tone.fill, in: Capsule())
                .overlay(Capsule().stroke(Tone.solid, lineWidth: 2))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .environment(\.colorScheme, BuddyTheme.now.scheme)
        .help(words + L(" — click to open", " — bấm để mở"))
        .accessibilityLabel(words)
    }
}

struct Bubble: View {
    static let width: CGFloat = 272, tailHeight: CGFloat = 9
    var notice: BuddyNotice
    /// From the left edge to the tip of the tail. nil: the bubble stands beside the buddy and needs none.
    var tail: CGFloat?
    var act: () -> Void, close: () -> Void, hover: (Bool) -> Void
    var pick: (Int) -> Void = { _ in }

    var body: some View {
        NoticeView(notice: notice, act: act, close: close, pick: pick)
            .padding(.leading, 12).padding(.trailing, 6).padding(.top, 6).padding(.bottom, 12)
            .frame(width: Self.width, alignment: .leading)
            .padding(.bottom, Self.tailHeight)
            .background { Shape(tail: tail, corner: BuddyTheme.now.inner).fill(Tone.solid); Shape(tail: tail, corner: BuddyTheme.now.inner).stroke(Tone.line, lineWidth: 1) }
            .environment(\.colorScheme, BuddyTheme.now.scheme)
            .onHover(perform: hover)
            .accessibilityElement(children: .contain).accessibilityLabel(L("Buddy says", "Bạn nhỏ nhắn"))
    }

    /// One outline for the box and its tail, so the border runs around both.
    private struct Shape: SwiftUI.Shape {
        var tail: CGFloat?, corner: CGFloat
        func path(in r: CGRect) -> Path {
            let box = CGRect(x: r.minX + 0.5, y: r.minY + 0.5, width: r.width - 1, height: r.height - Bubble.tailHeight - 1)
            let body = Path(roundedRect: box, cornerRadius: corner, style: .continuous)
            guard let tail else { return body }
            var t = Path()
            t.move(to: CGPoint(x: tail - 8, y: box.maxY - 1)); t.addLine(to: CGPoint(x: tail, y: r.maxY - 1)); t.addLine(to: CGPoint(x: tail + 8, y: box.maxY - 1)); t.closeSubpath()
            return body.union(t)
        }
    }
}

/// What is left of the focus time, drawn as a soft fill behind the countdown that drains from right to left.
private struct FocusDrain: View {
    var from: Date, until: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let total = max(until.timeIntervalSince(from), 1), left = min(max(until.timeIntervalSince(t.date) / total, 0), 1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Tone.accent.opacity(0.16).frame(width: g.size.width * left)
                    Tone.accent.frame(width: g.size.width * left, height: 2).frame(maxHeight: .infinity, alignment: .bottom)
                }
                .animation(.linear(duration: 1), value: left)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Keeping quiet: as set under How lively, or for a while.
enum Hush: Equatable { case always, until(Date, from: Date) }
