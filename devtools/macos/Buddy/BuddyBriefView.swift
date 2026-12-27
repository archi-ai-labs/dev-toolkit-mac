import SwiftUI

// How the Brief tab and the lines in the chat look: few words, nothing in boxes. In the tab the weather is one strip that is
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
    /// Taller only in a test picture, to draw a list to its end.
    var height = ChatPanel.size.height
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 0) {
            TabsBar(now: .brief) { m.close() }
            if m.on.contains(.weather), m.page != .city, !m.picking { strip }
            screen
                .padding(.horizontal, 30).padding(.top, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let t = m.toast { toast(t.text, undo: t.undo != nil) }
            nav
        }
        .frame(width: ChatPanel.size.width, height: height)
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
            case .news: if m.page == .choose { choosing } else if m.page == .papers { papers } else { news }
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
            Button { m.go(.choose) } label: {
                HStack(spacing: 5) { Text(m.choice.line).font(.system(size: 13)).lineLimit(1); chevron("chevron.down") }.frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.top, -8).padding(.bottom, 8)
            .hint(L("Pick papers and topics", "Chọn báo và chủ đề")).accessibilityHint(L("Pick papers and topics", "Chọn báo và chủ đề"))
            // Said once: with the weather gone too, the strip says it.
            if m.lost.contains(.news), !m.reading.contains(.news), !skyGone {
                Lost(at: m.news?.at) { m.load(.news) }.frame(maxWidth: .infinity, maxHeight: m.news == nil ? .infinity : nil, alignment: m.news == nil ? .center : .leading).padding(.bottom, 12)
            }
            if let n = m.news, n.items.isEmpty {
                Text(L("Nothing new on this in the last three days.", "Ba ngày qua chưa có tin nào về mục này.")).fixedSize(horizontal: false, vertical: true)
                if !m.choice.topics.isEmpty { Quiet(L("See all topics", "Xem mọi chủ đề")) { m.allNews() } }
            } else if let n = m.news {
                let n = n.items, show = m.count + m.more[.news, default: 0]
                Reach {
                    Stories(items: Array(n.prefix(show)), lead: 5, papers: m.papers, now: m.now) { m.read($0) }
                    // Where the list ends is where one wants more of it, or something else in it.
                    HStack {
                        if show < n.count { more(.news, n.count - show) }
                        Spacer(minLength: 0)
                        Quiet(L("Papers and how many", "Chọn báo, số tin"), icon: "slider.horizontal.3") { m.go(.choose) }
                    }
                    .padding(.top, 10).padding(.bottom, 30)
                }
            } else if m.reading.contains(.news) {
                VStack(alignment: .leading, spacing: 26) { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.pill).frame(height: Stories.tall); ForEach(0..<3, id: \.self) { i in VStack(alignment: .leading, spacing: 9) { Blank(width: 90, height: 10); Blank(width: [320, 250, 290, 220, 300][i], height: 14) } } }
                    .accessibilityElement().accessibilityLabel(L("Reading the news", "Đang đọc tin"))
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func more(_ p: OutsidePart, _ left: Int) -> some View {
        let n = min(m.count, left)
        return Quiet(L("Show \(n) more", "Xem thêm \(n) tin"), icon: "plus") { m.showMore(p) }
    }

    // MARK: The papers and topics

    private var choosing: some View {
        VStack(alignment: .leading, spacing: 0) {
            back(L("Your news", "Tin của bạn"), gap: 8)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                let ask = L("Find a paper or a topic", "Tìm báo hoặc chủ đề")
                TextField(ask, text: $m.draft, prompt: Text(ask).foregroundStyle(Tone.quiet)).textFieldStyle(.plain).focused($typing).onSubmit { m.enter() }
                if !m.draft.isEmpty {
                    Button { m.draft = ""; typing = true } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(Tone.quiet).frame(width: 28, height: 28).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel(L("Clear", "Xoá chữ đã gõ"))
                }
            }
            .padding(.leading, 12).padding(.trailing, 4).frame(height: 36)
            .background(Tone.body, in: RoundedRectangle(cornerRadius: BuddyTheme.now.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: BuddyTheme.now.button, style: .continuous).strokeBorder(typing ? Tone.accent : Tone.line))
            .onAppear { typing = true }
            troubled
            if m.draft.trimmingCharacters(in: .whitespaces).isEmpty { offered } else { found }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    @ViewBuilder private var troubled: some View {
        if let t = m.trouble { Text(t).font(.system(size: 12)).foregroundStyle(Tone.warn).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
    }

    /// A few of each: those that are on, then others.
    private var offered: some View {
        let more = NewsField.allCases.map(\.rawValue).filter { !m.shown.topics.contains($0) }
        return Reach {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(L("Headlines at first", "Số tin hiện sẵn")).font(.system(size: 13)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                    Spacer()
                    ForEach(NewsChoice.counts, id: \.self) { n in
                        let shape = RoundedRectangle(cornerRadius: BuddyTheme.now.button, style: .continuous)
                        Button { m.set(count: n) } label: {
                            Text("\(n)").font(.system(size: 14, weight: n == m.count ? .semibold : .regular)).monospacedDigit().foregroundStyle(n == m.count ? Tone.ink : Tone.quiet).frame(width: 44, height: 30)
                                .background(n == m.count ? Tone.pill : .clear, in: shape).overlay(shape.strokeBorder(n == m.count ? Tone.quiet : .clear)).contentShape(shape)
                        }
                        .buttonStyle(.plain).accessibilityLabel(L("\(n) headlines at first", "Hiện sẵn \(n) tin")).accessibilityAddTraits(n == m.count ? .isSelected : [])
                    }
                }
                .padding(.top, 8)
                head(L("Topics", "Chủ đề"), more.isEmpty || m.allTopics ? nil : L("Show more", "Xem thêm")) { m.allTopics = true }
                tiles {
                    ForEach(m.shown.topics + (m.allTopics ? more : []), id: \.self) { t in
                        Tile(name: NewsChoice.name(t), on: m.choice.topics.contains(t)) { icon(t, on: m.choice.topics.contains(t)) } action: { m.flip(topic: t) }
                    }
                }
                head(L("Papers", "Báo"), L("All \(m.papers.count) papers", "Cả \(m.papers.count) báo")) { m.go(.papers) }
                tiles {
                    ForEach(m.shown.papers.compactMap { id in m.papers.first { $0.id == id } }) { p in
                        Tile(name: p.name, on: m.choice.sources.contains(p)) { PaperLogo(paper: p) } action: { m.flip(paper: p) }
                    }
                }
            }
            .padding(.bottom, 4)
        }
        .padding(.top, 8)
    }
    private func head(_ title: String, _ more: String?, _ go: @escaping () -> Void) -> some View {
        HStack { Text(title).font(.system(size: 13)).foregroundStyle(Tone.quiet).accessibilityAddTraits(.isHeader); Spacer(); if let more { Quiet(more, action: go) } }.frame(minHeight: 28).padding(.top, 8).padding(.bottom, 6)
    }
    private func tiles<C: View>(@ViewBuilder _ c: () -> C) -> some View { LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8, content: c) }
    private func icon(_ topic: String, on: Bool) -> some View {
        Image(systemName: NewsChoice.icon(topic)).font(.system(size: 14)).foregroundStyle(on ? Tone.accent : Tone.quiet).frame(width: 20).accessibilityHidden(true)
    }

    private var found: some View {
        let f = m.found
        return Reach {
            VStack(spacing: 0) {
                ForEach(f.topics, id: \.self) { t in let on = m.choice.topics.contains(t); SwitchRow(name: NewsChoice.name(t), note: L("topic", "chủ đề"), on: on) { icon(t, on: on) } action: { m.flip(topic: t) } }
                ForEach(f.sources) { p in SwitchRow(name: p.name, note: L("paper", "báo"), on: m.choice.sources.contains(p)) { PaperLogo(paper: p) } action: { m.flip(paper: p) } }
                if let a = f.add {
                    Button { m.take(a) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.quiet).frame(width: 20).accessibilityHidden(true)
                            Group { switch a { case .word(let w): Text(L("Add the topic “\(w)”", "Thêm chủ đề “\(w)”")); case .link: Text(m.trying ? L("Reading it…", "Đang đọc thử…") : L("Add the paper at this link", "Thêm báo từ link này")) } }.font(.system(size: 15)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(m.trying)
                } else if f.topics.isEmpty, f.sources.isEmpty {
                    Text(L("Type a topic, a paper, or a feed's https link.", "Gõ một chủ đề, tên báo, hoặc link RSS.")).font(.system(size: 13)).foregroundStyle(Tone.quiet).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                }
            }
        }
        .padding(.top, 8)
    }

    /// Every paper, by kind, each with its switch. One that did not answer says so here.
    private var papers: some View {
        VStack(alignment: .leading, spacing: 0) {
            back(L("Papers", "Các báo"), to: .choose, gap: 2)
            troubled
            Reach {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(NewsSource.Kind.allCases, id: \.self) { k in group(k.name, m.papers.filter { $0.kind == k && !mine($0) }) }
                    group(L("Added by you", "Bạn thêm"), m.papers.filter(mine))
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private func mine(_ p: NewsSource) -> Bool { p.id.contains("://") }
    @ViewBuilder private func group(_ title: String, _ list: [NewsSource]) -> some View {
        if !list.isEmpty {
            Text(title).font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.top, 12).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
            ForEach(list) { p in
                let on = m.choice.sources.contains(p), bad = on && m.news?.failed.contains(p.id) == true
                HStack(spacing: 6) {
                    SwitchRow(name: p.name, note: bad ? L("! not reached", "! chưa đọc được") : p.english && Lang.current == .vi ? "tiếng Anh" : "", bad: bad, on: on) { PaperLogo(paper: p) } action: { m.flip(paper: p) }
                    if mine(p) { IconButton("minus.circle", L("Remove \(p.name)", "Bỏ \(p.name)")) { m.forget(p) } }
                }
            }
        }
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
            AgentFollowChanges().padding(.horizontal, -16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func topic(_ f: Follow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            back(f.name)
            if f.latest.isEmpty { Text(L("Nothing to read yet.", "Chưa có tin nào.")).foregroundStyle(Tone.quiet); Spacer(minLength: 0) }
            else {
                let page = f.page(m.fresh, count: m.count), show = page.first + m.more[.follow, default: 0]
                Reach {
                    Stories(items: Array(page.all.prefix(show)), lead: page.first, papers: m.papers, now: m.now, follow: f, new: m.fresh) { m.read($0) }
                    if show < page.all.count { more(.follow, page.all.count - show).padding(.top, 10).padding(.bottom, 30) }
                }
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

    private func back(_ title: String, to: BriefModel.Page = .home, gap: CGFloat = 14) -> some View {
        Button { m.go(to) } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                Text(title).font(.system(size: 17)).lineLimit(1)
            }
            .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.bottom, gap)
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

/// The headlines with their pictures: the first that has one is large and leads, the rest have it small at the end.
private struct Stories: View {
    static let tall: CGFloat = 148
    /// `lead`: the large picture is one of the first few, so it stays the same one when more is shown.
    var items: [Headline], lead: Int, papers: [NewsSource], now: Double, follow: Follow? = nil, new: Set<String> = [], read: (Headline) -> Void
    @ObservedObject private var pics = NewsPictures.shared
    private func has(_ h: Headline, _ size: PictureSize) -> Bool { h.image.map { !pics.failed.contains(NewsPictures.key($0, size)) } ?? false }
    var body: some View {
        let lead = items.prefix(lead).first { has($0, .large) }
        // Lazy: a picture is asked for when its row comes into view.
        LazyVStack(spacing: 16) {
            if let lead { story(lead, big: true) }
            ForEach(items.filter { $0.link != lead?.link }, id: \.link) { story($0, big: false) }
        }
        .padding(.bottom, 2)
    }
    private func story(_ h: Headline, big: Bool) -> some View {
        Story(headline: h, paper: NewsSource.of(h, in: papers, follow: follow), now: now, big: big, new: new.contains(h.id)) { read(h) }
    }
}
private struct Story: View {
    var headline: Headline, paper: NewsSource, now: Double, big: Bool, new: Bool, action: () -> Void
    @ObservedObject private var pics = NewsPictures.shared
    @State private var near = false
    var body: some View {
        let size: PictureSize = big ? .large : .small, image = headline.image.flatMap { pics.failed.contains(NewsPictures.key($0, size)) ? nil : $0 }
        Button(action: action) {
            Group {
                if big, let image { VStack(alignment: .leading, spacing: 10) { Picture(url: image, size: size).frame(maxWidth: .infinity).frame(height: Stories.tall).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)); words } }
                else { HStack(spacing: 14) { words; if let image { Picture(url: image, size: size).frame(width: 76, height: 57).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) } } }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { near = $0 }
        .accessibilityHint(L("Opens in the browser", "Mở trong trình duyệt"))
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                PaperLogo(paper: paper, size: 14)
                if new { Dot() }
                Text(headline.from(now)).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineLimit(1)
            }
            Text(headline.title).font(.system(size: 15)).lineSpacing(2).lineLimit(2).multilineTextAlignment(.leading).foregroundStyle(near ? Tone.accent : Tone.ink).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A picture filling the room it is given. The room is kept while it is on its way, so the words do not jump.
private struct Picture: View {
    var url: String, size: PictureSize
    @ObservedObject private var pics = NewsPictures.shared
    var body: some View {
        Tone.pill.overlay { if let i = pics.ready[NewsPictures.key(url, size)] { Image(nsImage: i).resizable().interpolation(.high).scaledToFill() } }
            .accessibilityHidden(true).onAppear { pics.want(url, size) }.onChange(of: url) { pics.want(url, size) }
    }
}

/// What stands before something followed: its latest picture, a project's owner, a feed's logo; a word without one has its sign.
private struct FollowMark: View {
    static let side: CGFloat = 44
    var follow: Follow
    @ObservedObject private var pics = NewsPictures.shared
    var body: some View {
        let image = follow.pictures.first { !pics.failed.contains(NewsPictures.key($0, .small)) }
        Group {
            if let image { Picture(url: image, size: .small) }
            else if follow.kind == .repo { PaperLogo(paper: follow.source, size: Self.side) }
            else { Tone.pill.overlay { if follow.kind == .feed { PaperLogo(paper: follow.source, size: 24) } else { Image(systemName: follow.icon).font(.system(size: 17, weight: .light)).foregroundStyle(Tone.quiet) } } }
        }
        .frame(width: Self.side, height: Self.side).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
    }
}

/// One to pick: what it looks like, its name, a check when it is on.
private struct Tile<Mark: View>: View {
    var name: String, on: Bool
    @ViewBuilder var mark: () -> Mark
    var action: () -> Void
    @State private var near = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BuddyTheme.now.button, style: .continuous)
        Button(action: action) {
            HStack(spacing: 9) {
                mark()
                Text(name).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true) }
            }
            .padding(.horizontal, 11).frame(height: 40)
            .background(on ? Tone.pill : .clear, in: shape).overlay(shape.strokeBorder(near ? Tone.quiet : Tone.line)).contentShape(shape)
        }
        .buttonStyle(.plain).onHover { near = $0 }.accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A row that is a switch: pressed anywhere.
private struct SwitchRow<Mark: View>: View {
    var name: String, note = "", bad = false, on: Bool
    @ViewBuilder var mark: () -> Mark
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                mark()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).font(.system(size: 15)).lineLimit(1)
                    if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(bad ? Tone.warn : Tone.quiet).fixedSize() }
                }
                Spacer(minLength: 0)
                Toggle("", isOn: .constant(on)).toggleStyle(.switch).controlSize(.small).tint(Tone.ok).labelsHidden().allowsHitTesting(false).focusable(false).accessibilityHidden(true)
            }
            .frame(minHeight: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isToggle).accessibilityValue(on ? L("On", "Bật") : L("Off", "Tắt"))
    }
}

private struct TopicRow: View {
    var follow: Follow, now: Double, action: () -> Void
    @State private var near = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                FollowMark(follow: follow).padding(.trailing, 5)
                Text(follow.name).font(.system(size: 16)).lineLimit(2).multilineTextAlignment(.leading).foregroundStyle(near ? Tone.accent : Tone.ink)
                if !follow.fresh.isEmpty { Dot() }   // after the name, so the names stay in one line
                Spacer(minLength: 8)
                if let t = follow.latest.first?.at { Text(Headline.age(t, now)).font(.system(size: 12)).foregroundStyle(Tone.quiet).fixedSize() }
            }
            .frame(minHeight: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { near = $0 }
    }
}

// MARK: At the top of the AI chat

/// The sky, the newest headline and what is new in what you follow; only the parts that are on, each opening its place in the Brief
/// tab. A line each while the chat is empty; `short`: one line for all, so the conversation has the room.
struct GlanceStrip: View {
    static let line: CGFloat = 32
    @ObservedObject var m: BriefModel
    var short: Bool

    var body: some View {
        let parts = OutsidePart.allCases.filter(m.on.contains)
        if !parts.isEmpty {
            Group {
                if short { HStack(spacing: 20) { ForEach(parts, id: \.self) { part($0) }; Spacer(minLength: 0) } }
                else { VStack(spacing: 0) { ForEach(parts, id: \.self) { part($0) } } }
            }
            .font(.system(size: 13)).padding(.horizontal, 20).padding(.bottom, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(Tone.line).frame(height: 1).padding(.horizontal, 20) }
            .accessibilityElement(children: .contain).accessibilityLabel(L("At a glance", "Xem nhanh"))
        }
    }

    private func gone(_ p: OutsidePart) -> Bool { !m.reading.contains(p) && (m.lost.contains(p) || p == .weather && m.weather?.old(m.now) == true) }

    private func part(_ p: OutsidePart) -> some View {
        Button { m.openTab(p) } label: {
            HStack(spacing: 7) {
                Group {
                    if p == .weather, let w = m.weather { SkyArt(code: w.code, daylight: w.daylight, size: 22) }
                    else { Image(systemName: p.icon).font(.system(size: 13, weight: .light)).foregroundStyle(Tone.quiet).accessibilityHidden(true) }
                }
                .frame(width: 22)
                if p == .weather, let w = m.weather { Text(Weather.degrees(w.temp)).font(.system(size: 15, weight: .medium)).monospacedDigit().foregroundStyle(gone(p) ? Tone.quiet : Tone.ink).fixedSize() }
                if let t = short ? brief(p) : words(p) { Text(t).lineLimit(1).truncationMode(.tail).foregroundStyle(gone(p) && !short ? Tone.warn : Tone.quiet) }
                if p == .follow, m.follows.contains(where: { !$0.fresh.isEmpty }) { Dot() }
                if !short { Spacer(minLength: 0) }
            }
            .frame(minHeight: Self.line).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hint(p == .weather ? L("The weather by the hour", "Thời tiết theo giờ") : p == .news ? L("The latest headlines", "Tin mới nhất") : L("What you follow", "Mục bạn theo dõi"))
        .accessibilityLabel(p.name).accessibilityValue(words(p))
    }

    private func words(_ p: OutsidePart) -> String {
        if gone(p) { return Lost.words(p == .weather ? m.weather?.at : p == .news ? m.news?.at : m.follows.compactMap(\.readAt).max()) }
        return switch p {
        case .weather: m.weather?.line(m.now) ?? (m.needsCity ? L("Pick a city", "Chọn thành phố") : L("Reading…", "Đang đọc…"))
        case .news: m.news.map { $0.items.first?.title ?? L("Nothing new", "Chưa có gì mới") } ?? L("Reading…", "Đang đọc…")
        case .follow: Follow.line(m.follows)
        }
    }
    /// A word or two; nil beside the degrees, which say enough.
    private func brief(_ p: OutsidePart) -> String? {
        switch p {
        case .weather: m.weather == nil ? p.name : nil
        case .news: L("News", "Tin")
        case .follow: Follow.unread(m.follows) ?? p.name
        }
    }
}
