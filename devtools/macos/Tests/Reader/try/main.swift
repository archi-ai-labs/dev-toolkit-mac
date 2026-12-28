// The whole app under another name (run.sh beside this folder), to try the reader.
//   --news               the app itself, open on the news
//   --pictures DIR       made-up articles, light and dark, drawn into files
//   --time LINK...       real links, timed
//   --pages DIR LINK...  real links as the paper's own page, timed; a picture of each into DIR (look, never commit)
//   --guard              what a made-up hostile page can reach, beside the same page in a plain web view
import AppKit
import Network
import SwiftUI
import WebKit
import os

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if args.count > 1, args[1] != "--news" { SecKeychainSetUserInteractionAllowed(false) }   // a test never brings up a question

/// A made-up landscape, by code.
func hills(_ w: Int, _ h: Int) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let W = CGFloat(w), H = CGFloat(h)
    let sky = CGGradient(colorsSpace: nil, colors: [CGColor(red: 0.98, green: 0.80, blue: 0.62, alpha: 1), CGColor(red: 0.45, green: 0.58, blue: 0.74, alpha: 1)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(sky, start: CGPoint(x: 0, y: H * 0.35), end: CGPoint(x: 0, y: H), options: [.drawsBeforeStartLocation])
    c.setFillColor(CGColor(red: 1, green: 0.93, blue: 0.80, alpha: 1)); c.fillEllipse(in: CGRect(x: W * 0.68, y: H * 0.52, width: H * 0.13, height: H * 0.13))
    for (i, base) in [0.50, 0.38, 0.24].enumerated() {
        let k = CGFloat(i); c.setFillColor(CGColor(red: 0.42 - k * 0.13, green: 0.52 - k * 0.13, blue: 0.60 - k * 0.15, alpha: 1)); c.move(to: .zero)
        for x in stride(from: CGFloat(0), through: W, by: 4) { c.addLine(to: CGPoint(x: x, y: H * base + sin(x / W * (5 + k * 2) + k * 2) * H * 0.06 + sin(x / W * 17 + k) * H * 0.018)) }
        c.addLine(to: CGPoint(x: W, y: 0)); c.closePath(); c.fillPath()
    }
    return c.makeImage()!
}

/// A made-up paper's page.
func paper(_ title: String) -> String {
    let p = "Sáng thứ Bảy, hơn hai trăm người có mặt ở bờ hồ từ lúc sương chưa tan. Họ mang theo cuốc, nước uống và những bó cây non vừa ươm xong."
    return """
    <!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width"><title>\(title)</title>
    <style>:root{color-scheme:light dark}body{margin:0;font:17px/1.6 Georgia,serif}header{background:#1d5c4d;color:#fff;padding:14px 24px;font:600 22px Georgia}nav{padding:10px 24px;border-bottom:1px solid #8884;font:14px -apple-system}
    main{padding:20px 24px}h1{font-size:30px;line-height:1.2;margin:0 0 12px}.pic{height:230px;border-radius:4px;background:linear-gradient(#7394bd,#facc9e 60%,#365761 60%)}main{max-width:680px;margin:auto}</style>
    <header>Báo Thử</header><nav>Thời sự &nbsp; Kinh tế &nbsp; Đời sống &nbsp; Khoa học</nav><main><h1>\(title)</h1><div class=pic></div><p>\(p)</p>
    <p>\(p)</p><p>\(p)</p></main>
    """
}

@MainActor func pictures(_ dir: URL) async {
    ReadPicture.pretend = { _ in hills(1200, 720) }
    Lang.override = .vi
    let now = Date().timeIntervalSince1970
    let list = [Headline(id: "1", title: "Làng ven hồ trồng lại mười nghìn cây sau mùa lũ", link: "https://bao.example/1", source: "Báo Thử", at: now - 1800),
                Headline(id: "2", title: "Thư viện nhỏ mở cửa đến nửa đêm", link: "https://bao.example/2", source: "Báo Thử", at: now - 3600)]
    func t(_ s: String) -> Article.Block { .text([.init(text: s)]) }
    let art = Article(title: list[0].title, lead: "Ba tháng sau trận lũ, người dân quanh hồ cùng nhau trồng lại rừng, mỗi nhà một luống.", at: now - 1800, blocks: [
        t("Sáng thứ Bảy, hơn hai trăm người có mặt ở bờ hồ từ lúc sương chưa tan. Họ mang theo cuốc, nước uống và những bó cây non vừa ươm xong."),
        .picture(.init(url: "https://bao.example/a.jpg", width: 1200, height: 720, caption: "Hồ nhìn từ sườn đồi phía đông. Ảnh: Báo Thử")),
        .text([.init(text: "Cây được chọn là loại rễ sâu, giữ đất tốt. "), .init(text: "Mỗi hộ nhận năm mươi cây", bold: true), .init(text: ", tự chăm trong hai năm đầu theo "), .init(text: "kế hoạch của xã", link: "https://bao.example/ke-hoach"), .init(text: ".")]),
        .head("Bài học từ mùa lũ trước"),
        t("Những sườn đồi còn rừng gần như không sạt. Nơi đất trống, nước kéo theo bùn xuống tận chân làng, lấp hai con đường và một cây cầu gỗ."),
        .item([.init(text: "Trồng dày ở mép nước, thưa dần lên cao.")], number: nil), .item([.init(text: "Không trồng một loại cây trên cả sườn đồi.")], number: nil),
        .quote([.init(text: "Cây lớn chậm, nhưng lũ năm nào cũng tới. Bắt đầu hôm nay vẫn hơn để sang năm.")]),
        .table([["Khu", "Số cây", "Người chăm"], ["Bờ đông", "4.200", "84 hộ"], ["Bờ tây", "5.800", "116 hộ"]]), .missing(.video),
        t("Đợt trồng tiếp theo dự kiến vào đầu xuân, khi đất đủ ẩm.")])
    func web(_ v: NSView) -> WKWebView? { v as? WKWebView ?? v.subviews.lazy.compactMap { web($0) }.first }
    func shot(_ name: String, _ size: CGSize, _ v: some View, down: CGFloat = 0, wait: Double = 0.5) async {
        let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -4000, y: 0), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = BuddyTheme.now.appearance; w.isOpaque = false; w.backgroundColor = .clear
        let h = NSHostingView(rootView: v); h.sizingOptions = []; h.frame = NSRect(origin: .zero, size: size); w.contentView = h   // never shown
        try? await Task.sleep(for: .seconds(wait))
        // A web page is drawn by another process: its own picture of itself stands in its place.
        if let w = web(h), let i = try? await w.takeSnapshot(configuration: nil), let box = w.superview { let v = NSImageView(frame: w.frame); v.image = i; v.imageScaling = .scaleAxesIndependently; box.addSubview(v); w.isHidden = true }
        if down > 0, let s = ReadScroll.find(h) { s.contentView.setBoundsOrigin(CGPoint(x: 0, y: down)); s.reflectScrolledClipView(s.contentView); try? await Task.sleep(for: .milliseconds(300)) }
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = size; h.cacheDisplay(in: h.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
        w.orderOut(nil)
    }
    let size = CGSize(width: 600, height: 760)
    for (theme, name) in [(BuddyTheme.warm, "light"), (.glass, "dark"), (.graphite, "graphite")] {
        BuddyTheme.now = theme
        let m = ReaderModel(); m.backTo = "Bản tin"; m.pretend(list, .article(art))
        await shot("article-\(name)", size, ReaderView(m: m))
        await shot("article-\(name)-below", size, ReaderView(m: m), down: 640)
        let small = CGSize(width: 440, height: 400)
        await shot("article-\(name)-narrow", small, ReaderView(m: m))
        let usual = m.step; for _ in 0..<9 { m.bigger(1) }; await shot("article-\(name)-large", size, ReaderView(m: m)); m.step = usual
        if theme == .graphite { continue }
        for (s, n) in [(ReaderModel.Stage.loading, "waiting"), (.no(.locked), "locked"), (.no(.offline), "offline")] { m.pretend(list, s); await shot("\(n)-\(name)", size, ReaderView(m: m)) }
        ReadSite.pretend = { _ in paper(list[0].title) }
        m.pretend(list, .article(art), paged: true); await shot("page-\(name)", CGSize(width: 1040, height: 760), ReaderView(m: m), wait: 2)
        await shot("page-\(name)-narrow", small, ReaderView(m: m), wait: 1)
        m.clear()
        let b = BriefModel(); b.pretend(on: [.news], weather: nil, news: list, follows: [], now: now); b.pretend(part: .news, page: .choose)
        await shot("choice-\(name)", ChatPanel.size, BriefView(m: b))
    }
    exit(0)
}

@MainActor func time(_ links: [String]) async {
    func usage() -> (mb: Double, ms: Double) {
        var r = rusage_info_v4(), tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        _ = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
        return (Double(r.ri_phys_footprint) / 1_048_576, Double(r.ri_user_time + r.ri_system_time) * Double(tb.numer) / Double(tb.denom) / 1e6)
    }
    let r = BuddyReader(), list = links.map { Headline(id: $0, title: $0, link: $0, source: "", at: nil) }
    r.spot = { _ in CGPoint(x: 80, y: 80) }
    // A window opened and closed once: what macOS keeps for any window is not the reader's.
    ReadShelf.shared.pretend("https://bao.example/0", .no(.cut))
    _ = r.open(Headline(id: "0", title: "0", link: "https://bao.example/0", source: "", at: nil), in: [], back: {})
    try? await Task.sleep(for: .seconds(1)); r.close(); try? await Task.sleep(for: .seconds(1))
    ReadHere.browser = { _ in }
    print("before: \(Int(usage().mb)) MB")
    for h in list {
        let u = usage(), t = Date()
        guard r.open(h, in: [h], back: {}) else { print("browser", h.link); continue }
        var at = -1, no = ""
        while Date().timeIntervalSince(t) < 10 {
            if case .no(let w) = r.model.stage { no = "\(w)"; break }
            if let s = ReadScroll.find(NSApp.windows.first { $0 is ReadPanel }?.contentView), let v = s.documentView as? ReadTextView, v.frame.height > 300, case .article = r.model.stage { v.displayIfNeeded(); at = Int(Date().timeIntervalSince(t) * 1000); break }
            try? await Task.sleep(for: .milliseconds(4))
        }
        try? await Task.sleep(for: .seconds(1.5))
        let e = usage()
        print(URL(string: h.link)!.host!, no.isEmpty ? "\(at) ms" : "no: \(no)", "\(Int(e.mb)) MB", "\(Int(e.ms - u.ms)) ms cpu")
    }
    r.close(); ReadShelf.shared.forget(); try? await Task.sleep(for: .seconds(2))
    print("closed: \(Int(usage().mb)) MB"); exit(0)
}

/// This app and the web view's own processes: how many, and their memory together.
func whole(_ w: WKWebView?) -> (n: Int, mb: Int) {
    func foot(_ pid: Int32) -> Double { var r = rusage_info_v4(); return withUnsafeMutablePointer(to: &r) { p in p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } } == 0 ? Double(r.ri_phys_footprint) / 1_048_576 : 0 }
    if let w { for k in ["_webProcessIdentifier", "_networkProcessIdentifier", "_gpuProcessIdentifier"] where w.responds(to: NSSelectorFromString(k)) { if let n = w.value(forKey: k) as? Int32, n > 0 { helpers.insert(n) } } }
    let live = helpers.filter { kill($0, 0) == 0 || errno == EPERM }
    return (live.count + 1, Int(([getpid()] + live).reduce(0) { $0 + foot($1) }))
}
nonisolated(unsafe) var helpers: Set<Int32> = []

@MainActor func pages(_ dir: URL, _ links: [String]) async {
    // Hardly seen, and never given a key or a click: somebody may be working on this Mac meanwhile.
    let m = ReaderModel(), win = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1040, height: 760), styleMask: .borderless, backing: .buffered, defer: false)
    win.alphaValue = 0.02; win.ignoresMouseEvents = true
    var out = false; ReadHere.browser = { _ in out = true }   // told, not done
    let host = NSHostingView(rootView: ReaderView(m: m)); host.sizingOptions = []; win.contentView = host; win.orderFrontRegardless()
    try? await Task.sleep(for: .seconds(1)); print("before: \(whole(nil))")
    for (i, l) in links.enumerated() {
        let h = Headline(id: l, title: l, link: l, source: "", at: nil), t = Date(); var text = "", hosts: [String] = []
        ReadSite.asked = { u, ok in hosts.append((ok ? "" : "NO:") + (u.host ?? u.absoluteString)) }
        func ms() -> Int { Int(Date().timeIntervalSince(t) * 1000) }
        out = false; m.show(h, in: [h])
        var at = -1, shown = -1, chars = 0, auto = -1
        while Date().timeIntervalSince(t) < 12 {
            if out { break }
            if text.isEmpty { if case .no(let w) = m.stage { text = "\(w)" } else if case .article = m.stage { text = "text"; m.page() } }
            if let s = m.site {
                if auto < 0 { auto = ms() }
                if s.stage == .shown, shown < 0 { shown = ms() }
                if case .failed(let w) = s.stage { text += " page failed: \(w)"; break }
                if s.stage == .shown, let n = try? await s.view?.evaluateJavaScript("[...document.querySelectorAll('p,h1,h2,h3,a')].reduce((a,p)=>a+(p.offsetHeight>0&&p.getBoundingClientRect().top<innerHeight*3?p.innerText.length:0),0)") as? Int { chars = n; if n > 300 { at = ms(); break } }
            }
            try? await Task.sleep(for: .milliseconds(15))
        }
        try? await Task.sleep(for: .seconds(3))
        let v = m.site?.view, all = whole(v), title = v?.title ?? ""
        if let p = try? await v?.takeSnapshot(configuration: nil), let d = p.tiffRepresentation.flatMap({ NSBitmapImageRep(data: $0) })?.representation(using: .png, properties: [:]) { try? d.write(to: dir.appendingPathComponent("\(i).png")) }
        print(i, URL(string: l)!.host!, "| reader said \(text) | page asked at \(auto), up at \(shown), readable at \(at) ms, \(chars) letters | \(all.n) processes \(all.mb) MB \(out ? "| TO THE BROWSER " : "")| \(hosts.joined(separator: " > ")) | \(title.prefix(60))")
    }
    weak var gone = m.site?.view
    m.clear(); ReadShelf.shared.forget()
    for s in [1, 5, 20] { try? await Task.sleep(for: .seconds(s)); print("closed, \(s) s more: \(whole(nil))", gone == nil ? "" : "VIEW STILL HERE") }
    exit(0)
}

/// Real long articles scrolled in a window that is never shown: what one frame costs, whether the page grows on the way, and how many
/// pictures are there when they come by. One frame is: move, lay out, draw what is seen at the screen's scale.
@MainActor func scroll(_ links: [String]) async {
    app.setActivationPolicy(.prohibited)
    ReadHere.browser = { _ in }
    func mb() -> Int { whole(nil).mb }
    func ms(_ t: DispatchTime) -> Double { Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6 }
    for l in links { for (way, points, pace) in [("steady", CGFloat(50), 1.0 / 60), ("fling", CGFloat(0), 1.0 / 60)] {
        ReadShelf.shared.forget()
        let h = Headline(id: l, title: l, link: l, source: "", at: nil), n = Headline(id: "n", title: "n", link: links.first { $0 != l } ?? l, source: "", at: nil)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 760), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false
        let m = ReaderModel(), host = NSHostingView(rootView: ReaderView(m: m)); host.sizingOptions = []; win.contentView = host
        let t = DispatchTime.now(); m.show(h, in: [h, n]); var s: NSScrollView?, slowest = 0.0
        while ms(t) < 10_000 { host.layoutSubtreeIfNeeded(); s = ReadScroll.find(host); if let v = s?.documentView, v.frame.height > 300 { break }; if case .no = m.stage { break }; try? await Task.sleep(for: .milliseconds(2)) }
        guard let s, let v = s.documentView as? ReadTextView else { print(URL(string: l)!.host!, "no text"); break }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.contentView.bounds.width * 2), pixelsHigh: Int(s.contentView.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: NSScreen.main?.colorSpace ?? .sRGB)!; rep.size = s.contentView.bounds.size
        func frame() -> Double { let t = DispatchTime.now(); s.reflectScrolledClipView(s.contentView); host.layoutSubtreeIfNeeded(); v.cacheDisplay(in: s.contentView.bounds, to: rep); return ms(t) }
        _ = frame(); let opened = ms(t), first = v.frame.height
        try? await Task.sleep(for: .seconds(1.2)); let settled = v.frame.height
        var costs: [Double] = [], gaps: [Double] = [], heights = Set([settled]), ready = 0, met = Set<Int>(), last = DispatchTime.now(), where_ = 0.0, was: CGFloat = -1, tall: CGFloat = 0
        let end = max(1, v.frame.height - s.contentView.bounds.height), step = points > 0 ? points : end / 60
        while s.contentView.bounds.maxY < v.frame.height - 1, costs.count < 2000 {
            let a = DispatchTime.now()
            s.contentView.setBoundsOrigin(CGPoint(x: 0, y: min(s.contentView.bounds.minY + step, v.frame.height - s.contentView.bounds.height)))
            if s.contentView.bounds.minY == was, v.frame.height == tall { break }; was = s.contentView.bounds.minY; tall = v.frame.height
            let c = frame(); costs.append(c); heights.insert(v.frame.height); if c > slowest { slowest = c; where_ = s.contentView.bounds.midY / v.frame.height }
            gaps.append(ms(last)); last = DispatchTime.now()
            // Pictures that came into view with this frame.
            if let lm = v.layoutManager, let box = v.textContainer, let store = v.textStorage {
                let r = lm.characterRange(forGlyphRange: lm.glyphRange(forBoundingRectWithoutAdditionalLayout: s.contentView.bounds.offsetBy(dx: 0, dy: -v.textContainerOrigin.y), in: box), actualGlyphRange: nil)
                store.enumerateAttribute(.attachment, in: r) { x, at, _ in if let cell = (x as? NSTextAttachment)?.attachmentCell as? ReadPictureCell, met.insert(at.location).inserted, cell.shown != nil { ready += 1 } }
            }
            let left = pace - ms(a) / 1000; if left > 0 { try? await Task.sleep(for: .seconds(left)) } else { await Task.yield() }
        }
        let c = costs.sorted()
        print(URL(string: l)!.host!, way, String(format: "| open %.0f ms | height %.0f, settled %.0f, end %.0f, %d heights | %d frames: median %.1f, worst %.0f ms at %.0f%%, longest gap %.0f, over 16.7: %d", opened, first, settled, v.frame.height, heights.count, c.count, c[c.count / 2], slowest, where_ * 100, gaps.max() ?? 0, c.filter { $0 > 16.7 }.count), "| pictures ready \(ready) of \(met.count) | \(mb()) MB")
        m.clear(); win.contentView = nil
    } }
    exit(0)
}
if let i = args.firstIndex(of: "--scroll") { Task { @MainActor in await scroll(Array(args[(i + 1)...])) }; app.run() }

/// A long made-up article in a window that is never shown: it stands still under the hand. Fails on the reader before 1.34.7.
@MainActor func still() async {
    app.setActivationPolicy(.prohibited); var bad = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    let asked = OSAllocatedUnfairLock(initialState: 0); ReadPicture.pretend = { _ in asked.withLock { $0 += 1 }; return hills(1600, 1000) }
    let words = String(repeating: "Câu chữ bịa để thử trang đọc, đủ dài để xuống dòng vài lần. ", count: 9)
    let art = Article(title: "Bài dài", at: nil, blocks: (0..<40).flatMap { i -> [Article.Block] in [.text([.init(text: "\(i). " + words)]), .picture(.init(url: "https://bao.example/\(i).jpg", width: 1600, height: 1000))] })
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 760), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false
    let m = ReaderModel(), host = NSHostingView(rootView: ReaderView(m: m)); host.sizingOptions = []; win.contentView = host
    m.pretend([Headline(id: "1", title: "Bài dài", link: "https://bao.example/1", source: "", at: nil)], .article(art)); host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded()
    guard let s = ReadScroll.find(host), let v = s.documentView as? ReadTextView, let store = v.textStorage else { print("FAIL  no text"); exit(1) }
    func cells() -> [ReadPictureCell] { var l: [ReadPictureCell] = []; store.enumerateAttribute(.attachment, in: NSRange(location: 0, length: store.length)) { x, _, _ in if let c = (x as? NSTextAttachment)?.attachmentCell as? ReadPictureCell { l.append(c) } }; return l }
    let first = v.frame.height; try? await Task.sleep(for: .seconds(1.5))
    let ahead = cells().filter { $0.shown != nil }.count; check(ahead >= 20, "pictures come ahead of the reader (\(ahead) of 40 before any scrolling)")
    var heights = Set([first]), steps = 0
    while s.contentView.bounds.maxY < v.frame.height - 1, steps < 400 { steps += 1; s.contentView.setBoundsOrigin(CGPoint(x: 0, y: min(s.contentView.bounds.minY + 400, v.frame.height - s.contentView.bounds.height))); s.reflectScrolledClipView(s.contentView); host.layoutSubtreeIfNeeded(); heights.insert(v.frame.height); try? await Task.sleep(for: .milliseconds(5)) }
    check(heights.count == 1 && first > 15_000, "the page is as long at the start as at the end (\(Int(first)), \(Int(v.frame.height)); \(heights.count) heights)")
    try? await Task.sleep(for: .seconds(1))
    let have = cells().compactMap(\.shown), held = have.reduce(0) { $0 + ($1.representations.first.map { $0.pixelsWide * $0.pixelsHigh * 4 } ?? 0) } / 1_000_000
    check(held <= 84, "what is held stays within bounds (\(held) MB, \(have.count) pictures)"); check(cells().last?.shown != nil, "and the ones in view are there")
    let room = v.textContainer!.size.width, scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
    check(have.allSatisfy { abs($0.size.width - room) < 1 && $0.representations.first?.pixelsWide == Int($0.size.width * scale) }, "each is made in the very pixels it takes")
    // Wider letters, narrower window: laid out to the end again.
    m.bigger(1); host.layoutSubtreeIfNeeded(); let large = v.frame.height; s.contentView.setBoundsOrigin(CGPoint(x: 0, y: large - s.contentView.bounds.height)); host.layoutSubtreeIfNeeded(); check(v.frame.height == large && large > first, "after ⌘+ too"); m.bigger(0)
    win.setContentSize(NSSize(width: 440, height: 760)); host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded(); let thin = v.frame.height; s.contentView.setBoundsOrigin(CGPoint(x: 0, y: thin - s.contentView.bounds.height)); host.layoutSubtreeIfNeeded(); check(v.frame.height == thin, "and in the narrowest window (\(Int(thin)))")
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}
if args.contains("--still") { Task { @MainActor in await still() }; app.run() }

/// What opening costs on this Mac alone: the article is here already, and the time runs from the press to the first drawn screen.
@MainActor func opening(_ links: [String]) async {
    app.setActivationPolicy(.prohibited); ReadHere.browser = { _ in }
    func ms(_ t: DispatchTime) -> Double { Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6 }
    var rest: [Double] = []
    func once(_ h: Headline) async -> (Double, Article)? {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 760), styleMask: .borderless, backing: .buffered, defer: false); win.isReleasedWhenClosed = false
        let m = ReaderModel(), host = NSHostingView(rootView: ReaderView(m: m)); host.sizingOptions = []; win.contentView = host; host.layoutSubtreeIfNeeded()
        let t = DispatchTime.now(); m.show(h, in: [h]); defer { m.clear(); win.contentView = nil }
        while ms(t) < 10_000 {
            host.layoutSubtreeIfNeeded()
            if case .article(let a) = m.stage, let s = ReadScroll.find(host), let v = s.documentView as? ReadTextView, v.frame.height > 300, let rep = s.contentView.bitmapImageRepForCachingDisplay(in: s.contentView.bounds) { v.cacheDisplay(in: s.contentView.bounds, to: rep); let shown = ms(t), u = DispatchTime.now(); v.whole(); rest.append(ms(u)); return (shown, a) }
            if case .no = m.stage { return nil }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return nil
    }
    for l in links {
        let h = Headline(id: l, title: l, link: l, source: "", at: nil); ReadShelf.shared.forget()
        guard let (net, a) = await once(h) else { print(URL(string: l)!.host!, "no text"); continue }
        var c: [Double] = []
        for _ in 0..<15 { ReadShelf.shared.forget(); ReadShelf.shared.pretend(l, .whole(a)); if let x = await once(h) { c.append(x.0) }; try? await Task.sleep(for: .milliseconds(150)) }
        c.sort(); print(URL(string: l)!.host!, String(format: "from the net once %.0f ms | on this Mac alone: median %.1f, worst %.1f ms, the rest of the page right after: %.1f ms", net, c[c.count / 2], c.last!, rest.sorted()[rest.count / 2])); rest = []
    }
    exit(0)
}
if let i = args.firstIndex(of: "--opening") { Task { @MainActor in await opening(Array(args[(i + 1)...])) }; app.run() }

/// Listens on this Mac and counts who comes: what no page may reach.
final class Door: @unchecked Sendable {
    let l = try! NWListener(using: .tcp, on: .any); private(set) var came: [String] = []; let q = DispatchQueue(label: "door")
    init() async {
        l.newConnectionHandler = { c in c.start(queue: self.q); c.receive(minimumIncompleteLength: 1, maximumLength: 2000) { d, _, _, _ in
            let line = String(decoding: d ?? Data(), as: UTF8.self).split(separator: "\r\n").first.map(String.init) ?? "?"; self.came.append(line)
            c.send(content: Data("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Origin: *\r\nContent-Type: text/html\r\nContent-Length: 2\r\nConnection: close\r\n\r\nhi".utf8), completion: .contentProcessed { _ in c.cancel() }) } }
        await withCheckedContinuation { k in l.stateUpdateHandler = { if case .ready = $0 { self.l.stateUpdateHandler = nil; k.resume() } }; l.start(queue: q) }
    }
    var port: UInt16 { l.port!.rawValue }
    func take() -> [String] { q.sync { defer { came = [] }; return came } }
}
@MainActor func guarded() async {
    var bad = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    let door = await Door(), n = door.port, base = URL(string: "https://bao.example/1")!
    let html = """
    <!doctype html><meta charset=utf-8><title>x</title><body><p>made up</p><input id=box value=secret>
    <img src="http://127.0.0.1:\(n)/img"><img src="http://localhost:\(n)/img-name"><img src="http://127.1:\(n)/img-short"><img src="http://2130706433:\(n)/img-number"><iframe src="http://127.0.0.1:\(n)/frame"></iframe>
    <a id=dl download=x.txt href="data:text/plain,hi">d</a><a id=home href="http://127.0.0.1:\(n)/link">h</a><a id=blank target=_blank href="http://127.0.0.1:\(n)/blank">b</a><a id=app href="x-apple.systempreferences:com.apple.preference.security">s</a><a id=mail href="mailto:a@paper.example">m</a><a id=file href="file:///etc/hosts">f</a>
    <script>var got={};
    fetch('http://127.0.0.1:\(n)/fetch').then(()=>got.fetch='yes',()=>got.fetch='no');
    try{let w=new WebSocket('ws://127.0.0.1:\(n)/ws');w.onopen=()=>got.ws='yes'}catch(e){got.ws='no'}
    fetch('file:///etc/hosts').then(()=>got.file='yes',()=>got.file='no');
    got.bridge=!!(window.webkit&&window.webkit.messageHandlers&&Object.keys(window.webkit.messageHandlers).length);
    got.popup=!!window.open('https://bao.example/pop');
    if(navigator.geolocation)navigator.geolocation.getCurrentPosition(()=>got.place='yes',e=>got.place='no');else got.place='none';
    if(navigator.mediaDevices)navigator.mediaDevices.getUserMedia({audio:true,video:true}).then(()=>got.cam='yes',e=>got.cam='no');else got.cam='none';
    try{localStorage.setItem('was','here')}catch(e){}
    </script>
    """
    let win = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false); win.ignoresMouseEvents = true   // never shown
    // The same page without the rules: shows that the knocking is real.
    let plain = WKWebView(frame: win.contentView!.bounds, configuration: { let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); return c }())
    win.contentView!.addSubview(plain); plain.loadHTMLString(html, baseURL: URL(string: "http://bao.example/1")!); try? await Task.sleep(for: .seconds(2.5))
    let knocks = Set(door.take().map { $0.split(separator: " ").dropFirst().first.map(String.init) ?? $0 }); print("      without the rules it reaches:", knocks.sorted())
    check(knocks.count >= 6, "the made-up page really knocks")
    plain.loadHTMLString(html, baseURL: base); try? await Task.sleep(for: .seconds(2.5))
    print("      and from an https page:", Set(door.take().map { $0.split(separator: " ").dropFirst().first.map(String.init) ?? $0 }).sorted())
    plain.removeFromSuperview()
    var asked: [(String, Bool)] = []
    ReadSite.pretend = { u in u.path == "/1" ? html : "<title>other</title><p>other page</p>" }; ReadSite.asked = { asked.append(($0.absoluteString, $1)) }
    let s = ReadSite(base)
    for _ in 0..<100 { if s.stage == .shown { break }; try? await Task.sleep(for: .milliseconds(50)) }
    guard let v = s.view else { print("FAIL  no view"); exit(1) }
    v.frame = win.contentView!.bounds; win.contentView!.addSubview(v); try? await Task.sleep(for: .seconds(2.5))
    let got = (try? await v.evaluateJavaScript("got")) as? [String: Any] ?? [:]; print("      the page says:", got)
    check(got["fetch"] as? String == "no" && got["ws"] as? String != "yes", "no asking, no socket"); check(got["file"] as? String == "no", "no files"); check(got["bridge"] as? Bool == false, "no message handlers of the app")
    check(got["popup"] as? Bool == false, "no window by itself"); check(got["place"] as? String != "yes" && got["cam"] as? String != "yes", "no place, camera or microphone")
    for id in ["home", "blank", "app", "mail", "file", "dl"] { _ = try? await v.evaluateJavaScript("document.getElementById('\(id)').click()"); try? await Task.sleep(for: .milliseconds(350)) }
    _ = try? await v.evaluateJavaScript("location.href='http://127.0.0.1:\(n)/script'"); try? await Task.sleep(for: .milliseconds(500))
    check(v.url == base && v.title == "x", "it stays on its page (\(v.url?.absoluteString ?? "-"))")
    check(asked.contains { $0.0.contains("/link") && !$0.1 } && asked.contains { $0.0.contains("/script") && !$0.1 }, "links and scripts to this Mac were turned away")
    check(asked.contains { $0.0.hasPrefix("x-apple") && !$0.1 } && asked.contains { $0.0.hasPrefix("mailto") && !$0.1 }, "and those that open other apps")
    let reached = door.take(); check(reached.isEmpty, "nothing of it reached this Mac \(reached)")
    check(s.stage == .shown, "and the page is still shown")
    _ = try? await v.evaluateJavaScript("document.getElementById('box').focus()"); check(await s.writing(), "knows that a box is written in"); s.leaveBox(); try? await Task.sleep(for: .milliseconds(200)); check(await !s.writing(), "and leaves it")
    s.end(); let t = ReadSite(base); try? await Task.sleep(for: .seconds(1.5))
    // The first page writes "was" at once: read before it, by a page of the same paper that writes nothing.
    ReadSite.pretend = { _ in "<title>y</title><script>var was=localStorage.getItem('was')</script>" }
    t.end(); let y = ReadSite(base); try? await Task.sleep(for: .seconds(1.5))
    let was = try? await y.view?.evaluateJavaScript("String(was)") as? String; check(was == "null", "what a page stored is gone with it (\(was ?? "?"))")
    y.end()
    // A page that keeps a key of its own: WebKit must take ours, never look in the Keychain.
    ReadSite.pretend = { _ in "<title>k</title><script>var kept='?';crypto.subtle.generateKey({name:'AES-GCM',length:256},false,['encrypt']).then(k=>{let o=indexedDB.open('d',1);o.onupgradeneeded=()=>o.result.createObjectStore('s');o.onsuccess=()=>{let t=o.result.transaction('s','readwrite');try{t.objectStore('s').put(k,'k')}catch(e){kept='refused '+e}t.oncomplete=()=>kept='yes';t.onabort=()=>kept='aborted'};o.onerror=()=>kept='no database'},e=>kept='no key '+e)</script>" }
    let k = ReadSite(base); try? await Task.sleep(for: .seconds(2)); let kept = try? await k.view?.evaluateJavaScript("kept") as? String
    check(ReadSite.keyed > 0 && kept == "yes", "a page's own key is wrapped with ours, not the Keychain's (asked \(ReadSite.keyed), \(kept ?? "?"))"); k.end()
    // The window lets go of a page: with the focus in it, asked about, and turned back to the text.
    ReadSite.pretend = { _ in "<title>z</title><input id=i>" }
    let art = Article(title: "T", at: nil, blocks: [.text([.init(text: "words")])]), hs = [Headline(id: "1", title: "T", link: "https://bao.example/1", source: "", at: nil)]
    for (name, focus, ask, panelled) in [("shown only", false, false, false), ("with the focus", true, false, false), ("asked about", false, true, false), ("both", true, true, false), ("both, in the panel", true, true, true)] {
        let m = ReaderModel(), w: NSWindow = panelled ? ReadPanel() : NSWindow(contentRect: NSRect(x: 60, y: 60, width: 600, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ReaderView(m: m)); host.sizingOptions = []; w.contentView = host   // never shown
        m.pretend(hs, .article(art), paged: true); try? await Task.sleep(for: .seconds(1.2))
        weak var held = m.site?.view
        if focus { w.makeFirstResponder(m.site?.view); _ = try? await m.site?.view?.evaluateJavaScript("document.getElementById('i').focus()") }
        if ask { _ = await m.site?.writing(); m.site?.leaveBox() }
        m.turnOver(); var late = 0; while held != nil, late < 30 { late += 1; try? await Task.sleep(for: .milliseconds(100)) }
        check(held == nil, "a page is let go: \(name) (\(late * 100) ms), first responder \(type(of: w.firstResponder)), count \(held.map { CFGetRetainCount($0) } ?? 0)")
        w.orderOut(nil); w.contentView = nil
    }
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}
if args.contains("--guard") { Task { @MainActor in await guarded() }; app.run() }
if let i = args.firstIndex(of: "--pages") { Task { @MainActor in await pages(URL(fileURLWithPath: args[i + 1]), Array(args[(i + 2)...])) }; app.run() }
if let i = args.firstIndex(of: "--pictures") { Task { @MainActor in await pictures(URL(fileURLWithPath: args[i + 1])) }; app.run() }
/// The keys, the way back and what stays in place, pressed from inside with made-up articles.
@MainActor func live() async {
    var bad = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    ReadPicture.pretend = { _ in hills(600, 360) }
    let now = Date().timeIntervalSince1970
    let list = (0..<20).map { Headline(id: "\($0)", title: "Tin thử số \($0)", link: "https://bao.example/\($0)", source: "Báo Thử", at: now - Double($0) * 600) } + [Headline(id: "g", title: "Google", link: "https://news.google.com/rss/articles/x", source: "X", at: now)]
    let words = String(repeating: "Câu chữ bịa để thử trang đọc, đủ dài để xuống dòng vài lần. ", count: 8)
    func refill() { for h in list.dropLast() { ReadShelf.shared.pretend(h.link, .whole(Article(title: h.title, at: now, blocks: [.picture(.init(url: "https://bao.example/p.jpg", width: nil, height: nil))] + (0..<14).map { .text([.init(text: "\($0). " + words)]) }))) } }
    let b = BuddyBrief(BuddyOutside()), r = BuddyReader()
    b.spot = { _ in CGPoint(x: 60, y: 60) }; r.spot = { _ in CGPoint(x: 60, y: 60) }
    r.onOpen = { b.close() }; b.onOpen = { r.close() }
    b.model.openHere = { [weak b] h, all in r.open(h, in: all) { b?.resume() } }
    b.open(.news); b.model.pretend(on: [.news], weather: nil, news: list, follows: [], now: now); b.model.pretend(part: .news, count: 20)
    await wait(0.8)
    func panel(_ reader: Bool) -> NSWindow? { NSApp.windows.first { $0.isVisible && (reader ? $0 is ReadPanel : $0 is ChatPanel) } }
    func scroll(_ v: NSView?) -> NSScrollView? { guard let v else { return nil }; if let s = v as? NSScrollView { return s }; return v.subviews.lazy.compactMap { scroll($0) }.first }
    func press(_ code: UInt16, _ s: String = "", _ mods: NSEvent.ModifierFlags = []) async {
        guard let w = panel(true) else { return }
        NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!, atStart: false)
        await wait(0.35)
    }
    func web() -> ReadWebView? { r.model.site?.view }
    ReadSite.pretend = { _ in "<title>Tin</title><p>Trang bịa</p><input>" }
    func text() -> ReadTextView? { ReadScroll.find(panel(true)?.contentView)?.documentView as? ReadTextView }
    let s = scroll(panel(false)?.contentView)
    s?.contentView.setBoundsOrigin(CGPoint(x: 0, y: 500)); await wait(0.3)
    let y = s?.contentView.bounds.minY ?? -1
    refill(); b.model.read(list[8], in: list); await wait(0.6)
    check(panel(true)?.isKeyWindow == true && panel(false) == nil, "the reader stands in for the list and has the keyboard")
    check(text()?.string.hasPrefix("Tin thử số 8") == true, "with the article that was pressed")
    check(r.model.list.count == 21, "every headline can be read here (\(r.model.list.count))")
    check(r.model.site == nil, "as text: no web view was made")
    let shape = panel(true)?.frame, tall = text()?.frame.height ?? 0
    await press(49, " "); await wait(0.2)
    let down = ReadScroll.find(panel(true)?.contentView)?.contentView.bounds.minY ?? 0
    check(down > 300, "space goes a page on (\(Int(down)))")
    /// Which letter is at the top of what is seen.
    func top() -> Int { guard let v = text(), let s = v.enclosingScrollView else { return -1 }; return v.characterIndexForInsertion(at: CGPoint(x: v.textContainerInset.width + 4, y: s.contentView.bounds.minY + 14)) }
    let before = top()
    await press(24, "+", .command)
    let after = top()
    check(r.model.step == ReadText.usual + 1 && (text()?.frame.height ?? 0) > tall, "⌘+ makes the letters larger")
    check(before > 200 && abs(before - after) < 140, "and the same words stay at the top (\(before), \(after))")
    await press(27, "-", .command); await press(27, "-", .command); check(r.model.step == ReadText.usual - 1, "⌘− smaller"); await press(29, "0", .command); check(r.model.step == ReadText.usual, "⌘0 as it was")
    await press(124); check(text()?.string.hasPrefix("Tin thử số 9") == true && (ReadScroll.find(panel(true)?.contentView)?.contentView.bounds.minY ?? 9) < 1, "→ the next, from its top")
    await press(123); await press(123); check(text()?.string.hasPrefix("Tin thử số 7") == true, "← the one before")
    let had = text()?.frame.height ?? 0
    await wait(0.4); check(text()?.frame.height == had, "a picture that comes moves nothing")
    ReadShelf.shared.pretend(list[8].link, .no(.none)); await press(124)
    await wait(1.2)
    check(r.model.stage == .no(.none) && text() == nil && r.model.site?.stage == .shown && web()?.title == "Tin", "one that cannot be drawn shows the paper's page")
    check((panel(true)?.frame.width ?? 0) >= 1000 && NSScreen.screens.contains { $0.visibleFrame.contains(panel(true)?.frame ?? .zero) }, "wider for it, and all on the screen (\(Int(panel(true)?.frame.width ?? 0)))")
    check(r.model.turns == false, "with no text to turn to")
    _ = try? await web()?.evaluateJavaScript("document.querySelector('input').focus()"); await press(124); check(r.model.at == 8, "→ while writing in the page stays"); await press(53, "\u{1B}"); check(panel(true) != nil && r.model.at == 8, "Esc first leaves the box")
    weak var old = r.model.site?.view
    await press(124); await wait(0.6); check(r.model.at == 9 && text() != nil && r.model.site == nil, "→ goes on, back to text")
    var late = 0; while old != nil, late < 50 { late += 1; await wait(0.1) }
    check(old == nil, "and the web view is let go (\(late * 100) ms later; \(old.map { CFGetRetainCount($0) } ?? 0) hold it)")
    if old != nil { let id = old?.value(forKey: "_webProcessIdentifier") as? Int32 ?? 0; print("      its process \(id): \(kill(id, 0) == 0 || errno == EPERM ? "alive" : "gone")") }
    await press(15, "r", [.command, .shift]); await wait(1.2); check(web()?.title == "Tin" && text() == nil, "⇧⌘R: the paper's page of this one"); let z = web()?.pageZoom ?? 0
    await press(24, "+", .command); check((web()?.pageZoom ?? 0) > z, "⌘+ there too"); await press(29, "0", .command)
    await press(15, "r", [.command, .shift]); await wait(0.4); check(text()?.string.hasPrefix("Tin thử số 9") == true && r.model.site == nil, "⇧⌘R again: the text"); check(shape != nil && shape == panel(true)?.frame, "and the window stands where it stood")
    await press(53, "\u{1B}"); await wait(0.3)
    let back = scroll(panel(false)?.contentView)?.contentView.bounds.minY ?? -2
    check(panel(true) == nil && panel(false)?.isKeyWindow == true && abs(back - y) < 1, "Esc: the list, where it was (\(Int(y)), \(Int(back)))")
    check(r.model.list.isEmpty, "and the reader holds nothing")
    check(r.open(list[20], in: list, back: {}), "Google News opens here"); await wait(1.2); check(r.model.site?.stage == .shown, "as a page at once"); r.close(); await wait(0.3); check(r.model.site == nil && panel(true) == nil, "closed: nothing left")
    var out: [String] = []; ReadHere.browser = { out.append($0.absoluteString) }
    b.open(.news); await wait(0.4); refill(); ReadShelf.shared.pretend(list[3].link, .no(.locked)); b.model.read(list[3], in: list); await wait(0.6)
    check(out == [list[3].link] && panel(true) == nil && panel(false) != nil, "a locked one that is pressed: the browser at once, and the list is back \(out)")
    out = []; b.model.read(list[2], in: list); await wait(0.6); await press(124); check(r.model.at == 3 && r.model.stage == .no(.locked) && r.model.site == nil && out.isEmpty && panel(true) != nil, "come by with the arrows it only says so")
    await press(36, "\r"); check(out == [list[3].link], "and Return opens the browser"); out = []; await press(31, "o", .command); check(out == [list[3].link], "so does ⌘O")
    await press(124); await press(31, "o", .command); check(out.last == list[4].link, "and ⌘O from an article: its own address"); r.close()
    let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://bao.example/")!); check(app != nil, "macOS has a browser for it (\(app?.lastPathComponent ?? "-"))")
    ReadHere.on = false; check(!r.open(list[1], in: list, back: {}), "switched to the browser: not here"); ReadHere.on = true
    print("      at the end the first web view is \(old == nil ? "gone" : "still held")")
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}

if args.contains("--live") { Task { @MainActor in await live() }; app.run() }
if let i = args.firstIndex(of: "--time") { Task { @MainActor in await time(Array(args[(i + 1)...])) }; app.run() }
let delegate = AppDelegate()
app.delegate = delegate
if args.contains("--news") { Task { @MainActor in try? await Task.sleep(for: .seconds(1.5)); delegate.buddy.openBrief(.news) } }
app.run()
