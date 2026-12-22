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
    /// The list under the bar, while there is a conversation below it. The person's choice is kept.
    @Published var open = true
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
    /// The chat comes up: today as it is now, with the list the way the person left it.
    func appear() { problem = nil; open = !Self.folded; refresh() }

    func mark(_ r: HabitPlan.Row) {
        guard let store = Habits.store else { return }
        if case .refused(let code, _) = store.mark(habit: r.id, done: !r.done) { problem = Habits.why(code) } else { problem = nil }
        refresh()
    }
    func toggle() { open.toggle(); Self.folded = !open }

    private static let d = UserDefaults.standard
    private static var folded: Bool { get { d.bool(forKey: "buddy.planFolded") } set { d.set(newValue, forKey: "buddy.planFolded") } }
    /// The invitation to start a first habit was closed: it does not come back.
    static var declined: Bool { get { d.bool(forKey: "buddy.planDeclined") } set { d.set(newValue, forKey: "buddy.planDeclined") } }
    func decline() { Self.declined = true; objectWillChange.send() }
}

/// The schedule above a conversation: one line that says where the day stands, and the list under it.
struct PlanBar: View {
    @ObservedObject var day = BuddyPlan.shared
    private var theme: BuddyTheme { BuddyTheme.now }

    var body: some View {
        if day.unreadable || day.plan.map({ $0.any ? !$0.rows.isEmpty : !BuddyPlan.declined }) ?? false {
            VStack(alignment: .leading, spacing: 0) {
                if let p = day.plan, !p.rows.isEmpty {
                    head(p)
                    if day.open { PlanList(plan: p, room: 190).padding(.horizontal, 4).padding(.bottom, 4) }
                } else { PlanInvite(closable: true) }
            }
            .planGround()
            .padding(.horizontal, 16).padding(.bottom, 8)
            .accessibilityElement(children: .contain).accessibilityLabel(L("Today's habits", "Lịch thói quen hôm nay"))
        }
    }

    private func head(_ p: HabitPlan) -> some View {
        HStack(spacing: 4) {
            Button { day.toggle() } label: {
                HStack(spacing: 8) {
                    PlanRing(plan: p)
                    Text(p.headline).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
                    if !day.open, let n = p.nextWords { Text(n).font(.system(size: 12)).monospacedDigit().foregroundStyle(Tone.quiet).lineLimit(1).truncationMode(.tail) }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tone.quiet)
                        .rotationEffect(.degrees(day.open ? 180 : 0)).accessibilityHidden(true)
                }
                .padding(.leading, 10).padding(.trailing, 6).frame(minHeight: 38).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hint(day.open ? L("Fold the list", "Thu gọn danh sách") : L("Show the list", "Mở danh sách"))
            .accessibilityValue(day.open ? L("Open", "Đang mở") : L("Folded", "Đang thu gọn"))
            IconButton("arrow.up.forward.app", L("Open the Habits page", "Mở trang Thói quen"), action: day.openHabits).padding(.trailing, 5)
        }
    }
}

/// An empty chat: the buddy stands beside the day it is reading out.
struct PlanHello: View {
    @ObservedObject var day = BuddyPlan.shared
    var look: BuddyLook, plan: HabitPlan, change: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 0) {
                    Portrait(look: look, width: 84)
                    Button(action: change) {
                        Text(L("Change character", "Đổi nhân vật")).font(.system(size: 11)).foregroundStyle(Tone.quiet).frame(minHeight: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.headline).font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        PlanRing(plan: plan)
                        Text(L("\(plan.doneCount) of \(plan.total) done", "Đã xong \(plan.doneCount)/\(plan.total)")).font(.system(size: 12)).monospacedDigit().foregroundStyle(Tone.quiet)
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 0) {
                PlanList(plan: plan, room: 186).padding(4)
                Tone.line.frame(height: 1)
                Button(action: day.openHabits) {
                    HStack { Text(L("Open the Habits page", "Mở trang Thói quen")); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true) }
                        .font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.horizontal, 14).frame(minHeight: 34).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .planGround()
        }
    }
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

/// How much of the day is done. All of it: a green tick.
struct PlanRing: View {
    var plan: HabitPlan
    var body: some View {
        let all = plan.left == 0 && plan.doneCount > 0
        ZStack {
            if all { Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(Tone.ok) } else {
                Circle().stroke(Tone.line, lineWidth: 3)
                Circle().trim(from: 0, to: plan.total > 0 ? CGFloat(plan.doneCount) / CGFloat(plan.total) : 0)
                    .stroke(Tone.ok, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityElement(children: .ignore).accessibilityLabel(L("\(plan.doneCount) of \(plan.total) done", "Đã xong \(plan.doneCount)/\(plan.total)"))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(card.rows.enumerated()), id: \.offset) { i, r in
                if let link = r.open.flatMap(Headline.web) { AnswerRow(row: r) { NSWorkspace.shared.open(link) }.help(link.host ?? "") }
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
