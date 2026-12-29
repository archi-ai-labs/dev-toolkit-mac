import SwiftUI

// Today's habits as a schedule, at the top of the chat: one click on the buddy shows what is next, and a second one ticks
// it. The day itself is worked out by the habit rules (HabitPlan); nothing here decides what is due.

@MainActor final class BuddyPlan: ObservableObject {
    static let shared = BuddyPlan()

    /// nil: this copy has no habit rules, or the file cannot be read.
    @Published private(set) var plan: HabitPlan?
    @Published private(set) var unreadable = false
    /// Why the last tick was not saved.
    @Published private(set) var problem: String?
    /// Opens Personal › Habits in the app. Set by the app.
    var openHabits: () -> Void = {}
    private var watch: NSObjectProtocol?

    private init() {
        watch = NotificationCenter.default.addObserver(forName: HabitStore.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let p = Habits.plan(), bad = Habits.unreadable
        if plan != p { plan = p }
        if unreadable != bad { unreadable = bad }
    }
    /// The chat comes up: today as it is now.
    func appear() { problem = nil; refresh() }

    func mark(_ r: HabitPlan.Row) {
        guard let store = Habits.store else { return }
        if case .refused(let code, _) = store.mark(habit: r.id, done: !r.done) { problem = Habits.why(code) } else { problem = nil }
        refresh()
    }

    private static let d = UserDefaults.standard
    /// The invitation to start a first habit was closed: it does not come back.
    static var declined: Bool { get { d.bool(forKey: "buddy.planDeclined") } set { d.set(newValue, forKey: "buddy.planDeclined") } }
    func decline() { Self.declined = true; objectWillChange.send() }
}

/// Nothing to show yet, or a file that cannot be read: one line and the way on.
struct PlanInvite: View {
    @ObservedObject var day = BuddyPlan.shared
    var closable = false
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: day.unreadable ? "exclamationmark.triangle" : "leaf").font(.system(size: 14, weight: .medium))
                .foregroundStyle(day.unreadable ? Tone.warn : Tone.ok).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(day.unreadable ? L("Your habits can't be read", "Không đọc được thói quen") : L("No habits yet", "Chưa có thói quen nào")).font(.system(size: 13, weight: .semibold))
                Text(day.unreadable ? L("The Habits page says why.", "Trang Thói quen nói rõ lý do.") : L("Start with two minutes a day.", "Bắt đầu với 2 phút mỗi ngày.")).font(.system(size: 12)).foregroundStyle(Tone.quiet)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            Choice(day.unreadable ? L("Open Habits", "Mở Thói quen") : L("Start one", "Tạo thói quen"), raised: true, action: day.openHabits).font(.system(size: 13)).fixedSize()
            if closable, !day.unreadable { IconButton("xmark", L("Don't show this again", "Không hiện lại"), action: day.decline) }
        }
        .padding(.leading, 12).padding(.trailing, closable ? 5 : 8).padding(.vertical, 8)
    }
}

/// Under an answer about today: the same list, live, so it can be ticked right there.
struct PlanAnswer: View {
    @ObservedObject var day = BuddyPlan.shared
    var body: some View {
        Group {
            if let p = day.plan, !p.rows.isEmpty { PlanList(plan: p, room: .infinity).padding(4) } else { PlanInvite() }
        }
        .planGround()
    }
}

/// The rows in the order of the day: time, a tick, the habit. A press anywhere on a row ticks it, or takes the tick back.
struct PlanList: View {
    @ObservedObject var day = BuddyPlan.shared
    var plan: HabitPlan
    /// The most height it takes; past that it scrolls, opened at the next habit.
    var room: CGFloat
    @State private var tall: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if room == .infinity { rows } else {
                ScrollViewReader { s in
                    ScrollView { rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }
                        .scrollIndicators(tall > room ? .visible : .never)
                        .frame(height: min(max(tall, 40), room))
                        .onAppear { if let n = plan.nextRow { s.scrollTo(n.id, anchor: .center) } }
                }
            }
            if let why = day.problem {
                Label(why, systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Tone.warn)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(plan.rows) { r in PlanRow(row: r, next: r.id == plan.nextRow?.id) { day.mark(r) }.id(r.id) }
        }
    }
}

private struct PlanRow: View {
    var row: HabitPlan.Row, next: Bool, press: () -> Void
    @State private var over = false
    private var theme: BuddyTheme { BuddyTheme.now }

    /// "Quá giờ · Sau Pha cà phê": under the habit while it waits. Done rows need no more words.
    private var detail: String {
        guard row.state == "pending" else { return row.state == "skipped" ? L("Skipped today", "Hôm nay bỏ qua") : "" }
        return [row.late ? L("Past its time", "Đã quá giờ") : "", row.after.map { L("After ", "Sau ") + $0 } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        Button(action: press) {
            HStack(spacing: 10) {
                Text(row.at.map(HabitPlan.clock) ?? "–").font(.system(size: 12, weight: next ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(row.late ? Tone.warn : next ? Tone.ink : Tone.quiet).frame(width: 38, alignment: .trailing)
                Image(systemName: row.done ? "checkmark.circle.fill" : row.state == "skipped" ? "minus.circle" : over ? "checkmark.circle" : "circle")
                    .font(.system(size: 17)).foregroundStyle(row.done ? Tone.ok : next || over ? Tone.ink : Tone.quiet).frame(width: 20)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.text).font(.system(size: 13, weight: next ? .semibold : .regular)).foregroundStyle(row.state == "pending" ? Tone.ink : Tone.quiet).lineLimit(2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if !detail.isEmpty { Text(detail).font(.system(size: 11)).foregroundStyle(Tone.quiet).lineLimit(1).truncationMode(.tail) }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 5).frame(minHeight: 40)
            .background(next || over ? Tone.card : .clear, in: RoundedRectangle(cornerRadius: max(6, theme.inner * 0.7 - 4), style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .accessibilityLabel((row.at.map { HabitPlan.clock($0) + ", " } ?? "") + row.text + (detail.isEmpty ? "" : ", " + detail))
        .accessibilityValue(row.done ? L("Done", "Đã xong") : next ? L("Next", "Tiếp theo") : "")
        .accessibilityHint(row.done ? L("Takes the tick back", "Bỏ đánh dấu") : L("Marks it done", "Đánh dấu xong"))
    }
}

extension View {
    /// The ground of a card in the chat: the same under the schedule and under the app's own answers.
    @MainActor func planGround() -> some View {
        let t = BuddyTheme.now, shape = RoundedRectangle(cornerRadius: t.inner * 0.7, style: .continuous)
        return frame(maxWidth: .infinity, alignment: .leading).background(t == .warm ? Tone.solid : Tone.pill, in: shape).overlay(shape.strokeBorder(Tone.line))
    }
}

/// A list the app drew under its own answer (AnswerCard): an icon, the name, the value on the right, a bar when it compares.
struct AnswerCardView: View {
    var card: AnswerCard, say: (String) -> Void
    private var theme: BuddyTheme { BuddyTheme.now }
    /// Opens a headline in the reader; false when it is for the browser. Set by the controller.
    static var openHere: (Headline, [Headline]) -> Bool = { _, _ in false }
    private static func read(_ row: AnswerCard.Row, _ rows: [AnswerCard.Row]) -> Bool {
        func story(_ r: AnswerCard.Row) -> Headline? {
            guard let link = r.open, ["newspaper", "sparkle"].contains(r.icon) else { return nil }   // as Headline.row makes them
            return Headline(id: link, title: r.title, link: link, source: r.detail.components(separatedBy: " · ").dropLast(r.detail.contains(" · ") ? 1 : 0).last ?? "", at: nil)
        }
        return story(row).map { openHere($0, rows.compactMap(story)) } ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(card.rows.enumerated()), id: \.offset) { i, r in
                if let link = r.open.flatMap(Headline.web) { AnswerRow(row: r) { if !Self.read(r, card.rows) { NSWorkspace.shared.open(link) } }.help(link.host ?? "") }
                else if let words = r.say { AnswerRow(row: r) { say(words) } } else { AnswerRow(row: r, press: nil) }
                if i < card.rows.count - 1 { Tone.line.frame(height: 1).padding(.leading, 40).opacity(0.6) }
            }
            if !card.tags.isEmpty {
                Flow {
                    ForEach(card.tags, id: \.self) { t in
                        Text(t).font(.system(size: 12)).lineLimit(1).padding(.horizontal, 9).frame(minHeight: 24).background(Tone.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
                .padding(10)
            }
            if !card.note.isEmpty {
                Text(card.note).font(.system(size: 11)).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 9)
            }
        }
        .planGround()
    }
}

private struct AnswerRow: View {
    var row: AnswerCard.Row, press: (() -> Void)?
    @State private var over = false

    var body: some View {
        if let press {
            Button(action: press) { words }.buttonStyle(.plain).onHover { over = $0 }
        } else { words.textSelection(.enabled).accessibilityElement(children: .combine) }
    }

    private var words: some View {
        HStack(spacing: 10) {
            Image(systemName: row.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.quiet).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // A headline is read, not recognised: it gets the room it needs.
                    Text(row.title).font(.system(size: 13, weight: .medium)).lineLimit(row.open == nil ? 1 : 3).truncationMode(row.open == nil ? .middle : .tail)
                        .fixedSize(horizontal: false, vertical: row.open != nil).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if !row.value.isEmpty { Text(row.value).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).layoutPriority(1) }
                }
                if let share = row.share {
                    GeometryReader { g in
                        Capsule().fill(Tone.line).overlay(alignment: .leading) { Capsule().fill(Tone.accent).frame(width: max(3, g.size.width * min(1, share))) }
                    }
                    .frame(height: 3).accessibilityHidden(true)
                }
                if !row.detail.isEmpty { Text(row.detail).font(.system(size: 11)).foregroundStyle(Tone.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            }
            if press != nil { Image(systemName: row.open == nil ? "chevron.right" : "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tone.quiet).accessibilityHidden(true) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 38)
        .background(over ? Tone.card : .clear)
        .contentShape(Rectangle())
    }
}
