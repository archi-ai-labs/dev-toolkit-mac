// The whole app under another name (run.sh beside this folder), to try the reader.
//   --news               the app itself, open on the news
//   --pictures DIR       made-up articles, light and dark, drawn into files
//   --time LINK...       real links, timed
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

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
    func shot(_ name: String, _ size: CGSize, _ v: some View, down: CGFloat = 0) async {
        let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -4000, y: 0), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = BuddyTheme.now.appearance; w.isOpaque = false; w.backgroundColor = .clear
        let h = NSHostingView(rootView: v); h.sizingOptions = []; h.frame = NSRect(origin: .zero, size: size); w.contentView = h; w.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(500))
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
        if theme == .graphite { continue }
        for (s, n) in [(ReaderModel.Stage.loading, "waiting"), (.no(.locked), "locked"), (.no(.offline), "offline"), (.no(.cut), "cut")] { m.pretend(list, s); await shot("\(n)-\(name)", size, ReaderView(m: m)) }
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
    func text() -> ReadTextView? { ReadScroll.find(panel(true)?.contentView)?.documentView as? ReadTextView }
    let s = scroll(panel(false)?.contentView)
    s?.contentView.setBoundsOrigin(CGPoint(x: 0, y: 500)); await wait(0.3)
    let y = s?.contentView.bounds.minY ?? -1
    refill(); b.model.read(list[8], in: list); await wait(0.6)
    check(panel(true)?.isKeyWindow == true && panel(false) == nil, "the reader stands in for the list and has the keyboard")
    check(text()?.string.hasPrefix("Tin thử số 8") == true, "with the article that was pressed")
    check(r.model.list.count == 20, "headlines only a browser can open are passed over (\(r.model.list.count))")
    let shape = panel(true)?.frame.size, tall = text()?.frame.height ?? 0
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
    ReadShelf.shared.pretend(list[8].link, .no(.locked)); await press(124)
    check(r.model.stage == .no(.locked) && text() == nil, "a locked one shows no text")
    check(shape != nil && shape == panel(true)?.frame.size, "and the window keeps its size")
    await press(53, "\u{1B}"); await wait(0.3)
    let back = scroll(panel(false)?.contentView)?.contentView.bounds.minY ?? -2
    check(panel(true) == nil && panel(false)?.isKeyWindow == true && abs(back - y) < 1, "Esc: the list, where it was (\(Int(y)), \(Int(back)))")
    check(r.model.list.isEmpty, "and the reader holds nothing")
    check(!r.open(list[20], in: list, back: {}), "Google News is for the browser")
    ReadHere.on = false; check(!r.open(list[1], in: list, back: {}), "switched to the browser: not here"); ReadHere.on = true
    print(bad == 0 ? "all good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
}

if args.contains("--live") { Task { @MainActor in await live() }; app.run() }
if let i = args.firstIndex(of: "--time") { Task { @MainActor in await time(Array(args[(i + 1)...])) }; app.run() }
let delegate = AppDelegate()
app.delegate = delegate
if args.contains("--news") { Task { @MainActor in try? await Task.sleep(for: .seconds(1.5)); delegate.buddy.openBrief(.news) } }
app.run()
