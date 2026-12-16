import AppKit
import CoreGraphics
import Foundation

// Unit tests for the floating buddy: eyes, chat providers, and every safety rule of agent mode. The screen, the mouse
// and the model are fakes: nothing here captures, clicks or sends. Run by build.sh; exits non-zero on failure.

Lang.override = .vi
var passed = 0, failed = 0
func check(_ ok: Bool, _ what: String, line: UInt = #line) {
    if ok { passed += 1 } else { failed += 1; print("  SAI [dòng \(line)] \(what)") }
}

// MARK: Eyes and face

let eye = CGPoint(x: 100, y: 100), reach = CGSize(width: 10, height: 8)
check(Gaze.offset(eye: eye, cursor: eye, reach: reach) == .zero, "chuột ngay trên mắt thì nhìn thẳng")
for c in [CGPoint(x: -5000, y: 9000), CGPoint(x: 101, y: 100), CGPoint(x: 100, y: -4000)] {
    let o = Gaze.offset(eye: eye, cursor: c, reach: reach)
    check(abs(o.dx) <= reach.width && abs(o.dy) <= reach.height, "con ngươi không ra khỏi mắt \(c)")
    check(o.dx * (c.x - eye.x) >= 0 && o.dy * (c.y - eye.y) >= 0, "nhìn đúng phía \(c)")
}
check(Gaze.offset(eye: eye, cursor: CGPoint(x: 900, y: 100), reach: reach).dx > Gaze.offset(eye: eye, cursor: CGPoint(x: 150, y: 100), reach: reach).dx, "chuột xa thì liếc nhiều hơn")
check(Gaze.eased(CGVector(dx: 1, dy: 1), to: CGVector(dx: 1.01, dy: 1), 0.2) == CGVector(dx: 1.01, dy: 1), "gần tới nơi thì dừng hẳn, khỏi vẽ lại")
var f = FaceParams.of(.bored)
for _ in 0..<200 { f = f.eased(to: .of(.surprised), 0.2) }
check(f == .of(.surprised), "đổi biểu cảm rồi đứng yên")
check(Set(Mood.allCases.map { "\(FaceParams.of($0))" }).count == Mood.allCases.count, "mỗi tâm trạng một khuôn mặt")
check(IdleMood.pick(distance: 50, stillFor: 1) == .curious && IdleMood.pick(distance: 900, stillFor: 1) == .bored && IdleMood.pick(distance: 50, stillFor: 100) == .sleepy, "rảnh, tò mò, buồn ngủ")
// Thinking for long: every question opens with another act, and nothing runs out.
check(ThinkingScene.pick(after: 0.1, turn: 0) == .thinking && ThinkingScene.pick(after: 1, turn: 0) == .reading && ThinkingScene.pick(after: 1, turn: 1) == .scratching && ThinkingScene.pick(after: 1, turn: 3) == .itching, "mỗi câu hỏi mở đầu một cảnh khác")
check(ThinkingScene.pick(after: 7, turn: 0) == .scratching && ThinkingScene.pick(after: 1.5 + 18 * 100, turn: 5) == .scratching, "nghĩ lâu thì các cảnh thay phiên")
check(Beat.at(.reading, 1) == Beat.at(.reading, 2.1) && Beat.at(.reading, 2.3) != Beat.at(.reading, 1) && Beat.at(.bored, 9) == 0, "trang sách nằm yên thì không vẽ lại")
check((0..<200).allSatisfy { (0.9...5.3).contains(Beat.mouth(Double($0) / 10)) } && FaceParams.of(.talking).alive(.talking, 0.2) != FaceParams.of(.talking).alive(.talking, 0.5), "miệng mấp máy khi nói")
check(Set(BuddyCharacter.allCases.map(\.name)).count == BuddyCharacter.allCases.count, "mỗi nhân vật một tên")
for who in BuddyCharacter.allCases {
    let drawn = Mood.allCases.compactMap { BuddyArt.portrait(BuddyLook(character: who), $0)?.dataProvider?.data as Data? }
    check(drawn.count == Mood.allCases.count && Set(drawn).count == drawn.count, "\(who): mỗi tâm trạng vẽ ra một hình khác")
    check(Set(BuddyArt.tints.compactMap { BuddyArt.portrait(BuddyLook(character: who, tint: $0))?.dataProvider?.data as Data? }).count == BuddyArt.tints.count, "\(who): mỗi màu một khác")
    let art = BuddyArt.Layers(BuddyLook(character: who))
    check(art.covers(BuddyArt.middle) && !art.covers(CGPoint(x: 3, y: 160)) && !art.covers(CGPoint(x: -5, y: 50)), "\(who): bấm trúng thân, không bấm nhầm chỗ trống")
    for m in Mood.allCases where m != .sleepy {
        // Looking as far as it can, the face must stay inside the piece that is redrawn.
        for g in [CGVector(dx: 7.5, dy: 6.5), CGVector(dx: -7.5, dy: -6.5)] {
            func lit(_ part: CGRect) -> Int {
                let image = BuddyArt.picture(scale: 1, BuddyLook(character: who), part: part) { who.drawFace($0, m, who.face(m), [g, g], 0) }!
                let data = image.dataProvider!.data! as Data
                return (0..<image.height).reduce(0) { sum, y in (0..<image.width).reduce(sum) { $0 + Int(data[y * image.bytesPerRow + $1 * 4 + 3]) } }
            }
            check(abs(lit(who.faceFrame) - lit(CGRect(origin: .zero, size: BuddyArt.size))) < 40, "\(who) \(m): mặt không bị cắt")
        }
    }
    for (m, beat) in Mood.allCases.map({ ($0, 0.0) }) + [(.reading, 1.5), (.carried, 0.05), (.carried, 0.15), (.carried, 0.25), (.carried, 0.35), (.scratching, 0.1), (.scratching, 0.3), (.itching, 0.1), (.itching, 0.3)] {
        guard let image = BuddyArt.portrait(BuddyLook(character: who), m, beat: beat), let data = image.dataProvider?.data as Data? else { check(false, "vẽ được"); continue }
        let w = image.width, h = image.height, row = image.bytesPerRow
        let edge = (0..<w).map { data[$0 * 4 + 3] } + (0..<w).map { data[(h - 1) * row + $0 * 4 + 3] } + (0..<h).map { data[$0 * row + 3] } + (0..<h).map { data[$0 * row + (w - 1) * 4 + 3] }
        check(edge.allSatisfy { $0 < 60 }, "\(who) \(m): không bị cắt ở mép cửa sổ")
    }
}
check(BuddyPen.turned(0x123456, by: 0) == 0x123456 && BuddyPen.turned(0xFFFFFF, by: 90) == 0xFFFFFF, "xoay màu giữ nguyên màu gốc và màu trắng")
var blinker = Blinker(now: 0, random: { $0.lowerBound == 0 ? 1 : 3 }), shut = 0.0, at3 = 0.0
for i in 0..<600 { let b = blinker.amount(now: Double(i) / 100); shut = max(shut, b); if i == 299 { at3 = shut } }
check(at3 == 0 && shut > 0.9, "chớp mắt sau 3 giây")
let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
check(BuddyPlace.restored([200, 200], screens: screens, size: CGSize(width: 180, height: 146)) == CGPoint(x: 200, y: 200), "nhớ chỗ cũ")
check(screens[0].contains(BuddyPlace.restored([5000, 200], screens: screens, size: CGSize(width: 180, height: 146))), "màn hình cũ đã rút thì về màn chính")

// MARK: Being carried

do {
    var s = Swing(), top = 0.0
    for _ in 0..<20 { s.step(hand: 1500, dt: 1.0 / 30); top = min(top, s.angle) }
    check(top < -0.2 && s.angle < 0, "kéo sang phải thì thân bị bỏ lại phía sau")
    var over = 0.0, frames = 0
    while !s.still, frames < 300 { s.step(hand: 0, dt: 1.0 / 30); over = max(over, s.angle); frames += 1 }
    check(over > 0.03 && s.still && frames < 90, "dừng tay thì lắc qua lại rồi đứng yên hẳn trong 3 giây: \(frames)")
    var wild = Swing(), worst = 0.0
    for i in 0..<400 { wild.step(hand: i % 7 < 3 ? 90_000 : -90_000, wriggle: 0.06, dt: i % 5 == 0 ? 0.1 : 0.011); worst = max(worst, abs(wild.angle)) }
    check(worst <= Swing.limit, "lắc mạnh mấy cũng không vượt góc tối đa")
    let grip = CGVector(dx: 12, dy: 40), by = wild.shift(grip: grip), a = wild.angle
    let at = CGPoint(x: grip.dx * cos(a) - grip.dy * sin(a) + by.dx, y: grip.dx * sin(a) + grip.dy * cos(a) + by.dy)
    check(abs(at.x - grip.dx) < 1e-9 && abs(at.y - grip.dy) < 1e-9 && Swing().shift(grip: grip) == .zero, "chỗ bị nắm luôn ở dưới con trỏ")
    // Turned as far as it goes, nothing of any character leaves the window.
    for who in BuddyCharacter.allCases { for angle in [-Swing.limit, Swing.limit] { for beat in [0.1, 0.3] {
        let scale: CGFloat = 1, size = BuddyArt.size, m = BuddyArt.middle, art = BuddyArt.Layers(BuddyLook(character: who)), p = who.face(.carried).alive(.carried, beat)
        art.stir(false); art.show(.carried, p, gaze: [.zero, .zero], blink: 0, beat: beat)
        let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: m.x, y: m.y); c.rotate(by: angle); c.translateBy(x: -m.x, y: -m.y)
        c.concatenate(CATransform3DGetAffineTransform(BuddyView.tall(p.stretch)))
        art.root.render(in: c)
        let image = c.makeImage()!, data = image.dataProvider!.data! as Data
        var edge: UInt8 = 0
        for x in 0..<image.width { edge = max(edge, data[x * 4 + 3], data[(image.height - 1) * image.bytesPerRow + x * 4 + 3]) }
        for y in 0..<image.height { edge = max(edge, data[y * image.bytesPerRow + 3], data[y * image.bytesPerRow + (image.width - 1) * 4 + 3]) }
        check(edge < 60, "\(who): nghiêng hết cỡ không bị cắt \(angle)")
    } } }
}

// MARK: The strip of numbers

do {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    let now = Date(timeIntervalSince1970: 1_797_476_640)   // in December 2026
    let parts = cal.dateComponents([.hour, .minute], from: now)
    var r = BuddyReading(cpu: 12.4, ram: 61.6, battery: 18, down: 1_234_567, up: 900, diskFree: 212e9, quota: "34·61", waiting: 2)
    func row(_ i: InfoItem) -> InfoRow { InfoRow.rows([i], r, now: now, calendar: cal)[0] }
    check(row(.clock).value == String(format: "%02d:%02d", parts.hour!, parts.minute!) && row(.clock).label.hasSuffix("/12"), "giờ và ngày: \(row(.clock))")
    check(row(.cpu).value == "12%" && row(.ram).value == "62%" && row(.ram).tone == .normal, "CPU, RAM")
    check(row(.battery).tone == .warn && row(.sessions).tone == .warn && row(.sessions).value == "2", "pin yếu và phiên chờ thì báo")
    check(row(.network).value == "↓ 1.2 MB/s" && row(.network).more == "↑ 900 B/s" && row(.disk).value == "212 GB", "mạng và ổ đĩa: \(row(.network))")
    r.onAC = true; r.pressure = 2; r.quotaFresh = false
    check(row(.battery).tone == .normal && row(.ram).tone == .warn && row(.quota).tone == .dim, "cắm sạc thì thôi, RAM theo macOS, hạn mức cũ thì mờ")
    let none = InfoRow.rows(InfoItem.allCases, BuddyReading(), now: now, calendar: cal)
    check(none.dropFirst().allSatisfy { $0.value == "—" && $0.tone == .dim }, "chưa biết thì ghi gạch, không bịa số 0")
    check(InfoItem.read(nil) == InfoItem.usual && InfoItem.read(InfoItem.allCases.map(\.rawValue) + ["lạ"]).count == InfoItem.most && InfoItem.read(["ram", "cpu"]) == [.cpu, .ram], "đọc lựa chọn đã lưu")

    let area = CGRect(x: 0, y: 0, width: 1440, height: 870), corner = CGRect(x: 1252, y: 12, width: 164, height: 168), middle = CGRect(x: 600, y: 400, width: 164, height: 168), top = CGRect(x: 600, y: 700, width: 164, height: 168)
    let small = CGSize(width: 240, height: 28), bubble = CGSize(width: 272, height: 120), chat = CGSize(width: 380, height: 520)
    for b in [corner, middle, top, CGRect(x: 4, y: 300, width: 164, height: 168)] {
        let s = BesidePlace.strip(small, buddy: b, area: area), w = BesidePlace.bubble(bubble, buddy: b, strip: s, area: area)
        let c = CGRect(origin: BesidePlace.chat(chat, buddy: b, strip: s, area: area), size: chat)
        check(area.contains(s) && area.contains(w.frame) && area.contains(c), "không cái nào ra khỏi màn hình \(b)")
        check(!s.intersects(w.frame) && !s.intersects(c), "dải, bong bóng, chat không đè nhau \(b)")
    }
    check(BesidePlace.strip(small, buddy: middle, area: area).maxY < middle.minY && BesidePlace.strip(small, buddy: corner, area: area).minY > corner.maxY, "dưới chân, sát đáy thì trên đầu")
    check(BesidePlace.bubble(bubble, buddy: middle, strip: nil, area: area).tail != nil && BesidePlace.bubble(bubble, buddy: top, strip: nil, area: area).tail == nil, "sát mép trên thì đứng cạnh, không đuôi")
}

// MARK: What it says by itself

do {
    let all = Set(NewsTopic.allCases)
    func waits(_ ids: String...) -> [BuddyFacts.Session] { ids.map { .init(id: $0, title: "Phiên \($0)", open: $0 == "x" ? nil : "local_" + $0) } }
    var n = BuddyNews(), f = BuddyFacts()
    f.waiting = waits("a")
    check(n.next(f, wants: all, free: true, now: 0) == nil, "phiên đã chờ từ trước thì không nhắc")
    f.waiting = waits("a", "b")
    check(n.next(f, wants: all, free: false, now: 1) == nil, "đang bận thì chưa nói")
    let said = n.next(f, wants: all, free: true, now: 2)
    check(said?.place == .session("local_b") && said?.detail == "Phiên b", "phiên mới chờ: nói khi rảnh, mở đúng phiên")
    check(n.next(f, wants: all, free: true, now: 3) == nil, "mỗi phiên nói một lần")
    f.waiting = nil; _ = n.next(f, wants: all, free: true, now: 4); f.waiting = waits("a", "b")
    check(n.next(f, wants: all, free: true, now: 5) == nil, "mất kết nối rồi có lại thì không nhắc lại")
    f.waiting = waits("a"); _ = n.next(f, wants: all, free: true, now: 6); f.waiting = waits("a", "b")
    check(n.next(f, wants: all, free: true, now: 7) != nil, "làm tiếp rồi lại chờ thì nhắc lại")
    f.waiting = waits("a", "b", "c", "x")
    check(n.next(f, wants: all, free: true, now: 8)?.place == .sessions, "nhiều phiên thì gộp một lời")
    f.waiting = waits("q", "r"); _ = n.next(f, wants: [], free: true, now: 9)
    check(n.next(f, wants: all, free: true, now: 10) == nil, "bật lại thì không dồn lời cũ")
    f.waiting = waits("q", "r", "s"); _ = n.next(f, wants: [], free: false, now: 11)
    check(n.next(f, wants: all, free: true, now: 12) == nil, "công tắc chung tắt cũng vậy")

    f = BuddyFacts(); n = BuddyNews()
    check(n.next(f, wants: all, free: true, now: 0) == nil, "không có chuyện thì im")
    f.quotaLeft = 5 * 3600; f.troubles = [.init(key: "swap.used", title: "Swap cao", advice: "Đóng bớt app")]
    check(n.next(f, wants: all, free: true, now: 0)?.topic == .quota, "hạn mức trước")
    check(n.next(f, wants: all, free: true, now: 60) == nil, "cách nhau ít nhất 10 phút")
    check(n.next(f, wants: all, free: true, now: 700)?.detail == "Đóng bớt app", "rồi tới sức khoẻ máy")
    check(n.next(f, wants: all, free: true, now: 5000) == nil, "chuyện đã nói thì thôi")
    var later = BuddyNews(told: n.told)
    check(later.next(f, wants: all, free: true, now: 6000) == nil, "mở lại app không nói lại từ đầu")
    check(later.next(f, wants: all, free: true, now: 90_000) != nil, "vẫn còn sau một ngày thì nhắc lại")
    f = BuddyFacts(); f.memoryCritical = true; n = BuddyNews()
    check(n.next(f, wants: [.quota, .rest, .sessions], free: true, now: 0) == nil && n.next(f, wants: all, free: true, now: 0)?.place == .system, "tắt chủ đề nào thì chủ đề đó im")
    f = BuddyFacts(); f.rest = ("dot", "Đã ngồi 2 tiếng"); n = BuddyNews()
    check(n.next(f, wants: all, free: true, now: 0)?.detail == "Đã ngồi 2 tiếng" && n.next(f, wants: all, free: true, now: 1000) == nil, "nghỉ giải lao một lần")
    f.rest = nil; _ = n.next(f, wants: all, free: true, now: 2000); f.rest = ("dot", "x")
    check(n.next(f, wants: all, free: true, now: 3000) != nil, "nghỉ rồi ngồi lâu lần nữa thì nhắc lại")
    check(BuddyNews.time(1800) == "chưa tới 1 giờ" && BuddyNews.time(3 * 3600) == "3 giờ" && BuddyNews.time(3 * 86_400) == "3 ngày", "thời gian còn lại")
}

// MARK: Answers laid out

do {
    let p = BuddyText.pieces("## Cách làm\nMở **Terminal**\nrồi gõ:\n\n```bash\nls -la\n\n# xong\n```\n- một\n  - hai\n3. ba\n---\n| a | b |\n| 1 | 2 |\ncuối")
    check(p == [.heading("Cách làm"), .text("Mở **Terminal**\nrồi gõ:"), .code("ls -la\n\n# xong"), .item(mark: "•", depth: 0, "một"), .item(mark: "•", depth: 1, "hai"), .item(mark: "3.", depth: 0, "ba"), .code("| a | b |\n| 1 | 2 |"), .text("cuối")], "tách câu trả lời: \(p)")
    check(BuddyText.pieces("```swift\nlet a = 1") == [.code("let a = 1")] && BuddyText.pieces("") == [] && BuddyText.pieces("```") == [], "đang trả lời dở vẫn hiện được")
    check(BuddyText.pieces("2 * 3 = 6\n#không phải tiêu đề") == [.text("2 * 3 = 6\n#không phải tiêu đề")], "không nhận nhầm")
    let a = BuddyText.inline("**đậm** [a](https://a.vn) [b](javascript:x) [c](file:///etc)")
    check(String(a.characters) == "đậm a b c" && a.runs.compactMap(\.link).map(\.absoluteString) == ["https://a.vn"], "chỉ link web bấm được")
    check(String(BuddyText.inline("dở **dang").characters).contains("dang"), "chữ đậm viết dở")
}

// MARK: Providers

let key = "sk-test-not-real"
func body(_ r: URLRequest) -> [String: Any] { (try! JSONSerialization.jsonObject(with: r.httpBody!)) as! [String: Any] }
let talk = [ChatTurn(role: .user, text: "chào")]
for p in ChatProviders.all {
    let r = try! p.chatRequest(talk, key: key, tasks: false)
    check(r.url!.scheme == "https" && body(r)["stream"] as? Bool == true, "\(p.id) gửi qua https, trả lời từng chữ")
    check(!String(decoding: r.httpBody!, as: UTF8.self).contains(key), "\(p.id): khoá chỉ nằm ở header")
    check(body(r)["tools"] == nil && !String(decoding: r.httpBody!, as: UTF8.self).contains("image"), "\(p.id): chat không có công cụ, không có ảnh")
    check(p.read(line: ": ping") == nil && p.read(line: "data: [DONE]") == nil && p.read(line: "data: {hỏng") == nil, "\(p.id) bỏ qua dòng lạ")
    check(p.problem(status: 401, body: Data()).contains("khoá"), "\(p.id) báo khoá sai")
}
let claude = ClaudeProvider(), router = OpenRouterProvider()
let cr = try! claude.chatRequest(talk, key: key, tasks: true)
check(cr.value(forHTTPHeaderField: "x-api-key") == key && body(cr)["model"] as? String == "claude-opus-5-5", "Claude đúng header và model")
check(body(cr)["thinking"] == nil && body(cr)["temperature"] == nil && (body(cr)["output_config"] as? [String: Any])?["effort"] != nil, "Claude: không gửi tham số bị từ chối")
check(claude.read(line: #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Chào"}}"#) == .text("Chào"), "Claude chữ")
check(claude.read(line: #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"x"}}"#) == nil, "Claude không lộ phần nghĩ")
check(claude.read(line: #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#) == .end(nil), "Claude xong")
if case .end(let s?)? = claude.read(line: #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#) { check(!s.isEmpty, "từ chối") } else { check(false, "Claude từ chối thì phải báo") }
// Each model gets only what it accepts.
for m in ClaudeModel.allCases {
    let p = ClaudeProvider(model: m), r = try! p.chatRequest(talk, key: key, tasks: true), b = body(r)
    check(b["model"] as? String == m.rawValue && (b["output_config"] as? [String: Any])?["effort"] as? String == "low" && b["thinking"] == nil, "\(m): đúng model, có mức nghĩ")
    check((b["fallbacks"] != nil) == (m != .haiku) && (r.value(forHTTPHeaderField: "anthropic-beta") != nil) == (m != .haiku), "\(m): chỉ xin model dự phòng ở nơi có")
    check(String(decoding: r.httpBody!, as: UTF8.self).contains("⋯") && p.canAct, "\(m): giao việc được")
    check(ChatProviders.find(m.rawValue).pick == m.rawValue, "\(m): nhớ đúng model đã chọn")
    check(body(try! AgentAPI.planRequest(task: "x", talk: [], key: key, model: m))["model"] as? String == m.rawValue && body(try! AgentAPI.turnRequest([], key: key, model: m))["model"] as? String == m.rawValue, "\(m): làm việc bằng model đã chọn")
}
check(ChatProviders.find("claude").pick == "claude-opus-5-5" && ChatProviders.find("openrouter").id == "openrouter" && ChatProviders.find("gone").pick == "claude-opus-5-5" && ChatProviders.find(nil).pick == "claude-opus-5-5", "lựa chọn lưu từ bản cũ vẫn dùng được")
check(Set(ChatProviders.all.map(\.pick)).count == ChatProviders.all.count, "mỗi lựa chọn một mã")
if case .failed? = claude.read(line: #"data: {"type":"error","error":{"message":"Overloaded"}}"#) { check(true, "") } else { check(false, "lỗi giữa chừng") }
check(router.read(line: #"data: {"choices":[{"delta":{"content":"Hi"},"finish_reason":null}]}"#) == .text("Hi"), "OpenRouter chữ")
check(router.read(line: #"data: {"choices":[{"delta":{"content":""},"finish_reason":"stop"}]}"#) == .end(nil), "OpenRouter xong")
check(!router.canAct && claude.canAct, "chỉ Claude làm được việc trên máy")

// MARK: Plan

let pr = try! AgentAPI.planRequest(task: "mở ghi chú", talk: talk, key: key), prText = String(decoding: pr.httpBody!, as: UTF8.self)
check(body(pr)["tools"] == nil && !prText.contains("\"image\"") && !prText.contains("computer_toolset"), "lập kế hoạch: không công cụ, không ảnh")
func planBody(_ s: String, stop: String = "end_turn") -> Data { try! JSONSerialization.data(withJSONObject: ["content": [["type": "text", "text": s]], "stop_reason": stop]) }
check(AgentAPI.readPlan(status: 200, body: planBody(#"{"ready":true,"question":"","steps":["Mở Ghi chú"," "],"apps":["Notes"]}"#)) == .plan(AgentPlan(steps: ["Mở Ghi chú"], apps: ["Notes"])), "đọc kế hoạch")
if case .question = AgentAPI.readPlan(status: 200, body: planBody(#"{"ready":true,"question":"","steps":["x"],"apps":[]}"#)) { check(true, "") } else { check(false, "kế hoạch không nêu app thì hỏi lại") }
if case .question = AgentAPI.readPlan(status: 200, body: planBody("{\"ready\":true,\"question\":\"\",\"steps\":[\(Array(repeating: "\"a\"", count: 40).joined(separator: ","))],\"apps\":[\"Notes\"]}")) { check(true, "") } else { check(false, "kế hoạch quá dài") }
if case .failed = AgentAPI.readPlan(status: 200, body: planBody("xin lỗi")) { check(true, "") } else { check(false, "kế hoạch hỏng") }
if case .failed = AgentAPI.readPlan(status: 200, body: planBody("", stop: "refusal")) { check(true, "") } else { check(false, "bị từ chối") }
let tr = body(try! AgentAPI.turnRequest([], key: key))
check((tr["tool_choice"] as? [String: Any])?["type"] as? String == "auto" && (tr["tool_choice"] as? [String: Any])?["disable_parallel_tool_use"] as? Bool == true, "mỗi lượt một thao tác")

// MARK: Keys, points, actions

check(KeyChord("super+s") == KeyChord("cmd+S".lowercased()) && KeyChord("super+s")!.mods == [.command] && KeyChord("super+s")!.code == 1, "⌘S")
check(KeyChord("Return")!.code == 36 && KeyChord("Page_Down")!.code == 121 && KeyChord("F5")!.code == 96, "phím tên riêng")
check(KeyChord("ctrl++")?.key == "=" && KeyChord("+")?.mods == [.shift] && KeyChord("A")?.mods == [.shift], "phím cần Shift")
check(KeyChord("hyper+x") == nil && KeyChord("") == nil && KeyChord("super+") == nil && KeyChord("ộ") == nil, "phím lạ bị từ chối")
let map = ScreenMap(display: CGRect(x: 1440, y: -200, width: 2560, height: 1440), image: ScreenMap.imageSize(for: CGSize(width: 2560, height: 1440)))
check(map.image == CGSize(width: 1280, height: 720), "ảnh gửi đi nhỏ lại")
check(map.point(0, 0) == CGPoint(x: 1441, y: -199) && map.point(1279, 719) == CGPoint(x: 3999, y: 1239), "điểm trên ảnh về đúng chỗ ở màn hình phụ")
check(map.point(1280, 10) == nil && map.point(-1, 10) == nil && map.point(.nan, 1) == nil, "điểm ngoài ảnh bị từ chối")
check(ScreenMap.imageSize(for: CGSize(width: 800, height: 600)) == CGSize(width: 800, height: 600), "màn nhỏ giữ nguyên")
func act(_ n: String, _ i: [String: Any], map m: ScreenMap? = map) -> AgentAction? { try? AgentAction.read(n, i, map: m, pointer: CGPoint(x: 5, y: 5)) }
check(act("left_click", ["coordinate": [0, 0]]) == .click(CGPoint(x: 1441, y: -199), .left, count: 1, []), "bấm")
check(act("left_click", ["coordinate": [0, 0]], map: nil) == nil, "chưa nhìn màn hình thì không bấm theo toạ độ")
check(act("left_click", ["coordinate": [99999, 0]]) == nil && act("left_click", ["coordinate": "0,0"]) == nil, "toạ độ sai")
check(act("scroll", ["scroll_direction": "down", "scroll_amount": 500]) == .scroll(CGPoint(x: 5, y: 5), dx: 0, dy: -30, []), "cuộn có giới hạn")
check(act("wait", ["duration": 300]) == .wait(10), "chờ tối đa 10 giây")
check(act("key", ["text": "Tab", "repeat": 999]) == .key(KeyChord("Tab")!, times: 50), "lặp phím có giới hạn")
check(act("type", ["text": String(repeating: "a", count: 3000)]) == nil && act("hold_key", ["text": "a", "duration": 9]) == nil && act("run_shell", [:]) == nil, "lệnh lạ bị từ chối")
check(AgentAction.look.acts == false && AgentAction.move(.zero).acts, "nhìn không tính là thao tác")

// MARK: Denylist

let notes = AgentTarget(app: "Ghi chú", otherNames: ["Notes"], bundle: "com.apple.Notes", role: "AXTextArea", label: "")
func target(_ app: String, _ bundle: String, role: String = "AXButton", label: String = "OK", readable: Bool = true, secure: Bool = false, def: String = "", own: Bool = false) -> AgentTarget {
    AgentTarget(app: app, otherNames: [], bundle: bundle, role: role, label: label, readable: readable, secure: secure, defaultButton: def, own: own)
}
let click = AgentAction.click(.zero, .left, count: 1, []), enter = AgentAction.key(KeyChord("Return")!, times: 1)
func judge(_ a: AgentAction, _ t: AgentTarget, apps: [String]? = nil) -> String {
    switch AgentGuard.check(a, targets: [t], apps: apps ?? [t.app]) { case .go: "go"; case .ask: "ask"; case .never: "never"; case .newApp: "app"; case .tell: "tell" }
}
check(judge(click, notes, apps: ["Notes"]) == "go" && judge(click, notes, apps: ["ghi chu"]) == "go", "app đã duyệt, tên Anh hay Việt đều nhận")
check(judge(click, notes, apps: ["Safari"]) == "app" && judge(.type("a"), notes, apps: []) == "app", "app ngoài kế hoạch phải hỏi")
for b in ["com.apple.Terminal", "com.1password.1password", "com.apple.keychainaccess", "com.apple.SecurityAgent", "com.apple.ScriptEditor2", "local.devtools.menubar"] {
    for a in [click, .type("x"), enter, .move(.zero), .scroll(.zero, dx: 0, dy: 1, []), .openApp("x")] {
        check(judge(a, target("X", b)) == "never", "cấm hẳn \(b) với \(a)")
    }
}
check(judge(.type("x"), target("Safari", "com.apple.Safari", role: "AXTextField", secure: true)) == "never" && judge(enter, target("Safari", "com.apple.Safari", secure: true)) == "never", "ô mật khẩu")
check(judge(click, target("Dev Tools", "x", own: true)) == "tell" && judge(click, target("Dock", "com.apple.dock")) == "tell", "cửa sổ của chính nó, Dock")
for w in ["Send", "Delete", "Don’t Save", "Buy now", "Gửi", "Xoá", "Xóa ghi chú", "THANH TOÁN", "Empty Trash…", "Xác nhận", "Allow"] { check(judge(click, target("A", "a.b", label: w)) == "ask", "nút “\(w)” phải hỏi") }
for w in ["Go", "Sender name", "Open", "Mở", "Tìm", "Postal code", "Mưa hôm nay"] { check(judge(click, target("A", "a.b", label: w)) == "go", "nút “\(w)” không cần hỏi") }
check(judge(click, target("A", "a.b", label: "")) == "ask" && judge(click, target("A", "a.b", role: "", readable: false)) == "ask", "nút không tên, app không đọc được")
check(judge(click, target("System Settings", "com.apple.systempreferences", label: "General")) == "ask" && judge(.scroll(.zero, dx: 0, dy: 1, []), target("System Settings", "com.apple.systempreferences")) == "go", "Cài đặt hệ thống: hỏi từng thao tác")
check(judge(enter, target("Messages", "com.apple.MobileSMS", role: "AXTextField")) == "ask" && judge(.type("chào\n"), target("Zalo", "com.vng.zalo", role: "AXTextArea")) == "ask" && judge(.type("chào"), target("Zalo", "com.vng.zalo", role: "AXTextArea")) == "go", "Return trong app nhắn tin")
check(judge(enter, notes) == "go" && judge(enter, target("A", "a.b", role: "AXTextField", def: "Delete")) == "ask", "Return bấm nút mặc định")
for k in ["super+Delete", "super+q", "super+Return", "super+shift+d", "super+space", "ctrl+super+q"] { check(judge(.key(KeyChord(k)!, times: 1), notes) == "ask", "\(k) phải hỏi") }
check(judge(.key(KeyChord("alt+space")!, times: 1), notes) == "ask", "⌥Space mở launcher")
for k in ["super+w", "super+alt+w", "super+shift+w"] { check(judge(.key(KeyChord(k)!, times: 1), notes) == "ask", "\(k) đóng cửa sổ hoặc thẻ, phải hỏi") }
check(judge(.key(KeyChord("w")!, times: 1), notes) == "go", "chữ w thường không cần hỏi")
// A Tab inside typed text moves to another control, and the space or Return after it would press that one unseen.
for t in ["a\t b", "a\t", "\t\n", "a\u{19} ", "a\u{1B}b", "a\u{03}"] { check(judge(.type(t), target("Notes", "com.apple.Notes", role: "AXTextArea")) == "tell", "ký tự điều khiển trong chữ gõ: \(t.debugDescription)") }
check(judge(.type("\tsk-ant-abcdefghijklmnopqrstu"), notes) == "never", "khoá bí mật vẫn bị cấm khi kèm Tab")
check(judge(.type("a b"), target("Notes", "com.apple.Notes", label: "Delete")) == "ask" && judge(.type("a\n"), target("Notes", "com.apple.Notes", label: "")) == "ask", "dấu cách, xuống dòng khi đang đứng ở nút")
check(judge(.type("Chào bạn, hẹn 9 giờ\nCảm ơn"), target("Notes", "com.apple.Notes", role: "AXTextArea", label: "Note")) == "go", "chữ nhiều dòng trong ô soạn thảo không cần hỏi")
AgentGuard.ownShortcuts = { [(code: 9, mods: [.command, .shift])] }
check(judge(.key(KeyChord("super+shift+v")!, times: 1), notes) == "tell" && judge(.key(KeyChord("super+v")!, times: 1), notes) == "go", "phím tắt của Dev Tools (kho chép) bị chặn")
check(String(decoding: cr.httpBody!, as: UTF8.self).contains("⋯") && !String(decoding: try! claude.chatRequest(talk, key: key, tasks: false).httpBody!, as: UTF8.self).contains("⋯"), "chỉ nhắc thẻ Giao việc khi nó có thật")
for k in ["super+n", "super+c", "Tab", "Down", "super+f"] { check(judge(.key(KeyChord(k)!, times: 1), notes) == "go", "\(k) không cần hỏi") }
check(judge(.type("4111 1111 1111 1111"), notes) == "never" && judge(.type("sk-ant-abcdefghijklmnopqrstu"), notes) == "never" && judge(.type("-----BEGIN RSA PRIVATE KEY-----"), notes) == "never", "số thẻ, khoá bí mật")
check(judge(.type("sudo rm -rf /"), notes) == "ask" && judge(.type("Gọi 0912 345 678 lúc 9 giờ"), notes) == "go", "lệnh hệ thống; chữ thường")
check(AgentGuard.check(.drag(.zero, .zero, []), targets: [notes, target("T", "com.apple.Terminal")], apps: ["Notes"]) == AgentGuard.check(click, targets: [target("T", "com.apple.Terminal")], apps: []), "kéo: đầu nào bị cấm thì cấm cả")
check({ if case .ask = AgentGuard.check(click, targets: [], apps: ["Notes"]) { true } else { false } }(), "không biết chạm vào đâu thì hỏi")

// MARK: The run

@MainActor final class FakeHands: AgentHands {
    var shots = 0, done: [AgentAction] = [], under = notes, breaks = 0, deadShots = 0
    let touch = UserTouch()
    var takeover = false
    var onPerform: () -> Void = {}
    var onCapture: () -> Void = {}
    func capture(_ p: AgentPermit) async throws -> AgentShot {
        guard p.live else { deadShots += 1; throw AgentProblem(text: "không có phép") }
        shots += 1; onCapture()
        return AgentShot(png: Data([1]), map: map)
    }
    func pointer() -> CGPoint { .zero }
    func targets(_ a: AgentAction) async -> [AgentTarget] { [under] }
    func find(app: String) -> AgentTarget? {
        ["Notes": notes, "Terminal": target("Terminal", "com.apple.Terminal"), "Safari": target("Safari", "com.apple.Safari")][app]
            ?? (app == "Ghi chú" ? notes : nil)
    }
    func perform(_ a: AgentAction) async throws {
        done.append(a); onPerform()
        if takeover { takeover = false; throw HandsOff() }
        if breaks > 0 { breaks -= 1; throw AgentProblem(text: "hỏng") }
    }
}
@MainActor final class FakeBrain: AgentBrain {
    var script: [(String, [String: Any])], seen: [[[String: Any]]] = [], loop = false, stop = "tool_use", hang = false
    init(_ s: [(String, [String: Any])]) { script = s }
    func next(_ m: [[String: Any]], within: Double) async throws -> AgentReply {
        seen.append(m)
        if hang { try await Task.sleep(for: .seconds(60)) }
        guard !script.isEmpty else { return AgentReply(content: [], stop: "end_turn") }
        let (name, input) = loop ? script[(seen.count - 1) % script.count] : script.removeFirst()
        var b: [String: Any] = ["type": "tool_use", "id": "t\(seen.count)", "name": name, "input": input]
        if ["screenshot", "left_click", "type", "key", "wait", "bogus"].contains(name) { b["toolset_name"] = "computer" }
        return AgentReply(content: [b], stop: stop)
    }
    /// Everything sent to the model, as text.
    var last: String { String(decoding: try! JSONSerialization.data(withJSONObject: seen.last!), as: UTF8.self) }
}
let plan2 = AgentPlan(steps: ["Mở", "Gõ"], apps: ["Notes"])
let tap: (String, [String: Any]) = ("left_click", ["coordinate": [10, 10]]), see: (String, [String: Any]) = ("screenshot", [:])
func stepDone(_ n: Int) -> (String, [String: Any]) { ("step_done", ["step": n, "seen": "ok"]) }
let finish: (String, [String: Any]) = ("finish", ["summary": "Xong"])

/// Runs until it ends; `answers` are given in order to whatever it asks.
@MainActor func go(_ script: [(String, [String: Any])], hands: FakeHands, brain: FakeBrain? = nil, plan: AgentPlan = plan2, answers: [AgentRun.Answer?] = [],
                   clock: @escaping () -> Double = { 0 }, prepare: (AgentRun) -> Void = { _ in }) async -> (run: AgentRun, asks: [AgentRun.Ask], brain: FakeBrain) {
    let b = brain ?? FakeBrain(script), run = AgentRun(task: "việc", plan: plan, brain: b, hands: hands, clock: clock)
    var asks: [AgentRun.Ask] = [], left = answers
    run.onChange = { [unowned run] in
        guard case .waiting(let a) = run.state else { return }
        asks.append(a)
        let shots = hands.shots, next = left.isEmpty ? nil : left.removeFirst()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            check(hands.shots == shots, "đang chờ người dùng thì không chụp")
            if let next { run.answer(next) } else { run.stop() }
        }
    }
    prepare(run)
    run.approve()
    await run.finished()
    run.onChange = {}
    return (run, asks, b)
}
@MainActor func ended(_ r: AgentRun, _ what: String) -> Bool {
    guard case .ended(let e) = r.state else { return false }
    return switch e { case .done: what == "done"; case .stopped: what == "stopped"; case .limit: what == "limit"; case .failed: what == "failed" }
}

// Before approval: nothing at all.
do {
    let h = FakeHands(), b = FakeBrain([see]), r = AgentRun(task: "x", plan: plan2, brain: b, hands: h)
    try? await Task.sleep(for: .milliseconds(30))
    check(h.shots == 0 && h.deadShots == 0 && h.done.isEmpty && b.seen.isEmpty && r.state == .ready, "chưa duyệt thì không chụp, không làm, không gửi")
    r.stop(); r.approve(); await r.finished()
    check(ended(r, "stopped") && h.shots == 0 && b.seen.isEmpty, "đã bỏ thì duyệt lại cũng không chạy")
}
// The good path.
do {
    let h = FakeHands(), x = await go([see, tap, stepDone(1), ("type", ["text": "chào"]), stepDone(2), finish], hands: h)
    check(ended(x.run, "done") && x.run.actions == 2 && x.asks.isEmpty, "chạy trọn việc, không hỏi gì")
    check(h.shots == 3 && h.deadShots == 0, "chụp lúc đầu và sau mỗi thao tác: \(h.shots)")
    check(x.brain.seen[2].last.map { "\($0)".contains("image") } == true, "sau thao tác có ảnh để kiểm")
    let r = (x.brain.seen[2].last?["content"] as? [[String: Any]])?.first
    check((r?["content"] as? [[String: Any]])?.count == 2 && r?["toolset_name"] as? String == "computer", "ảnh nằm trong kết quả của thao tác")
}
// Acting without looking, finishing early, wrong step.
do {
    let h = FakeHands(), x = await go([("type", ["text": "a"]), stepDone(1), see, stepDone(2), finish], hands: h)
    check(h.done.isEmpty && x.run.step == 0 && ended(x.run, "failed"), "chưa nhìn thì không gõ, không nhận xong bước, không kết thúc sớm")
}
// Never list: pause, and it is not carried out even after yes.
do {
    let h = FakeHands(); h.under = target("Terminal", "com.apple.Terminal")
    let x = await go([see, tap], hands: h, answers: [.yes])
    check(h.done.isEmpty && { if case .blocked? = x.asks.first { true } else { false } }(), "chạm danh sách cấm: dừng hỏi và không bao giờ làm")
}
// Ask once: yes does this one, no skips it, the next one asks again.
do {
    let h = FakeHands(); h.under = target("Notes", "com.apple.Notes", label: "Xoá")
    let x = await go([see, tap, tap], hands: h, answers: [.yes, .no])
    check(h.done.count == 1 && x.asks.count == 2 && x.brain.last.contains("did not allow"), "cho phép chỉ có tác dụng một lần: \(h.done.count) \(x.asks.count) \(x.run.state)")
}
// What was asked about is not what is there after the answer.
do {
    let h = FakeHands(); h.under = target("Notes", "com.apple.Notes", label: "Xoá")
    let x = await go([see, tap], hands: h, answers: [.yes], prepare: { r in
        let old = r.onChange
        r.onChange = { old(); if case .waiting = r.state { h.under = target("Notes", "com.apple.Notes", label: "Xoá hết") } }
    })
    check(h.done.isEmpty && x.brain.last.contains("changed"), "màn hình đổi trong lúc chờ thì không bấm")
}
// Another app.
do {
    let h = FakeHands(); h.under = target("Safari", "com.apple.Safari", role: "AXLink", label: "Tin")
    var x = await go([see, tap, tap], hands: h, answers: [.yes])
    check(h.done.count == 2 && x.asks == [.app("Safari")] && x.run.plan.apps.contains("Safari"), "thêm app: hỏi một lần cho cả việc")
    let h2 = FakeHands(); h2.under = h.under
    x = await go([see, tap], hands: h2, answers: [.no])
    check(h2.done.isEmpty, "không cho thêm app thì không bấm")
    let h3 = FakeHands()
    x = await go([("open_app", ["name": "Terminal"]), ("open_app", ["name": "Không có"]), ("open_app", ["name": "Notes"])], hands: h3, answers: [.yes])
    check(h3.done == [.openApp("Ghi chú")] && x.asks.count == 1, "mở app: cấm Terminal, app lạ báo lại, app đã duyệt thì mở")
}
// Two failures on a step.
do {
    let h = FakeHands(); h.breaks = 2
    var x = await go([see, tap, tap, tap], hands: h, answers: [.yes])
    check({ if case .failed(let s, _)? = x.asks.first { s == "Mở" && x.asks.count == 1 } else { false } }() && h.done.count == 3, "một bước hỏng hai lần thì hỏi")
    x = await go([("step_failed", ["step": 1, "why": "a"]), ("step_failed", ["step": 1, "why": "b"]), see], hands: FakeHands(), answers: [.no])
    check(ended(x.run, "stopped") && x.brain.seen.count == 2, "không thử lại thì dừng hẳn")
    x = await go([("bogus", [:]), ("bogus", [:])], hands: FakeHands())
    check(x.asks.count == 1, "lệnh sai hai lần cũng tính là hỏng")
}
// A changed plan.
do {
    let new: (String, [String: Any]) = ("revise_plan", ["why": "cần web", "steps": ["Mở Safari"], "apps": ["Safari"]])
    var x = await go([new, see, stepDone(1), finish], hands: FakeHands(), answers: [.yes])
    check(x.asks == [.plan(AgentPlan(steps: ["Mở Safari"], apps: ["Safari"]), why: "cần web")] && ended(x.run, "done"), "đổi kế hoạch phải duyệt lại")
    x = await go([new, see], hands: FakeHands(), answers: [.no])
    check(ended(x.run, "stopped") && x.run.plan == plan2, "không duyệt kế hoạch mới thì dừng")
    x = await go([("revise_plan", ["why": "", "steps": ["x"], "apps": ["Terminal"]])], hands: FakeHands())
    check(x.asks.isEmpty && x.run.plan == plan2, "kế hoạch mới có app cấm thì không đưa ra")
    check(AgentRun.problem(with: AgentPlan(steps: ["x"], apps: ["Terminal"]), hands: FakeHands()) != nil && AgentRun.problem(with: plan2, hands: FakeHands()) == nil, "kế hoạch có app cấm bị chặn từ đầu")
}
// Questions.
do {
    let x = await go([("ask_user", ["question": "Tên file?"]), finish], hands: FakeHands(), answers: [.text("report")])
    check(x.asks == [.question("Tên file?")] && x.brain.seen[1].last.map { "\($0)".contains("report") } == true, "hỏi và nhận câu trả lời")
}
// Limits.
do {
    let h = FakeHands(), b = FakeBrain([tap]); b.loop = true
    var x = await go([], hands: h, brain: { b.script = [see, tap]; return b }())
    check(ended(x.run, "limit") && h.done.count == 30, "đúng 30 thao tác: \(h.done.count)")
    let h2 = FakeHands(), b2 = FakeBrain([see]); b2.loop = true
    x = await go([], hands: h2, brain: b2)
    check(ended(x.run, "limit") && b2.seen.count == AgentRun.maxTurns, "chỉ nhìn mãi cũng dừng")
    var t = 0.0
    let h3 = FakeHands(), b3 = FakeBrain([see, tap]); b3.loop = true; h3.onPerform = { t += 70 }
    x = await go([], hands: h3, brain: b3, clock: { t })
    check(ended(x.run, "limit") && h3.done.count == 5, "hết 5 phút thì dừng: \(h3.done.count)")
    t = 0
    let h4 = FakeHands()
    x = await go([("ask_user", ["question": "?"]), see, stepDone(1), stepDone(2), finish], hands: h4, answers: [.yes], clock: { t }, prepare: { r in
        let old = r.onChange
        r.onChange = { old(); if case .waiting = r.state { t += 1000 } }
    })
    check(ended(x.run, "done") && x.run.seconds < 1, "lúc chờ bạn trả lời không tính giờ")
}
// Stop: at once, also in the middle of a request, and nothing after it.
do {
    let h = FakeHands(), b = FakeBrain([]); b.hang = true
    let r = AgentRun(task: "x", plan: plan2, brain: b, hands: h)
    r.approve(); try? await Task.sleep(for: .milliseconds(30))
    let t0 = Date(); r.stop(); await r.finished()
    check(ended(r, "stopped") && Date().timeIntervalSince(t0) < 1, "dừng ngay cả khi đang chờ AI")
    let h2 = FakeHands(), x = await go([see, tap, tap], hands: h2, prepare: { r in h2.onPerform = { r.stop() } })
    check(h2.done.count == 1 && h2.shots == 1 && h2.deadShots == 0 && ended(x.run, "stopped"), "dừng rồi thì không chụp, không bấm thêm")
    let b3 = FakeBrain([tap]); b3.stop = "max_tokens"
    let h3 = FakeHands(), y = await go([], hands: h3, brain: b3)
    check(ended(y.run, "failed") && h3.done.isEmpty, "câu trả lời bị cắt thì không chạy")
}
// The person uses the Mac.
do {
    var t = 100.0
    let u = UserTouch(clock: { t })
    u.see(move: 5); check(!u.any, "rung nhẹ thì bỏ qua")
    u.see(move: 20); check(u.moving && !u.used, "nhích chuột thì đợi")
    t += 2; check(!u.any, "chuột yên rồi thì làm tiếp")
    u.see(move: 5); check(!u.any, "quãng cũ không cộng dồn")
    u.see(move: nil); t += 60; check(u.used, "đã bấm hay gõ thì nhớ tới khi được hỏi")
    u.clear(); check(!u.any, "hỏi xong thì quên")
    let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
    u.see(NSEvent(cgEvent: e)!); check(u.used, "bấm chuột của người dùng được nhận ra")
    u.clear(); e.setIntegerValueField(.eventSourceUserData, value: UserTouch.tag)
    u.see(NSEvent(cgEvent: e)!); check(!u.any, "thao tác của chính nó không bị tính")

    let h = FakeHands(); h.onCapture = { if h.shots == 1 { h.touch.see(move: nil) } }
    var x = await go([see, tap, see, tap, stepDone(1), stepDone(2), finish], hands: h, answers: [.yes])
    check(x.asks == [.touched] && h.done.count == 1 && h.deadShots == 0, "bạn bấm chuột: dừng hỏi, không làm thao tác cũ, nhìn lại rồi mới làm: \(x.asks) \(h.done.count)")
    let h2 = FakeHands(); h2.takeover = true
    x = await go([see, tap, see, tap], hands: h2, answers: [.yes])
    check(x.asks == [.touched] && h2.done.count == 2 && h2.deadShots == 0, "giành chuột giữa chừng: hỏi, không tính là hỏng")
    let h3 = FakeHands(); h3.onPerform = { h3.touch.see(move: nil) }
    x = await go([see, tap, tap], hands: h3, answers: [.no])
    check(ended(x.run, "stopped") && h3.done.count == 1 && h3.shots == 1, "không cho làm tiếp thì dừng hẳn, không chụp việc bạn đang làm")
    let h4 = FakeHands(); h4.onCapture = { if h4.shots == 1 { h4.touch.see(move: 50) } }
    let t0 = Date(); x = await go([see, tap, stepDone(1), stepDone(2)], hands: h4)
    check(x.asks.isEmpty && h4.done.count == 1 && Date().timeIntervalSince(t0) >= 1.4, "chỉ nhích chuột: đợi yên rồi làm, không hỏi")
}
// Keys: never another company's.
do {
    let c = ChatProviders.find("claude"), o = ChatProviders.find("openrouter")
    check(c.owns(name: "ANTHROPIC_API_KEY") && !c.owns(name: "GROQ") && !c.owns(name: "GITHUB_TOKEN"), "chỉ đưa ra khoá đúng hãng")
    check(o.owns(name: "OPEN_ROUTER_API_KEY_1") && o.owns(name: "OPENROUTER_API_KEY") && !o.owns(name: "OPENAI_API_KEY"), "nhận ra cả hai cách viết OpenRouter")
    check(c.usable("gsk_abc") == nil && c.usable("sk-or-v1-abc") == nil && c.usable("") == nil && o.usable("sk-ant-api03-x") == nil, "khoá hãng khác không được gửi đi")
    check(!c.owns(name: "OLLAMA_KEY") && !LocalProvider(model: "a").owns(name: "ANTHROPIC_API_KEY"), "AI trên máy không đòi khoá nào")
    check(c.usable(" sk-ant-api03-x\n") == "sk-ant-api03-x", "bỏ khoảng trắng thừa quanh khoá")
    check(ChatProviders.refused(401) && !ChatProviders.refused(429), "chỉ đòi khoá khác khi khoá bị từ chối")
}

// A model on this Mac.
do {
    let m = LocalProvider(model: "gemma3:4b"), none = LocalProvider()
    let r = try! m.chatRequest(talk, key: "sk-ant-secret", tasks: true), sent = String(decoding: r.httpBody!, as: UTF8.self)
    check(r.url!.host == "127.0.0.1" && body(r)["model"] as? String == "gemma3:4b" && body(r)["stream"] as? Bool == true, "chỉ gửi tới chính máy này")
    check(!sent.contains("sk-ant") && (r.allHTTPHeaderFields ?? [:]).values.allSatisfy { !$0.contains("sk-ant") }, "không bao giờ gửi khoá cho AI trên máy")
    check(!m.needsKey && !m.canAct && claude.needsKey && router.needsKey, "không cần khoá, chỉ trò chuyện")
    check(ChatProviders.find("local:gemma3:4b").name == "gemma3:4b" && ChatProviders.find("local").pick == "local" && ChatProviders.find(m.pick).pick == m.pick, "nhớ đúng model trên máy")
    check(m.read(line: #"data: {"choices":[{"delta":{"role":"assistant","content":"","reasoning":"hmm"},"finish_reason":null}]}"#) == nil, "không lộ phần nghĩ")
    check(m.read(line: #"data: {"choices":[{"delta":{"content":"Chào"},"finish_reason":null}]}"#) == .text("Chào") && m.read(line: #"data: {"choices":[{"delta":{"content":""},"finish_reason":"stop"}]}"#) == .end(nil), "đọc câu trả lời")
    let tags = #"{"models":[{"name":"qwen3:8b","details":{"family":"qwen3"}},{"name":"gpt-oss:120b-cloud","remote_host":"https://ollama.com:443","remote_model":"gpt-oss:120b"},{"name":"mine","remote_host":"https://ollama.com:443"},{"name":"glm:cloud"},{"name":"nomic-embed-text:latest","details":{"family":"nomic-bert"}},{"name":"e5","capabilities":["embedding"]},{"name":"gemma3:4b","capabilities":["completion","vision"]}]}"#
    check(LocalAI.models(in: Data(tags.utf8)) == ["gemma3:4b", "qwen3:8b"], "bỏ model chạy trên máy chủ và model không biết trò chuyện")
    check(LocalAI.models(in: Data(#"{"models":[]}"#.utf8)) == [] && LocalAI.models(in: Data("<html>".utf8)) == nil, "chưa có model khác với không phải Ollama")
    check(m.ready(.unknown) && !m.ready(.off) && m.ready(.models(["gemma3:4b"])) && !m.ready(.models(["qwen3:8b"])) && !none.ready(.unknown) && !none.ready(.models(["a"])), "chỉ cho gõ khi có model để trả lời")
    func picks(_ here: [String], _ chosen: String) -> [String] { ChatProviders.listed(here: here, chosen: chosen).map(\.pick).filter { $0.hasPrefix("local") } }
    check(picks([], "openrouter") == ["local"] && picks(["a", "b"], "openrouter") == ["local:a", "local:b"], "danh sách theo model đang có")
    check(picks([], "local:a") == ["local", "local:a"] && picks(["b"], "local:a") == ["local:b", "local:a"] && picks(["b"], "local") == ["local:b", "local"], "model đang chọn luôn có trong danh sách")
}

print("Buddy: \(passed) đúng, \(failed) sai")
exit(failed == 0 ? 0 : 1)
