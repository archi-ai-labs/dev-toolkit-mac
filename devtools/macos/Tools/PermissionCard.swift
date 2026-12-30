import AppKit
import SwiftUI

// The one card shown where a shortcut or a button needs a permission macOS has not given yet: what it is for, what to
// press, and what works without it. Every feature uses it (`PermissionCard.need`); what it says is in PermissionAsk.swift.

@MainActor final class PermissionCard: ObservableObject {
    static let shared = PermissionCard()

    enum Outcome {
        /// Allowed already; allowed just now, on the card; not now.
        case had, granted, without
        var ok: Bool { self != .without }
    }

    enum Face: Equatable { case card, quiet }
    @Published fileprivate(set) var flow = PermFlow(.paste) { _ in .on }
    @Published fileprivate(set) var face = Face.card
    @Published fileprivate(set) var hasInstead = false
    /// macOS 27.3: the steps in System Settings, and the one shown. Empty where macOS has a question or a switch.
    @Published fileprivate(set) var steps: [PermStep] = []
    @Published fileprivate(set) var step = 0
    private var offered = Date.distantPast

    /// The panel is in the way of System Settings: it closes while macOS is asked.
    var onWait: () -> Void = {}

    private var window: CardWindow?
    private var done: ((Outcome) -> Void)?, instead: (() -> Void)?
    private var poll: Timer?, close: Task<Void, Never>?
    private var recent: (use: PermUse, at: Date)?

    // MARK: Asking

    /// `use` was pressed. `done` runs once: at once when nothing is missing, else when the card is answered.
    /// `instead`: the other way to the same result, on the card's second button.
    func need(_ use: PermUse, instead: (() -> Void)? = nil, done: @escaping (Outcome) -> Void) {
        switch PermAsk.answer(use, Permissions.state, later: Self.later) {
        case .go: done(.had)
        case .quiet:
            done(.without)
            if let instead { instead() } else if use != .notices { hint(use) }   // the Notifications page has its own line
        case .card:
            // The answer to "not now" may lead straight to the same question for the next permission.
            if let r = recent, r.use == use, Date().timeIntervalSince(r.at) < 0.5 { return done(.without) }
            settle(.without)
            self.done = done; self.instead = instead; hasInstead = instead != nil && use.instead != nil
            flow = PermFlow(use, Permissions.how); face = .card
            UsageLog.shared.log("permission.card", ["use": use.rawValue])
            present(keys: !use.extra)
        }
    }

    /// For what asks macOS one permission at a time (the microphone, then speech recognition): the card asks for all of
    /// the feature's at once, and the later questions find them allowed.
    func allowing(_ use: PermUse) -> (PermKind, @escaping @MainActor (Bool) -> Void) -> Void {
        { [weak self] kind, answer in
            guard let self, !Permissions.granted(kind) else { return answer(true) }
            self.need(use) { _ in answer(Permissions.granted(kind)) }
        }
    }

    /// Asked for on purpose, by a switch in the settings: an earlier "not now" no longer counts.
    func want(_ use: PermUse, done: @escaping (Outcome) -> Void = { _ in }) { Self.later.remove(use); need(use, done: done) }

    /// "Grant…" in the settings. Where the way through System Settings has several steps, the card shows them.
    func grant(_ kind: PermKind, done: @escaping () -> Void = {}) {
        guard kind == .accessibility, AxPane.current == .override else { return Permissions.request(kind, done: done) }
        need(.hands) { _ in done() }
    }

    /// Something was put on the clipboard, and could not be pasted for the person who asked for that.
    func couldNotPaste(_ use: PermUse = .paste) { need(use) { _ in } }

    /// The card is up, or was a moment ago: it says "allowed" itself, so nothing else opens to say so.
    var saysSo: Bool { window?.isVisible == true && face == .card }

    // MARK: "Not now"

    private static let laterKey = "permissions.later"
    private static var later: Set<PermUse> {
        get { Set((UserDefaults.standard.stringArray(forKey: laterKey) ?? []).compactMap(PermUse.init)) }
        set { UserDefaults.standard.set(newValue.map(\.rawValue).sorted(), forKey: laterKey) }
    }

    // MARK: The buttons

    func allow() {
        if face == .quiet {   // the small sign's button: the whole card
            Self.later.remove(flow.use)
            face = .card
            present(keys: false)
            return
        }
        if let row = flow.press() { ask(row) }
    }

    private func ask(_ row: PermFlow.Row) {
        steps = row.kind == .accessibility ? PermStep.list(.current, row.how) : []; step = 0; offered = Date()
        onWait()
        present(keys: false, aside: true)
        startReading()
        let kind = row.kind
        let answered: () -> Void = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.window?.isVisible == true, self.face == .card else { return }
                let more = self.flow.answered(kind, Permissions.how)
                self.after(more)
            }
        }
        row.how == .stale && steps.isEmpty ? Permissions.startOver(done: answered) : Permissions.request(kind, done: answered)
    }

    private func after(_ more: PermFlow.Row?) {
        if let more { return ask(more) }
        if flow.stage == .ready { return finished() }
        if flow.stage == .ask { stopReading(); present(keys: false) }
        else { window?.fit() }
    }

    func turn(_ by: Int) {
        step = min(max(step + by, 0), steps.count - 1)
        window?.fit()
        if steps.indices.contains(step) { say(steps[step].title(.mac) + ". " + steps[step].text(.mac)) }
    }

    /// Dev Buddy is not under +: macOS lists it for some minutes only.
    func offerAgain() { offered = Date(); Permissions.offerUnderPlus(); Permissions.openSettings(.accessibility) }

    /// The switch looks on in System Settings and does nothing: clear the old line and ask afresh.
    func startOver() { Permissions.startOver {} }

    func useInstead() {
        let other = instead, use = flow.use
        if use.extra { Self.later.insert(use) }
        hide()
        settle(.without)
        other?()
    }

    func notNow() {
        let use = flow.use
        // Only from the question itself: closing the card while macOS is being asked is no "not now".
        if face == .card, flow.stage == .ask, use.extra { Self.later.insert(use) }
        recent = (use, Date())
        hide()
        settle(.without)
    }

    private func finished() {
        stopReading()
        Self.later.remove(flow.use)
        Permissions.noteGrant()
        settle(.granted)
        present(keys: false, aside: true)
        say(L("Allowed.", "Đã cho phép.") + " " + flow.use.ready(key))
        close(after: 6)
    }

    private func settle(_ o: Outcome) { let d = done; done = nil; instead = nil; d?(o) }

    // MARK: Reading macOS

    private func startReading() {
        guard poll == nil else { return }
        poll = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.window?.isVisible == true else { self?.stopReading(); return }
                if self.flow.rows.contains(where: { $0.kind == .notifications }) { Permissions.refresh() }
                if !self.steps.isEmpty, Date().timeIntervalSince(self.offered) > 240 { self.offered = Date(); Permissions.offerUnderPlus() }
                self.after(self.flow.read(Permissions.how))
            }
        }
    }
    private func stopReading() { poll?.invalidate(); poll = nil }

    // MARK: Showing

    /// The feature's shortcut as the person set it; empty when it is switched off.
    var key: String {
        switch flow.use {
        case .paste, .vaultPaste: HotkeyPrefs.binding(HotkeyPrefs.clip).label
        case .translate: HotkeyPrefs.isOn(HotkeyPrefs.translate) ? HotkeyPrefs.binding(HotkeyPrefs.translate).label : ""
        case .speak: HotkeyPrefs.isOn(HotkeyPrefs.speak) ? HotkeyPrefs.binding(HotkeyPrefs.speak).label : ""
        case .voice: "⌃⌥V"
        default: ""
        }
    }

    /// Copied, but not pasted, for someone who said "not now": a line that goes away by itself.
    private func hint(_ use: PermUse) {
        settle(.without)
        flow = PermFlow(use, Permissions.how); face = .quiet; hasInstead = false
        present(keys: false)
        close(after: 3)
    }

    private func close(after seconds: Double) {
        close?.cancel()
        close = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            // Not from under the pointer.
            if let w = self.window, w.isVisible, w.frame.contains(NSEvent.mouseLocation) { return self.close(after: 2) }
            self.hide()
        }
    }

    private func hide() { stopReading(); close?.cancel(); close = nil; window?.orderOut(nil) }

    /// `keys`: the card takes the keyboard (Return allows, Escape is "not now"). Never when the person is about to paste.
    /// `aside`: in the corner, clear of System Settings and macOS's question.
    private func present(keys: Bool, aside: Bool = false) {
        close?.cancel(); close = nil
        let shown = window?.isVisible == true
        let w = window ?? CardWindow()
        window = w
        w.look = Self.look; w.keys = keys
        w.show(PermissionCardView(card: self, look: w.look))
        w.place(low: !keys || aside, aside: aside, glide: shown)
        if keys { w.makeKeyAndOrderFront(nil) } else if !shown { w.orderFrontRegardless() }
        if !shown || flow.stage == .ask { say([flow.use.title, flow.use.why, flow.use.still].joined(separator: " ")) }
    }

    static var look: FormLook {
        FormLook(.of(theme: FormSheet.theme()), dark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }

    private func say(_ s: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Pictures only: the card as it looks at `flow`, drawn without a window on the screen.
    static func picture(_ flow: PermFlow, quiet: Bool = false, instead: Bool = false, steps: [PermStep] = [], step: Int = 0, look: FormLook) -> NSView {
        let c = PermissionCard()
        c.steps = steps; c.step = step
        c.flow = flow; c.face = quiet ? .quiet : .card; c.hasInstead = instead
        return CardHost(rootView: PermissionCardView(card: c, look: look))
    }
}

/// Above the app's own windows, takes a click without making Dev Buddy the active app.
private final class CardWindow: NSPanel, PopupWindow {
    var look: FormLook = PermissionCard.look
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true
        level = .modalPanel; hidesOnDeactivate = false; isMovableByWindowBackground = true; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
    /// Beside something the person is about to paste into, the keyboard stays there until they click the card.
    var keys = false
    override var canBecomeKey: Bool { keys }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .leftMouseDown, !keys { keys = true; makeKey() }
        super.sendEvent(e)
    }
    override func cancelOperation(_ sender: Any?) { PermissionCard.shared.notNow() }

    func show(_ v: PermissionCardView) {
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        let host = CardHost(rootView: v)
        contentView = host
        setContentSize(host.fittingSize)
    }
    /// The card's words changed length: it grows upward from where it stands.
    func fit() {
        guard let host = contentView else { return }
        let o = frame.origin
        setContentSize(host.fittingSize); setFrameOrigin(o)
        invalidateShadow()
    }

    func place(low: Bool, aside: Bool, glide: Bool) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = (glide ? self.screen ?? screen : screen)?.visibleFrame else { return }
        let s = frame.size
        let to = aside ? NSPoint(x: area.maxX - s.width - 16, y: area.minY + 16)
            : NSPoint(x: area.midX - s.width / 2, y: low ? area.minY + area.height * 0.12 : area.midY - s.height / 2)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if glide, !still {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.25; c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().setFrameOrigin(NSPoint(x: to.x.rounded(), y: to.y.rounded()))
            }
        } else { setFrameOrigin(NSPoint(x: to.x.rounded(), y: to.y.rounded())) }
        invalidateShadow()
    }
}

private final class CardHost: NSHostingView<PermissionCardView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PermissionCardView: View {
    @ObservedObject var card: PermissionCard
    let look: FormLook

    private var use: PermUse { card.flow.use }
    private var ink: Color { Color(nsColor: look.ink) }
    private var quiet: Color { Color(nsColor: look.quiet) }
    private var accent: Color { Color(nsColor: look.accent) }
    private var line: Color { Color(nsColor: FormLook.mix(look.quiet, into: look.ground, 0.28)) }
    private func font(_ size: CGFloat, _ w: NSFont.Weight = .regular) -> Font { Font(look.font(size, w) as CTFont) }

    var body: some View {
        Group { if card.face == .quiet { sign } else { full } }
            .foregroundStyle(ink)
            .background(Color(nsColor: look.ground), in: RoundedRectangle(cornerRadius: look.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: look.corner, style: .continuous).strokeBorder(line))
            .fixedSize()
    }

    // MARK: The small sign after "not now"

    private var sign: some View {
        HStack(spacing: 12) {
            Text(use.still).font(font(13))
            Button(L("Paste for me…", "Dán hộ tôi…")) { card.allow() }.buttonStyle(CardButton(look: look, main: false))
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
    }

    // MARK: The card

    private var full: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: card.flow.stage == .ready ? "checkmark.circle.fill" : use.icon)
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(card.flow.stage == .ready ? Color(nsColor: ok) : accent).accessibilityHidden(true)
                Text(heading).font(font(15, .semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button { card.notNow() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(quiet).help(L("Close", "Đóng")).accessibilityLabel(L("Close", "Đóng"))
            }
            if let guide { Text(L("Step \(card.step + 1) of \(card.steps.count)", "Bước \(card.step + 1) trên \(card.steps.count)")).font(font(12, .medium)).foregroundStyle(quiet).padding(.top, 6).id(guide) }
            Text(words).font(font(13)).foregroundStyle(quiet).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if card.flow.stage != .ready {
                rows.padding(.top, 14)
                if card.flow.stage == .ask {
                    if warns {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Image(systemName: "exclamationmark.triangle").font(.system(size: 12, weight: .medium)).accessibilityHidden(true)
                            Text(L("macOS shows a red warning here: the permission covers the whole Mac.", "Ở bước này macOS hiện cảnh báo đỏ: quyền này bao trùm cả máy."))
                                .font(font(13)).fixedSize(horizontal: false, vertical: true)
                        }.padding(.top, 14)
                    }
                    Text(use.still).font(font(13)).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                    buttons.padding(.top, 16)
                } else if let guide {
                    HStack(spacing: 8) {
                        if guide == .add { Button(L("I don’t see Dev Buddy", "Không thấy Dev Buddy")) { card.offerAgain() }.buttonStyle(CardLink(look: look)) }
                        Spacer(minLength: 0)
                        if card.step > 0 { Button(L("Back", "Quay lại")) { card.turn(-1) }.buttonStyle(CardButton(look: look, main: false)) }
                        if card.step < card.steps.count - 1 { Button(L("Next", "Tiếp")) { card.turn(1) }.buttonStyle(CardButton(look: look, main: true)) }
                    }.padding(.top, 14)
                } else if stuck {
                    Button(L("It is on already, but nothing happens", "Đã bật rồi mà chưa được")) { card.startOver() }
                        .buttonStyle(CardLink(look: look)).padding(.top, 10)
                }
            }
        }
        .padding(18)
        .frame(width: 392, alignment: .leading)
    }

    /// The green of "done", from the theme's own pages.
    private var ok: NSColor { FormLook.colour(look.dark ? "#5CC487" : "#237040") }
    private var waiting: PermFlow.Row? { if case .waiting(let k) = card.flow.stage { card.flow.rows.first { $0.kind == k } } else { nil } }
    /// The step in System Settings, when there are steps.
    private var guide: PermStep? { waiting?.kind == .accessibility && card.steps.indices.contains(card.step) ? card.steps[card.step] : nil }
    private var warns: Bool { AxPane.current == .override && card.flow.rows.contains { $0.kind == .accessibility && $0.how != .on } }
    private var stuck: Bool { waiting?.kind == .accessibility }

    private var heading: String {
        if let guide { return guide.title(.mac) }
        return switch card.flow.stage {
        case .ask: use.title
        case .ready: L("Allowed", "Đã cho phép")
        case .waiting(let k): k == .accessibility || k == .screen || waiting?.how == .settings
            ? L("Turn on “Dev Buddy”", "Bật “Dev Buddy”") : L("Answer macOS’s question", "Trả lời câu hỏi của macOS")
        }
    }

    private var words: String {
        if let guide { return guide.text(.mac) }
        switch card.flow.stage {
        case .ready: return use.ready(card.key)
        case .waiting(let k):
            if k == .screen { return L("In the System Settings window that opened. macOS may then ask to reopen Dev Buddy: that is normal.", "Trong cửa sổ Cài đặt hệ thống vừa mở. Sau đó macOS có thể đòi mở lại Dev Buddy, cứ đồng ý.") }
            if k == .accessibility || waiting?.how == .settings { return L("In the System Settings window that opened. This card notices by itself.", "Trong cửa sổ Cài đặt hệ thống vừa mở. Bật xong, thẻ này tự biết.") }
            return L("Choose Allow in the box that opened.", "Chọn Cho phép trong hộp vừa hiện.")
        case .ask:
            switch card.flow.next?.how {
            case .stale: return L("You allowed it before, but this is a newer Dev Buddy and macOS wants to hear it again.", "Trước đây bạn đã cho phép, nhưng Dev Buddy đã đổi bản nên macOS cần bạn đồng ý lại.")
            case .few: return L("You allowed Dev Buddy in a few apps only. That does not let it press ⌘V and ⌘C.", "Bạn mới cho phép Dev Buddy ở vài app. Như vậy nó chưa bấm hộ ⌘V và ⌘C được.")
            default: return use.why
            }
        }
    }

    /// Each permission as its line in System Settings, with the switch as it is there now.
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(card.flow.rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(line).frame(height: 1).padding(.leading, 12) }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(adds(r) ? PaneWords.mac.pane : r.kind.name).font(font(13, .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(note(r)).font(font(12)).foregroundStyle(quiet)
                    }
                    Spacer(minLength: 8)
                    if !adds(r) || r.how == .on { PermSwitch(on: r.how == .on, pulse: waiting?.kind == r.kind, accent: Color(nsColor: ok), off: line, edge: quiet) }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
        }
        .background(Color(nsColor: look.field), in: RoundedRectangle(cornerRadius: min(look.corner, 10)))
        .overlay(RoundedRectangle(cornerRadius: min(look.corner, 10)).strokeBorder(line))
    }

    /// No switch there to draw: the app is added to a list.
    private func adds(_ r: PermFlow.Row) -> Bool { r.kind == .accessibility && AxPane.current == .override }

    private func note(_ r: PermFlow.Row) -> String {
        switch r.how {
        case .settings where adds(r): L("Not allowed yet", "Chưa cho phép")
        case .few: L("A few apps only", "Mới cho phép vài app")
        case .on: L("Allowed", "Đã cho phép")
        case .ask: L("Not allowed yet", "Chưa cho phép")
        case .settings: L("Off in System Settings", "Đang tắt trong Cài đặt hệ thống")
        case .stale: L("Was for an earlier version", "Đang áp dụng cho bản cũ")
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if card.hasInstead, let other = use.instead {
                Button(other) { card.useInstead() }.buttonStyle(CardButton(look: look, main: false))
            } else {
                Button(L("Not now", "Để sau")) { card.notNow() }.buttonStyle(CardButton(look: look, main: false))
            }
            Button(card.flow.next?.how == .settings ? L("Open System Settings…", "Mở Cài đặt hệ thống…") : L("Allow…", "Cho phép…")) { card.allow() }
                .buttonStyle(CardButton(look: look, main: true)).keyboardShortcut(.defaultAction)
        }
    }
}

/// A switch as macOS draws it; the one to turn on beats softly, or has a ring when motion is reduced.
private struct PermSwitch: View {
    let on: Bool, pulse: Bool, accent: Color, off: Color, edge: Color
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var big = false
    var body: some View {
        Capsule().fill(on ? accent : off).frame(width: 32, height: 19)
            .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).padding(2) }
            .overlay { if !on { Capsule().strokeBorder(edge.opacity(0.55)) } }
            .overlay { if pulse && !on { Capsule().strokeBorder(accent, lineWidth: 2).padding(-4).opacity(still ? 1 : big ? 0 : 1).scaleEffect(still ? 1 : big ? 1.18 : 1) } }
            .animation(still ? nil : .easeOut(duration: 0.2), value: on)
            .onAppear { if pulse, !still { withAnimation(.easeOut(duration: 1.1).repeatCount(4, autoreverses: false)) { big = true } } }
            .accessibilityHidden(true)
    }
}

private struct CardButton: ButtonStyle {
    let look: FormLook, main: Bool
    func makeBody(configuration c: Configuration) -> some View {
        let r = RoundedRectangle(cornerRadius: min(look.corner, 8))
        c.label.font(Font(look.font(13, .medium) as CTFont)).lineLimit(1).fixedSize().padding(.horizontal, 13).frame(minHeight: 30)
            .foregroundStyle(Color(nsColor: main ? look.onAccent : look.ink))
            .background(Color(nsColor: main ? look.accent : look.field), in: r)
            .overlay(r.strokeBorder(Color(nsColor: main ? look.accent : look.edge)))
            .opacity(c.isPressed ? 0.8 : 1).contentShape(r)
    }
}

private struct CardLink: ButtonStyle {
    let look: FormLook
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(Font(look.font(13) as CTFont)).underline().foregroundStyle(Color(nsColor: look.accent))
            .frame(minHeight: 24).opacity(c.isPressed ? 0.7 : 1).contentShape(Rectangle())
    }
}
