import AppKit
import SwiftUI

// The small panel that replaces the right-click menu: on the buddy, on the strip and behind ⋯ in the chat. One list of
// things to do, drawn in the theme in use; pages for what used to be submenus; arrows, Return and Esc work everywhere.

enum MenuPage: String, CaseIterable {
    case main, strip, reminders, model, key, theme, energy, plans, focus, quiet, outside, city, sources, follows, unfollow
    var title: String {
        switch self {
        case .main: L("Buddy", "Bạn nhỏ")
        case .energy: L("How lively", "Mức năng nổ")
        case .plans: L("Your reminders", "Lời hẹn")
        case .focus: L("Focus for", "Tập trung trong")
        case .quiet: L("Quiet for", "Im lặng trong")
        case .outside: L("Weather, news, following", "Thời tiết, tin, theo dõi")
        case .city: L("City", "Thành phố")
        case .sources: L("News from", "Đọc tin từ")
        case .follows: L("Following", "Đang theo dõi")
        case .unfollow: L("Stop following", "Bỏ theo dõi")
        case .strip: L("Strip of numbers", "Dải số liệu")
        case .reminders: L("Reminders", "Lời nhắc")
        case .model: L("Model", "Model")
        case .key: L("API key", "Khoá API")
        case .theme: L("Look", "Giao diện")
        }
    }
}

extension MenuPage {
    /// The page a deeper one goes back to; nil: the first.
    var parent: MenuPage? { [.city, .sources, .follows].contains(self) ? .outside : self == .unfollow ? .follows : nil }
}

struct MenuEntry: Identifiable {
    enum Kind: Equatable { case action, toggle(Bool), pick(Bool), open(MenuPage) }
    var id: String
    var title: String
    /// A short value shown at the end of the row (the current choice, a count).
    var detail: String? = nil
    var icon: String? = nil
    /// What the row does, shown when the pointer rests on it: the row itself stays a few words.
    var hint: String? = nil
    var kind = Kind.action
    var enabled = true
    /// A page of choices behind the switch, opened by its chevron or the → key.
    var more: MenuPage? = nil
    /// The size it sets, for the look that shows the buddy at each size.
    var size: BuddySize? = nil
    /// Pressing it leaves the panel open: several may be pressed in a row.
    var stays = false
    var run: () -> Void = {}
}

struct MenuSection: Identifiable {
    enum Layout { case rows, segments }
    var id: String
    var title: String? = nil
    var layout = Layout.rows
    var entries: [MenuEntry]
    /// A few quiet words under it, where a choice needs explaining before it is made.
    var note: String? = nil
}

/// Who opened it: the buddy itself shows its picture and what it is doing.
struct MenuHead {
    var look: BuddyLook; var name: String; var status: String; var busy: Bool
    /// Which Dev Buddy this is, shown as a small chip by the name.
    var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
}

@MainActor final class MenuState: ObservableObject {
    @Published var page: MenuPage
    @Published var query = ""
    @Published var chosen: String?
    @Published private(set) var tick = 0
    let root: MenuPage, head: MenuHead?
    private let build: @MainActor (MenuPage) -> [MenuSection]
    var close: () -> Void = {}

    init(page: MenuPage, head: MenuHead?, build: @escaping @MainActor (MenuPage) -> [MenuSection]) {
        self.page = page; root = page; self.head = head; self.build = build
    }

    var shown: [MenuSection] { _ = tick; return query.isEmpty ? build(page) : found }

    /// Every page at once, for typing a few letters of anything.
    private var found: [MenuSection] {
        let q = Self.fold(query)
        var seen = Set<String>(), hits: [MenuEntry] = []
        for p in MenuPage.allCases {
            for e in build(p).flatMap(\.entries) where !seen.contains(e.id) {
                seen.insert(e.id)
                var e = e
                if p != .main { e.title = p.title + " › " + e.title }
                if Self.fold(e.title + " " + (e.detail ?? "")).contains(q) { hits.append(e) }
            }
        }
        return [MenuSection(id: "found", entries: hits)]
    }
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d") }

    var flat: [MenuEntry] { shown.flatMap(\.entries).filter(\.enabled) }

    func press(_ e: MenuEntry) {
        guard e.enabled else { return }
        switch e.kind {
        case .open(let p): go(p)
        case .toggle, .pick: e.run(); tick += 1
        case .action: if e.stays { e.run(); tick += 1 } else { close(); e.run() }
        }
    }
    func go(_ p: MenuPage) { page = p; query = ""; chosen = nil }

    func move(_ by: Int) {
        let f = flat
        guard !f.isEmpty else { return }
        let i = f.firstIndex { $0.id == chosen } ?? (by > 0 ? -1 : f.count)
        chosen = f[(i + by + f.count) % f.count].id
    }
    func enter() {
        if let e = flat.first(where: { $0.id == chosen }) ?? (query.isEmpty ? nil : flat.first) { press(e) }
    }
    func deeper() { if let e = flat.first(where: { $0.id == chosen }), let p = e.more { go(p) } }
    /// Esc and ←: out of the search, then back a page, then away.
    func back() {
        if !query.isEmpty { query = "" } else if page != root { go(page.parent ?? root) } else { close() }
    }
}

/// Takes the keyboard without making Dev Buddy the active app; grows downward from where it was opened.
final class MenuPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var top: CGFloat?
    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, onKey(e) { return }
        super.sendEvent(e)
    }
    override func setFrame(_ r: NSRect, display: Bool) {
        var r = r
        if let top { r.origin.y = top - r.height }
        if let area = screen?.visibleFrame ?? NSScreen.main?.visibleFrame, r.minY < area.minY {
            r.origin.y = area.minY; top = r.maxY
        }
        super.setFrame(r, display: display)
    }
}

struct BuddyMenuView: View {
    @ObservedObject var state: MenuState
    @FocusState private var typing: Bool
    private var theme: BuddyTheme { BuddyTheme.now }
    static let width: CGFloat = 272

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if theme == .compact { search } else if state.page == state.root, let h = state.head { head(h) }
            if state.page != state.root, state.query.isEmpty { pageTitle }
            let sections = state.shown
            if sections.allSatisfy({ $0.entries.isEmpty }) {
                Text(L("Nothing matches.", "Không có mục nào khớp.")).foregroundStyle(Tone.quiet).padding(.horizontal, 14).padding(.vertical, 12)
            }
            ForEach(sections) { s in
                if let t = s.title, state.query.isEmpty { groupTitle(t) }
                switch s.layout {
                case .rows: VStack(spacing: 1) { ForEach(s.entries) { e in row(e) } }.padding(.horizontal, 6)
                case .segments: segments(s.entries).padding(.horizontal, 10).padding(.vertical, 4)
                }
                if let n = s.note, state.query.isEmpty {
                    Text(n).font(.system(size: 11)).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 4)
                }
                if s.id != sections.last?.id, theme != .compact { Tone.line.frame(height: 1).padding(.horizontal, 12).padding(.vertical, 5) }
            }
            if theme == .compact { footer }
        }
        .padding(.vertical, 6)
        .frame(width: Self.width, alignment: .leading)
        .font(.system(size: 13))
        .foregroundStyle(Tone.ink)
        .buddyHints()
        .buddySurface(radius: theme == .compact ? 12 : theme.seeThrough ? 22 : 20)
        .onAppear { if theme == .compact { typing = true } }
        .accessibilityElement(children: .contain).accessibilityLabel(state.page.title)
    }

    // MARK: Parts

    private func head(_ h: MenuHead) -> some View {
        HStack(spacing: 10) {
            Portrait(look: h.look, width: theme == .warm ? 46 : 36)
                .padding(theme == .warm ? 5 : 0)
                .background(theme == .warm ? Tone.pill : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(h.name).font(.system(size: theme == .warm ? 16 : 14, weight: .semibold))
                    // Which Dev Buddy this is, at a glance.
                    if let v = h.version {
                        Text("v" + v).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(Tone.quiet)
                            .padding(.horizontal, 6).frame(height: 16).background(Tone.pill, in: Capsule())
                            .accessibilityLabel(L("Version \(v)", "Phiên bản \(v)"))
                    }
                }
                HStack(spacing: 5) {
                    Circle().fill(h.busy ? Tone.accent : Tone.ok).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(h.status).font(.system(size: 12)).foregroundStyle(Tone.quiet)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Tone.quiet)
            TextField(L("Type to find…", "Gõ để tìm…"), text: $state.query)
                .textFieldStyle(.plain).focused($typing).font(.system(size: 13, design: .monospaced))
                .onChange(of: state.query) { state.chosen = state.flat.first?.id }
                .accessibilityLabel(L("Find an option", "Tìm một tuỳ chọn"))
        }
        .padding(.horizontal, 12).frame(height: 34)
        .overlay(alignment: .bottom) { Tone.line.frame(height: 1) }
        .padding(.top, -6).padding(.bottom, 4)
    }

    private var pageTitle: some View {
        Button { state.back() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(state.page.title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hint(L("Back", "Quay lại")).accessibilityLabel(L("Back: \(state.page.title)", "Quay lại: \(state.page.title)"))
    }

    private func groupTitle(_ t: String) -> some View {
        Text(theme == .compact ? t.uppercased() : t)
            .font(theme == .compact ? .system(size: 10, weight: .semibold, design: .monospaced) : .system(size: 11, weight: .semibold))
            .foregroundStyle(Tone.quiet).padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }

    private var footer: some View {
        Text(L("↑↓ choose · ⏎ open · esc close", "↑↓ chọn · ⏎ mở · esc đóng"))
            .font(.system(size: 10, design: .monospaced)).foregroundStyle(Tone.quiet)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 6).padding(.bottom, -2)
            .overlay(alignment: .top) { Tone.line.frame(height: 1) }
            .padding(.top, 4)
    }

    private func row(_ e: MenuEntry) -> some View {
        let on = state.chosen == e.id
        return HStack(spacing: 8) {
            Button { state.press(e) } label: {
                HStack(spacing: 9) {
                    if let i = e.icon { Image(systemName: i).font(.system(size: 12)).frame(width: 16).foregroundStyle(on && theme == .compact ? .white : Tone.quiet) }
                    Text(e.title).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let d = e.detail {
                        Text(d).font(.system(size: 12)).foregroundStyle(on && theme == .compact ? Color.white.opacity(0.8) : Tone.quiet).lineLimit(1)
                    }
                    trailing(e, on: on)
                }
                .padding(.leading, 8).padding(.trailing, e.more == nil ? 8 : 2).frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(MaybeHint(text: e.hint))
            if let p = e.more {
                Button { state.go(p) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(on && theme == .compact ? .white : Tone.quiet)
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hint(p.title).accessibilityLabel(L("More: \(p.title)", "Thêm: \(p.title)"))
                .padding(.trailing, 2)
            }
        }
        .foregroundStyle(on && theme == .compact ? Color.white : Tone.ink)
        .background(on ? highlight : .clear, in: RoundedRectangle(cornerRadius: theme.button * 0.6, style: .continuous))
        .opacity(e.enabled ? 1 : 0.4)
        .onHover { if $0, e.enabled { state.chosen = e.id } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn(e) == true ? .isSelected : [])
        .accessibilityValue(isOn(e).map { $0 ? L("on", "bật") : L("off", "tắt") } ?? "")
    }

    private var highlight: Color {
        switch theme { case .glass, .smoke, .graphite, .dial: .white.opacity(0.14); case .compact: Tone.fill; case .warm: Tone.pill }
    }

    private func isOn(_ e: MenuEntry) -> Bool? {
        switch e.kind { case .toggle(let b), .pick(let b): b; default: nil }
    }

    @ViewBuilder private func trailing(_ e: MenuEntry, on: Bool) -> some View {
        switch e.kind {
        case .toggle(let b): MenuSwitch(on: b)
        case .pick(let b): Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(b ? 1 : 0).foregroundStyle(on && theme == .compact ? .white : Tone.accent)
        case .open: Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(on && theme == .compact ? .white : Tone.quiet)
        case .action: EmptyView()
        }
    }

    /// The buddy's size: three buttons side by side; in the warm look, the buddy itself at each size.
    private func segments(_ es: [MenuEntry]) -> some View {
        HStack(spacing: theme == .warm ? 6 : 2) {
            ForEach(es) { e in
                let picked = isOn(e) == true, near = state.chosen == e.id
                Button { state.press(e) } label: {
                    VStack(spacing: 2) {
                        if theme == .warm, let s = e.size, let look = state.head?.look {
                            Portrait(look: look, width: 34 * s.zoom).frame(height: 44, alignment: .bottom)
                        }
                        Text(e.title).font(.system(size: 12, weight: picked ? .semibold : .regular, design: theme == .compact ? .monospaced : .default))
                    }
                    .frame(maxWidth: .infinity).frame(minHeight: 28).padding(.vertical, theme == .warm ? 4 : 0)
                    .foregroundStyle(picked && theme.soft ? Color.black : Tone.ink)
                    .background(segmentFill(picked), in: RoundedRectangle(cornerRadius: theme == .warm ? 12 : theme.button * 0.5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: theme == .warm ? 12 : theme.button * 0.5, style: .continuous)
                        .strokeBorder(picked ? Tone.accent : near ? Tone.line : .clear, lineWidth: picked && !theme.soft ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { state.chosen = e.id } }
                .accessibilityLabel(e.title).accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .padding(2)
        .background(theme == .warm ? .clear : Tone.body, in: RoundedRectangle(cornerRadius: theme.button * 0.6 + 2, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityLabel(L("Size", "Cỡ"))
    }
    private func segmentFill(_ picked: Bool) -> Color {
        guard picked else { return .clear }
        switch theme { case .glass, .smoke, .graphite, .dial: return .white.opacity(0.9); case .compact: return Tone.card; case .warm: return Tone.card }
    }
}

/// On or off: the knob's side says it, the colour only agrees.
struct MenuSwitch: View {
    var on: Bool
    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? Self.tint : Tone.pill).overlay(Capsule().strokeBorder(Tone.line))
            Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5).padding(2)
        }
        .frame(width: 30, height: 18)
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.18), value: on)
        .accessibilityHidden(true)
    }
    @MainActor static var tint: Color {
        switch BuddyTheme.now { case .glass, .smoke, .graphite, .dial: Tone.ok; case .compact: Tone.fill; case .warm: Tone.fill }
    }
}

/// A hover hint only where there is something to say.
struct MaybeHint: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text { content.hint(text) } else { content }
    }
}
