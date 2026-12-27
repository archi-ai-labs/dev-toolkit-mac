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
    /// Minutes after midnight: the light in the picture.
    @Published private(set) var minute = BuddyToday.clock()
    static var clock: () -> Int = { let c = Calendar.current.dateComponents([.hour, .minute], from: Date()); return (c.hour ?? 0) * 60 + (c.minute ?? 0) }
    /// The character was changed: the one in the picture too.
    func redraw() { objectWillChange.send() }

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
        let m = Self.clock(); if minute != m { minute = m }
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

private extension TodayList.Item {
    /// For VoiceOver: the time, the words, and what the bell and the colour say.
    func spoken(late: Bool) -> String {
        var w = [text]
        if let at { w.insert(HabitPlan.clock(at), at: 0) }
        if reminds { w.append(L("reminder", "lời hẹn")) }
        if late { w.append(L("past its time", "đã quá giờ")) }
        return w.joined(separator: ", ")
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
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            scene
            VStack(alignment: .leading, spacing: 0) {
                if let i = today.list.left.first { hero(i) } else {
                    Text(L("All done", "Xong hết rồi")).font(.system(size: 16, weight: .semibold)).padding(.horizontal, 8).padding(.top, 6)
                }
                let rest = Array(today.list.left.dropFirst())
                if !rest.isEmpty || today.unfolded {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(rest) { i in TodayRow(item: i) { today.tick(i) } }
                            if today.unfolded { ForEach(today.list.done) { i in TodayRow(item: i, done: true) { today.untick(i) } } }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rows = $0 }
                    }
                    .scrollIndicators(rows > Self.most ? .visible : .never).frame(height: min(rows, Self.most))
                }
                if let why = day.problem {
                    Text(why).font(.system(size: 11)).foregroundStyle(Tone.warn).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.vertical, 4)
                }
                foot
            }
            .padding(8)
        }
        .frame(width: Self.width)
        .foregroundStyle(Tone.ink)
        .buddySurface(radius: BuddyTheme.now.inner)
        .fixedSize(horizontal: false, vertical: true)
        .animation(still ? nil : .easeOut(duration: 0.18), value: today.list)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Today", "Hôm nay"))
    }
    /// Six rows and a half: more than that scrolls, and shows that it does.
    private static let most: CGFloat = 221

    private var scene: some View {
        let w = brief.on.contains(.weather) ? brief.weather.flatMap { $0.old(brief.now) ? nil : $0 } : nil, n = today.list.left.count
        let l = DayLight(minute: today.minute, cloudy: (w?.code ?? 0) > 2 ? 1 : 0), words = l.words.color()
        func beads(_ i: [TodayList.Item], _ done: Bool) -> [(at: Int, done: Bool)] { i.compactMap { i in i.at.map { ($0, done) } } }
        return DayScene(minute: today.minute, code: w?.code, beads: beads(today.list.left, false) + beads(today.list.done, true), next: today.list.left.first?.at, look: BuddySettings.look)
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) {
                if n > 0 {
                    HStack(alignment: .top, spacing: 4) {
                        Text("\(n)").font(.system(size: 30, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                        Text(L("left", "việc")).font(.system(size: 12, weight: .medium)).padding(.top, 5)
                    }
                    .foregroundStyle(words).padding(.leading, 15).padding(.top, 4)
                    .accessibilityElement(children: .ignore).accessibilityLabel(L("\(n) left today", "Hôm nay còn \(n) việc"))
                }
            }
            .overlay(alignment: .topTrailing) {
                if let w {
                    Button { brief.openTab(.weather) } label: {
                        Text(Weather.degrees(w.temp)).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(words).padding(.horizontal, 8).frame(minWidth: 28, minHeight: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.trailing, 7).padding(.top, 4).help(w.line(brief.now)).accessibilityLabel(OutsidePart.weather.name + ", " + Weather.degrees(w.temp) + ", " + w.line(brief.now))
                }
            }
    }

    /// The one to do now, larger, with how long there is.
    private func hero(_ i: TodayList.Item) -> some View {
        Button { today.tick(i) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if let at = i.at { Text(HabitPlan.clock(at)).foregroundStyle(Tone.quiet) }
                        if i.late { Text(L("past its time", "đã quá giờ")).foregroundStyle(Tone.warn) }
                        else if let at = i.at, let w = TodayList.away(at, now: today.minute) { Text("· " + w).foregroundStyle(Tone.quiet) }
                        if i.reminds { Image(systemName: "bell").font(.system(size: 9)).foregroundStyle(Tone.quiet).accessibilityHidden(true) }
                    }
                    .font(.system(size: 12)).monospacedDigit().lineLimit(1)
                    Text(i.text).font(.system(size: 16, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: over ? "checkmark" : "circle").font(.system(size: over ? 14 : 17, weight: over ? .bold : .regular)).foregroundStyle(over ? Tone.ok : Tone.quiet)
                    .frame(width: 36, height: 36).background(Tone.pill, in: Circle())
            }
            .padding(.leading, 8).padding(.trailing, 4).padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(i.text)
        .accessibilityLabel(i.spoken(late: i.late))
        .accessibilityHint(L("Marks it done", "Đánh dấu xong"))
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
    var item: TodayList.Item, done = false, press: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: 8) {
                Text(item.at.map(HabitPlan.clock) ?? "–").font(.system(size: 12.5, weight: item.late && !done ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(item.late && !done ? Tone.warn : Tone.quiet).frame(width: 38, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    (item.reminds ? Text("\(item.text)\u{00A0}\(Text(Image(systemName: "bell")).font(.system(size: 9)).foregroundStyle(Tone.quiet))") : Text(item.text))
                        .font(.system(size: 13)).foregroundStyle(done ? Tone.quiet : Tone.ink).lineLimit(2).multilineTextAlignment(.leading)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).frame(minHeight: 34)
            .overlay(alignment: .trailing) {   // the tick shows under the pointer; the words have the whole row
                if done || over { Image(systemName: done ? "checkmark.circle.fill" : "checkmark.circle").font(.system(size: 16)).foregroundStyle(Tone.ok).padding(3).background(over ? Tone.pill : .clear, in: Circle()).padding(.trailing, 5) }
            }
            .background(over ? Tone.pill : .clear, in: RoundedRectangle(cornerRadius: max(6, BuddyTheme.now.inner - 7), style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(item.text + (item.late && !done ? L(", past its time", ", đã quá giờ") : ""))
        .accessibilityLabel(item.spoken(late: item.late && !done))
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
