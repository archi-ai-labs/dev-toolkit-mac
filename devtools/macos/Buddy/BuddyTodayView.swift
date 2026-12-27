import AppKit
import Combine
import SwiftUI

/// Today as the card shows it, live: it follows the habits, the reminders and the clock.
@MainActor final class BuddyToday: ObservableObject {
    static let shared = BuddyToday()
    @Published private(set) var list = TodayList()
    /// The card is wanted beside the chat. The person's choice is kept.
    @Published var open = !UserDefaults.standard.bool(forKey: "buddy.todayHidden") { didSet { UserDefaults.standard.set(!open, forKey: "buddy.todayHidden") } }
    /// On the screen now: the chat then does not repeat what is next.
    @Published fileprivate(set) var showing = false
    @Published var unfolded = false

    /// The reminders still to come, taking one off, putting one back. Set by the controller.
    var reminders: () -> [BuddyReminder] = { [] }
    var forget: (String) -> Void = { _ in }, restore: (BuddyReminder) -> Bool = { _ in false }
    private var watch: AnyCancellable?

    private var kept: TodayList.Kept {
        get { UserDefaults.standard.data(forKey: "buddy.today").flatMap { try? JSONDecoder().decode(TodayList.Kept.self, from: $0) } ?? .init() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue.today(Date())), forKey: "buddy.today") }
    }

    private init() { watch = BuddyPlan.shared.$plan.sink { [weak self] p in MainActor.assumeIsolated { self?.read(p) } } }

    func refresh() { read(BuddyPlan.shared.plan) }
    private func read(_ p: HabitPlan?) {
        let l = TodayList(plan: p, reminders: reminders(), kept: kept, now: Date())
        if l != list { list = l }
        if l.done.isEmpty, unfolded { unfolded = false }
    }

    /// Reminders the buddy has just said: they stay until ticked.
    func said(_ items: [BuddyReminder]) { kept.fired += items; refresh() }

    func tick(_ i: TodayList.Item) {
        switch i.from {
        case .habit(let r): BuddyPlan.shared.mark(r)
        case .reminder(let r): kept.tick(r); forget(r.id)
        }
        refresh()
    }
    func untick(_ i: TodayList.Item) {
        switch i.from {
        case .habit(let r): BuddyPlan.shared.mark(r)
        case .reminder(let r):
            // Taken back first: a full list says no, and the tick then stays.
            if r.at > Date().timeIntervalSince1970, !restore(r) { return }
            _ = kept.untick(r, now: Date())
        }
        refresh()
    }
}

/// The small card that floats beside the chat: how many are left, each with its time, a circle to press.
struct TodayCard: View {
    static let width: CGFloat = 220
    @ObservedObject var today = BuddyToday.shared
    @ObservedObject var day = BuddyPlan.shared
    @ObservedObject var brief: BriefModel
    var tall: (CGFloat) -> Void = { _ in }
    @State private var rows: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if !today.list.left.isEmpty || today.unfolded {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(today.list.left) { i in TodayRow(item: i, first: i.id == today.list.left.first?.id) { today.tick(i) } }
                        if today.unfolded { ForEach(today.list.done) { i in TodayRow(item: i, done: true) { today.untick(i) } } }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rows = $0 }
                }
                .scrollIndicators(rows > 316 ? .visible : .never).frame(height: min(rows, 316))
            }
            if let why = day.problem {
                Text(why).font(.system(size: 11)).foregroundStyle(Tone.warn).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.vertical, 4)
            }
            foot
        }
        .padding(8)
        .frame(width: Self.width)
        .foregroundStyle(Tone.ink)
        .buddySurface(radius: BuddyTheme.now.inner)
        .fixedSize(horizontal: false, vertical: true)
        .animation(still ? nil : .easeOut(duration: 0.18), value: today.list)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Today", "Hôm nay"))
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 8) {
            let n = today.list.left.count
            if n > 0 {
                Text("\(n)").font(.system(size: 30, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                Text(L("left today", "việc còn lại")).font(.system(size: 13)).foregroundStyle(Tone.quiet).lineLimit(1)
            } else {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Tone.ok).accessibilityHidden(true)
                Text(L("All done", "Xong hết rồi")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if brief.on.contains(.weather), let w = brief.weather, !w.old(brief.now) {
                Button { brief.openTab(.weather) } label: {
                    HStack(spacing: 3) { SkyArt(code: w.code, daylight: w.daylight, size: 20); Text(Weather.degrees(w.temp)).font(.system(size: 14, weight: .medium)).monospacedDigit() }
                        .frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).fixedSize().help(w.line(brief.now)).accessibilityLabel(OutsidePart.weather.name + ", " + Weather.degrees(w.temp) + ", " + w.line(brief.now))
            }
        }
        .padding(.horizontal, 8).frame(minHeight: 40)
    }

    @ViewBuilder private var foot: some View {
        let n = today.list.done.count
        HStack(spacing: 4) {
            if n > 0 {
                Button { today.unfolded.toggle() } label: {
                    HStack(spacing: 5) {
                        Text(L("\(n) done", "Đã xong \(n)")).monospacedDigit()
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(today.unfolded ? 180 : 0)).accessibilityHidden(true)
                    }
                    .frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityValue(today.unfolded ? L("Open", "Đang mở") : L("Folded", "Đang thu gọn"))
            }
            Spacer(minLength: 0)
            Button(action: day.openHabits) {
                Image(systemName: "arrow.up.forward.app").font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L("Open the Habits page", "Mở trang Thói quen")).accessibilityLabel(L("Open the Habits page", "Mở trang Thói quen"))
        }
        .font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.leading, 8)
    }
}

/// One thing to do: a press anywhere ticks it, and it leaves the list.
private struct TodayRow: View {
    var item: TodayList.Item, first = false, done = false, press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: 8) {
                Text(item.at.map(HabitPlan.clock) ?? "–").font(.system(size: 12.5, weight: first ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(item.late && !done ? Tone.warn : first ? Tone.ink : Tone.quiet).frame(width: 38, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    (item.reminds ? Text("\(item.text) \(Text(Image(systemName: "bell")).font(.system(size: 9)).foregroundStyle(Tone.quiet))") : Text(item.text))
                        .font(.system(size: 13, weight: first ? .semibold : .regular)).foregroundStyle(done ? Tone.quiet : Tone.ink).lineLimit(2).multilineTextAlignment(.leading)
                    if item.late, !done { Text(L("Past its time", "Đã quá giờ")).font(.system(size: 11)).foregroundStyle(Tone.warn) }
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: done ? "checkmark.circle.fill" : over ? "checkmark.circle" : "circle").font(.system(size: 15)).foregroundStyle(done ? Tone.ok : over ? Tone.ink : Tone.quiet)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).frame(minHeight: 34)
            .background(first || over ? Tone.pill : .clear, in: RoundedRectangle(cornerRadius: max(6, BuddyTheme.now.inner - 7), style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(item.text)
        .accessibilityLabel((item.at.map { HabitPlan.clock($0) + ", " } ?? "") + item.text + (item.reminds ? L(", reminder", ", lời hẹn") : "") + (item.late && !done ? L(", past its time", ", đã quá giờ") : ""))
        .accessibilityValue(done ? L("Done", "Đã xong") : "")
        .accessibilityHint(done ? L("Takes the tick back", "Bỏ đánh dấu") : L("Marks it done", "Đánh dấu xong"))
    }
}

/// In the chat's header: shows the card, or puts it away. Put away, it says how many are left; else the card does.
struct TodayPill: View {
    @ObservedObject var today = BuddyToday.shared
    var body: some View {
        if !today.list.isEmpty {
            let n = today.list.left.count, name = today.open ? L("Hide today's list", "Ẩn việc hôm nay") : L("Show today's list", "Hiện việc hôm nay")
            Button { today.open.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: n == 0 ? "checkmark" : "checklist").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                    if n > 0, !today.open { Text("\(n)").font(.system(size: 12, weight: .semibold)).monospacedDigit() }
                }
                .foregroundStyle(today.open ? Tone.ink : Tone.quiet).padding(.horizontal, 9).frame(height: 28)
                .background(today.open ? Tone.pill : .clear, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(.plain).hint(name).accessibilityLabel(name).accessibilityValue(L("\(n) left today", "Hôm nay còn \(n) việc"))
        }
    }
}

/// Keeps the card's window beside the chat's.
@MainActor final class TodayWindow {
    private var panel: BesidePanel<TodayCard>?, height: CGFloat = 0
    private var last: (chat: CGRect, buddy: CGRect, area: CGRect)?
    var frame: CGRect? { panel?.isVisible == true ? panel?.frame : nil }
    var window: NSPanel? { panel }

    /// nil: put away.
    func place(_ by: (chat: CGRect, buddy: CGRect, area: CGRect)?, brief: BriefModel?) {
        last = by
        let t = BuddyToday.shared
        guard let by, let brief, t.open, !t.list.isEmpty else { return hide() }
        if panel == nil {
            let p = BesidePanel(TodayCard(brief: brief) { [weak self] h in DispatchQueue.main.async { MainActor.assumeIsolated { self?.grew(h) } } }, shadow: true)
            p.title = L("Today", "Hôm nay")
            panel = p; height = 300
            p.setContentSize(CGSize(width: TodayCard.width, height: height)); p.contentView?.layoutSubtreeIfNeeded()
        }
        guard let panel, let at = BesidePlace.today(CGSize(width: TodayCard.width, height: height), chat: by.chat, buddy: by.buddy, area: by.area) else { return hide() }
        panel.setFrame(CGRect(origin: at, size: CGSize(width: TodayCard.width, height: height)), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if !t.showing { t.showing = true }
    }
    private func grew(_ h: CGFloat) {
        guard abs(h - height) > 0.5, h > 1, let last, let panel else { return }
        height = h.rounded(.up)
        if panel.isVisible, let at = BesidePlace.today(CGSize(width: TodayCard.width, height: height), chat: last.chat, buddy: last.buddy, area: last.area) {
            panel.setFrame(CGRect(origin: at, size: CGSize(width: TodayCard.width, height: height)), display: true); panel.invalidateShadow()
        }
    }
    func hide() { panel?.orderOut(nil); if BuddyToday.shared.showing { BuddyToday.shared.showing = false } }
    /// Drawn anew: another look or language.
    func close() { hide(); panel?.close(); panel = nil }
}
