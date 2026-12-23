import SwiftUI

// How the Brief tab and the three lines look: few words, nothing in boxes. In the tab the weather is one strip that is
// always there and opens in place; the rest of the room is for one list, the news or what you follow.

private struct Dot: View {
    var body: some View { Circle().fill(Tone.accent).frame(width: 6, height: 6).accessibilityLabel(L("New", "Có tin mới")) }
}

/// Words that act, with no box around them.
struct Quiet: View {
    var text: String, icon: String?, action: () -> Void
    init(_ text: String, icon: String? = nil, action: @escaping () -> Void) { self.text = text; self.icon = icon; self.action = action }
    @State private var over = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)).accessibilityHidden(true) }
                Text(text)
            }
            .font(.system(size: 13)).foregroundStyle(over ? Tone.ink : Tone.quiet).frame(minHeight: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
    }
}

/// One title: who and when on a quiet line, the words under it.
private struct Title: View {
    var headline: Headline, over: String, new = false, size: CGFloat = 15
    var action: () -> Void
    @State private var near = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if new { Dot() }
                    Text(over).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineLimit(1)
                }
                Text(headline.title).font(.system(size: size)).lineSpacing(2).lineLimit(2).multilineTextAlignment(.leading)
                    .foregroundStyle(near ? Tone.accent : Tone.ink).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { near = $0 }
        .accessibilityHint(L("Opens in the browser", "Mở trong trình duyệt"))
    }
}

/// The network is gone: since when the numbers are, and one more try.
private struct Lost: View {
    var at: Double?, retry: () -> Void
    static func words(_ at: Double?) -> String {
        L("No network", "Mất mạng") + (at.map { " · " + Date(timeIntervalSince1970: $0).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB"))) } ?? "")
    }
    var body: some View {
        HStack(spacing: 8) {
            Text(Self.words(at)).foregroundStyle(Tone.warn)
            Button(action: retry) { Text(L("Try again", "Thử lại")).underline().frame(minHeight: 24).contentShape(Rectangle()) }.buttonStyle(.plain)
        }
        .font(.system(size: 13)).fixedSize()
    }
}

/// Room kept for words on their way.
private struct Blank: View {
    var width: CGFloat?, height: CGFloat = 12
    var body: some View { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Tone.pill).frame(width: width, height: height) }
}

/// A list that may go on below: an arrow says so, and goes there.
private struct Reach<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var more = false
    @State private var at = ScrollPosition(edge: .top)
    @State private var y: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ScrollView { content().frame(maxWidth: .infinity, alignment: .leading) }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).scrollPosition($at)
            .onScrollGeometryChange(for: CGPoint.self) { CGPoint(x: $0.contentSize.height - $0.containerSize.height - $0.contentOffset.y, y: $0.contentOffset.y) } action: { more = $1.x > 4; y = $1.y }
            .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, more ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: 44) } }
            .overlay(alignment: .bottom) {
                if more {
                    Button { withAnimation(still ? nil : .easeOut(duration: 0.25)) { at.scrollTo(y: y + 260) } } label: {
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                            .background(Tone.solid, in: Circle()).overlay(Circle().strokeBorder(Tone.line)).contentShape(Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(L("Show more", "Xem tiếp"))
                }
            }
    }
}

// MARK: The tab

struct BriefView: View {
    @ObservedObject var m: BriefModel
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 0) {
            TabsBar(now: .brief) { m.close() }
            if m.on.contains(.weather), m.page != .city { strip }
            screen
                .padding(.horizontal, 30).padding(.top, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let t = m.toast { toast(t.text, undo: t.undo != nil) }
            nav
        }
        .frame(width: ChatPanel.size.width, height: ChatPanel.size.height)
        .font(.system(size: 14)).foregroundStyle(Tone.ink)
        .buddyHints()
        .buddySurface(radius: BuddyTheme.now.inner)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Brief", "Bản tin"))
    }

    @ViewBuilder private var screen: some View {
        if m.on.isEmpty { switches(OutsidePart.allCases) }
        else if m.page == .city, m.on.contains(.weather) { cities }
        else if !m.on.contains(m.part) { switches([m.part]) }
        else {
            switch m.part {
            case .weather: EmptyView()   // on, it is the strip
            case .news: news
            case .follow:
                if case .topic(let u) = m.page, let f = m.follows.first(where: { $0.url == u }) { topic(f) }
                else if m.page == .add || m.follows.isEmpty { adding }
                else { topics }
            }
        }
    }

    private var nav: some View {
        HStack(spacing: 30) {
            // The weather is up in its strip; while it is off, the way to its switch comes last.
            ForEach([.news, .follow] + (m.on.isEmpty || m.on.contains(.weather) ? [] : [.weather]), id: \.self) { (p: OutsidePart) in
                let on = p == m.part
                Button { m.show(p) } label: {
                    HStack(spacing: 6) {
                        if p == .weather { Image(systemName: "plus").font(.system(size: 11, weight: .medium)).accessibilityHidden(true) }
                        Text(p == .news ? L("News", "Tin") : p.name)
                        if p == .follow, m.on.contains(.follow), m.follows.contains(where: { !$0.fresh.isEmpty }) { Dot() }
                    }
                    .foregroundStyle(on ? Tone.ink : Tone.quiet).frame(minHeight: 30)
                    .overlay(alignment: .bottom) { if on { Rectangle().fill(Tone.ink).frame(height: 1.5) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 14).padding(.bottom, 20)
    }

    private func toast(_ text: String, undo: Bool) -> some View {
        HStack(spacing: 10) {
            Text(text).font(.system(size: 13)).lineLimit(1)
            if undo { Choice(L("Undo", "Hoàn tác")) { m.undo() } }
        }
        .padding(.leading, 14).padding(.trailing, undo ? 5 : 14).frame(minHeight: 38)
        .background(Tone.solid, in: Capsule()).overlay(Capsule().strokeBorder(Tone.line))
        .padding(.horizontal, 24)
    }

    // MARK: Weather

    /// The weather cannot be trusted now: read long ago, or the last try did not get through.
    private var skyGone: Bool { m.on.contains(.weather) && !m.reading.contains(.weather) && (m.lost.contains(.weather) || m.weather?.old(m.now) == true) }
    private func turnSky() { withAnimation(still ? nil : .easeOut(duration: 0.2)) { m.sky.toggle() } }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let w = m.weather { reading(w) }
                else if m.needsCity {
                    Button { m.go(.city) } label: {
                        HStack(spacing: 12) { cloud; Text(L("Pick a city", "Chọn thành phố")).font(.system(size: 15)); Spacer(minLength: 0); chevron("chevron.right") }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                else if m.lost.contains(.weather), !m.reading.contains(.weather) { HStack(spacing: 12) { cloud; Lost(at: nil) { m.retry() } } }
                else {
                    HStack(spacing: 12) { Circle().fill(Tone.pill).frame(width: 40, height: 40); Blank(width: 54, height: 30); Blank(width: 130, height: 14) }
                        .accessibilityElement().accessibilityLabel(L("Reading the weather", "Đang đọc thời tiết"))
                }
            }
            .frame(height: 68)
            if m.sky, let w = m.weather { SkyMore(weather: w, now: m.now, tall: 36) { m.go(.city) }.padding(.bottom, 10).transition(.opacity) }
            Rectangle().fill(Tone.line).frame(height: 1)
        }
        .padding(.horizontal, 30).padding(.top, 4)
    }

    private func reading(_ w: Weather) -> some View {
        let old = w.old(m.now) || m.lost.contains(.weather)
        return HStack(spacing: 12) {
            Button(action: turnSky) {
                HStack(spacing: 12) {
                    SkyArt(code: w.code, daylight: w.daylight, size: 44).padding(.leading, -4)   // its cloud starts where the titles do
                    Text(Weather.degrees(w.temp)).font(.system(size: 36, weight: .light)).tracking(-0.7).monospacedDigit().foregroundStyle(old ? Tone.quiet : Tone.ink).fixedSize()
                    if !skyGone {
                        Text(old ? L("Reading…", "Đang đọc…") : w.line(m.now)).font(.system(size: 15)).lineLimit(1)
                        Spacer(minLength: 0); chevron(m.sky ? "chevron.up" : "chevron.down")
                    }
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(m.sky ? L("Open", "Đang mở") : L("Closed", "Đang đóng"))
            // Its own button, so it stands beside the strip's and not in it.
            if skyGone {
                Lost(at: w.at) { m.retry() }
                Button(action: turnSky) { HStack { Spacer(minLength: 0); chevron(m.sky ? "chevron.up" : "chevron.down") }.frame(maxHeight: .infinity).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityHidden(true)
            }
        }
        .hint(m.sky ? L("Close", "Thu gọn") : L("Rain by the hour and the next days", "Mưa theo giờ và các ngày tới"))
    }
    private var cloud: some View { Image(systemName: "cloud").font(.system(size: 24, weight: .light)).foregroundStyle(Tone.quiet).frame(width: 40).accessibilityHidden(true) }
    private func chevron(_ name: String) -> some View { Image(systemName: name).font(.system(size: 11, weight: .medium)).foregroundStyle(Tone.quiet).accessibilityHidden(true) }

    private var cities: some View {
        let now = BuddyOutside.city
        return VStack(alignment: .leading, spacing: 0) {
            back(now != nil ? L("City", "Thành phố") : L("Which city?", "Bạn ở thành phố nào?"))
            field(L("Another city…", "Thành phố khác…"), go: L("Find", "Tìm")) { m.findCity() }.padding(.bottom, 10)
            if Lang.current == .vi {
                Reach {
                    VStack(spacing: 0) {
                        ForEach(City.vietnam, id: \.name) { c in
                            Button { m.pick(c) } label: {
                                HStack { Text(c.name).font(.system(size: 15)); Spacer(); if c == now { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true) } }
                                    .frame(minHeight: 40).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(c == now ? .isSelected : [])
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: News

    private var news: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Said once: with the weather gone too, the strip says it.
            if m.lost.contains(.news), !m.reading.contains(.news), !skyGone {
                Lost(at: m.news?.at) { m.load(.news) }.frame(maxWidth: .infinity, maxHeight: m.news == nil ? .infinity : nil, alignment: m.news == nil ? .center : .leading).padding(.bottom, 12)
            }
            if let n = m.news {
                Reach { VStack(spacing: 20) { ForEach(n.items.prefix(5), id: \.link) { h in Title(headline: h, over: h.from(m.now)) { m.read(h) } } }.padding(.vertical, 2) }
            } else if m.reading.contains(.news) {
                VStack(alignment: .leading, spacing: 26) { ForEach(0..<5, id: \.self) { i in VStack(alignment: .leading, spacing: 9) { Blank(width: 90, height: 10); Blank(width: [320, 250, 290, 220, 300][i], height: 14) } } }
                    .padding(.top, 4).accessibilityElement().accessibilityLabel(L("Reading the news", "Đang đọc tin"))
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Following

    private var topics: some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.lost.contains(.follow), !m.reading.contains(.follow), !skyGone { Lost(at: m.follows.compactMap(\.readAt).max()) { m.load(.follow) }.padding(.bottom, 8) }
            Reach {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(m.follows, id: \.url) { f in TopicRow(follow: f, now: m.now) { m.go(.topic(f.url)) } }
                    if m.follows.count < Follow.most { Quiet(L("Add", "Thêm"), icon: "plus") { m.go(.add) }.padding(.top, 8) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func topic(_ f: Follow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            back(f.name)
            if f.latest.isEmpty { Text(L("Nothing to read yet.", "Chưa có tin nào.")).foregroundStyle(Tone.quiet); Spacer(minLength: 0) }
            else {
                // Four, or everything that is new.
                let show = f.latest.prefix(max(4, f.latest.lastIndex { m.fresh.contains($0.id) }.map { $0 + 1 } ?? 0))
                Reach { VStack(spacing: 20) { ForEach(show, id: \.id) { h in Title(headline: h, over: h.from(m.now), new: m.fresh.contains(h.id)) { m.read(h) } } }.padding(.vertical, 2) }
            }
            Quiet(L("Stop following", "Bỏ theo dõi")) { m.stop(f) }.padding(.top, 10)
        }
    }

    private var adding: some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.follows.isEmpty { Text(L("What do you want to follow?", "Bạn muốn theo dõi gì?")).font(.system(size: 17)).padding(.bottom, 14) } else { back(L("Follow something", "Theo dõi thêm")) }
            field(L("E.g. Gold price, a feed link, ollama/ollama", "VD: Giá vàng, link RSS, ollama/ollama"), go: L("Follow", "Theo dõi")) { m.add(m.draft) }
            HStack(spacing: 8) {
                ForEach(Follow.examples.filter { Follow.named($0, in: m.follows) == nil }, id: \.self) { e in Choice(e) { m.add(e) } }
            }
            .padding(.top, 14).disabled(m.trying)
            Text(OutsidePart.follow.told).font(.system(size: 12)).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
            Spacer(minLength: 0)
        }
    }

    // MARK: Parts

    private func back(_ title: String) -> some View {
        Button { m.go(.home) } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                Text(title).font(.system(size: 17)).lineLimit(1)
            }
            .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.bottom, 14)
        .accessibilityLabel(L("Back from \(title)", "Quay lại từ \(title)"))
    }

    private func field(_ example: String, go: String, _ done: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField(example, text: $m.draft, prompt: Text(example).foregroundStyle(Tone.quiet)).textFieldStyle(.plain).font(.system(size: 14))
                    .focused($typing).onSubmit(done).onAppear { typing = true }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(Tone.body, in: RoundedRectangle(cornerRadius: BuddyTheme.now.button, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: BuddyTheme.now.button, style: .continuous).strokeBorder(m.trouble != nil ? Tone.warn : typing ? Tone.accent : Tone.line))
                if !m.draft.isEmpty { Choice(m.trying ? L("Looking…", "Đang tìm…") : go, main: true, action: done).disabled(m.trying) }
            }
            if let t = m.trouble { Text(t).font(.system(size: 12)).foregroundStyle(Tone.warn).fixedSize(horizontal: false, vertical: true) }
        }
    }

    /// Off: what each does, who learns what, and its switch.
    private func switches(_ parts: [OutsidePart]) -> some View {
        VStack(spacing: 26) {
            ForEach(parts, id: \.self) { p in
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(.system(size: 16))
                        Text(p.told).font(.system(size: 12)).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Toggle(p.name, isOn: Binding(get: { m.on.contains(p) }, set: { if $0 { m.turnOn(p) } })).toggleStyle(.switch).tint(Tone.ok).labelsHidden()
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct TopicRow: View {
    var follow: Follow, now: Double, action: () -> Void
    @State private var near = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Text(follow.name).font(.system(size: 16)).lineLimit(1).foregroundStyle(near ? Tone.accent : Tone.ink)
                if !follow.fresh.isEmpty { Dot() }   // after the name, so the names stay in one line
                Spacer(minLength: 8)
                if let t = follow.latest.first?.at { Text(Headline.age(t, now)).font(.system(size: 12)).foregroundStyle(Tone.quiet).fixedSize() }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { near = $0 }
    }
}

// MARK: Three lines beside the buddy

struct PeekView: View {
    static let width: CGFloat = 340
    @ObservedObject var m: BriefModel

    var body: some View {
        let parts = OutsidePart.allCases.filter(m.on.contains)
        VStack(spacing: 0) {
            ForEach(parts, id: \.self) { p in
                if p != parts.first { Rectangle().fill(Tone.line).frame(height: 1) }
                row(p)
                if m.line == p { inside(p).padding(.leading, 46).padding(.top, p == .weather ? 0 : 2).padding(.bottom, p == .weather ? 12 : 18) }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 8)
        .frame(width: Self.width).fixedSize(horizontal: false, vertical: true)
        .font(.system(size: 15)).foregroundStyle(Tone.ink)
        .buddySurface(radius: BuddyTheme.now == .compact ? 14 : 24)
        .accessibilityElement(children: .contain).accessibilityLabel(L("At a glance", "Xem nhanh"))
    }

    private func gone(_ p: OutsidePart) -> Bool { !m.reading.contains(p) && (m.lost.contains(p) || p == .weather && m.weather?.old(m.now) == true) }
    private func readAt(_ p: OutsidePart) -> Double? { switch p { case .weather: m.weather?.at; case .news: m.news?.at; case .follow: m.follows.compactMap(\.readAt).max() } }

    private func row(_ p: OutsidePart) -> some View {
        Button { m.line = m.line == p ? nil : p } label: {
            HStack(spacing: 12) {
                Group {
                    if p == .weather, let w = m.weather { SkyArt(code: w.code, daylight: w.daylight, size: 34) }
                    else { Image(systemName: p == .weather ? "cloud.sun" : p == .news ? "newspaper" : "magnifyingglass").font(.system(size: 17, weight: .light)).foregroundStyle(Tone.quiet).accessibilityHidden(true) }
                }
                .frame(width: 34)
                if p == .weather, let w = m.weather {
                    Text(Weather.degrees(w.temp)).font(.system(size: 28, weight: .light)).tracking(-0.5).monospacedDigit().foregroundStyle(gone(p) ? Tone.quiet : Tone.ink).fixedSize()
                }
                Text(gone(p) ? Lost.words(readAt(p)) : words(p)).lineLimit(1).truncationMode(.tail).foregroundStyle(gone(p) ? Tone.warn : Tone.ink)
                Spacer(minLength: 0)
                if p == .follow, m.follows.contains(where: { !$0.fresh.isEmpty }) { Dot() }
            }
            .frame(minHeight: 62).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(m.line == p ? L("Open", "Đang mở") : L("Closed", "Đang đóng"))
    }

    private func words(_ p: OutsidePart) -> String {
        switch p {
        case .weather: m.weather?.line(m.now) ?? (BuddyOutside.city == nil ? L("Pick a city", "Chọn thành phố") : L("Reading…", "Đang đọc…"))
        // Open, the title is in the list: said twice it would only be cut twice.
        case .news: m.line == .news ? L("Latest news", "Tin mới nhất") : m.news?.items.first?.title ?? L("Reading…", "Đang đọc…")
        case .follow: Follow.line(m.follows)
        }
    }

    @ViewBuilder private func inside(_ p: OutsidePart) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            if gone(p) { Button { m.load(p) } label: { Text(L("Try again", "Thử lại")).font(.system(size: 13)).underline().frame(minHeight: 24).contentShape(Rectangle()) }.buttonStyle(.plain) }
            switch p {
            case .weather:
                if let w = m.weather { SkyMore(weather: w, now: m.now, tall: 28)
                } else if BuddyOutside.city == nil { more(p, L("Pick a city", "Chọn thành phố")) }
            case .news:
                ForEach((m.news?.items ?? []).prefix(4), id: \.link) { h in Title(headline: h, over: h.from(m.now), size: 14) { m.read(h) } }
                if m.news == nil, m.reading.contains(p) { ForEach([230.0, 180, 210], id: \.self) { Blank(width: $0) } }
                else { more(p, L("Open the brief", "Mở bản tin")) }
            case .follow:
                ForEach(Follow.tops(m.follows, most: 4), id: \.follow.url) { t in
                    Title(headline: t.top, over: t.top.from(m.now, about: t.follow.name), new: !t.follow.fresh.isEmpty, size: 14) { m.read(t.top, of: t.follow) }
                }
                more(p, m.follows.isEmpty ? L("Pick something to follow", "Chọn chủ đề") : L("See all", "Xem tất cả"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func more(_ p: OutsidePart, _ title: String) -> some View { Quiet(title, icon: "arrow.right") { m.openTab(p) } }
}
