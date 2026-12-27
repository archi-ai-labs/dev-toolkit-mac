import Foundation

// Talking back and forth (Buddy/BuddyTalk.swift): turns, the end of a sentence, what is read aloud. No microphone, no network.

Lang.override = .vi
var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

func ready() -> TalkFlow { var f = TalkFlow(); _ = f.on(.start(told: true)); _ = f.on(.allowed); return f }
func speaking() -> TalkFlow {
    var f = ready(); _ = f.on(.voice(true)); _ = f.on(.voice(false)); _ = f.on(.words("chào")); _ = f.on(.sounding); return f
}

do {
    var f = TalkFlow()
    check(!f.on && !f.live && f.on(.voice(true)) == [] && f.on(.heard("x")) == [] && f.state == .off, "chưa bật: tiếng động không làm gì")
    check(f.on(.start(told: false)) == [] && f.state == .notice && !f.live, "lần đầu: nói rõ trước, chưa hỏi quyền, chưa mở micro")
    check(f.on(.voice(true)) == [] && f.on(.allowed) == [] && f.state == .notice, "chưa đồng ý thì không gì mở được micro")
    check(f.on(.agree) == [.ask] && f.on(.allowed) == [.open] && f.state == .listening, "đồng ý: hỏi quyền rồi mới mở micro")

    // Six turns in a row, nothing pressed.
    for i in 1...6 {
        check(f.on(.voice(true)) == [.hear], "lượt \(i): bắt đầu nói")
        _ = f.on(.heard("câu"))
        check(f.on(.voice(false)) == [.settle] && f.state == .settling, "lượt \(i): nói xong")
        check(f.on(.words("câu số \(i)")) == [.drop, .send("câu số \(i)")] && f.state == .thinking, "lượt \(i): tự gửi")
        check(f.on(.voice(true)) == [], "lượt \(i): đang nghĩ thì tiếng động không gửi gì")
        check(f.on(.sounding) == [] && f.state == .speaking, "lượt \(i): đang nói")
        check(f.on(.answered(needsYou: false)) == [] && f.state == .listening, "lượt \(i): nói xong lại nghe")
    }
}
do {
    var f = speaking()
    check(f.on(.voice(true)) == [.hush, .hear] && f.state == .hearing, "nói chen: nó im ngay và nghe")
    check(f.on(.answered(needsYou: false)) == [] && f.state == .hearing, "câu cũ xong trễ không cướp lượt")

    f = ready(); _ = f.on(.voice(true)); _ = f.on(.heard("tối nay")); _ = f.on(.voice(false))
    check(f.on(.voice(true)) == [.drop, .hear], "ngập ngừng rồi nói tiếp: nghe tiếp")
    _ = f.on(.heard("ăn gì")); _ = f.on(.voice(false))
    check(f.on(.words("ăn gì?")) == [.drop, .send("tối nay ăn gì?")], "hai nửa câu nối lại")

    f = ready(); _ = f.on(.voice(true)); _ = f.on(.voice(false))
    check(f.on(.words("")) == [.drop] && f.state == .listening, "tiếng ho: không gửi gì, nghe tiếp")
    f = ready(); _ = f.on(.voice(true)); _ = f.on(.heard("dài quá")); _ = f.on(.voice(false))
    check(f.on(.words("")) == [.drop, .send("dài quá")], "chữ cuối không về kịp: dùng chữ đã nghe")
    f = ready(); _ = f.on(.voice(true))
    check(f.on(.words("hết giờ")) == [.drop, .send("hết giờ")], "bộ nhận dạng tự kết thúc: vẫn gửi")
}
do {
    // What needs a button keeps needing it: the microphone is closed, no words can come in.
    var f = speaking()
    check(f.on(.answered(needsYou: true)) == [.rest] && f.state == .waiting && !f.live, "cần duyệt: tắt micro, chờ bấm")
    check(f.on(.voice(true)) == [] && f.on(.heard("ừ")) == [] && f.on(.words("ừ")) == [] && f.on(.quiet) == [] && f.state == .waiting, "nói ừ không duyệt được")
    check(f.on(.resolved) == [.open] && f.state == .listening, "bấm xong thì nghe tiếp")

    // Off from anywhere, and the microphone with it.
    let all: [TalkFlow] = [ready(), speaking(), f, { var x = ready(); _ = x.on(.voice(true)); return x }(), { var x = TalkFlow(); _ = x.on(.start(told: false)); return x }(),
                           { var x = TalkFlow(); _ = x.on(.start(told: true)); return x }(), { var x = ready(); _ = x.on(.quiet); return x }()]
    for var x in all { let s = x.state; check(x.on(.stop) == [.close] && x == TalkFlow(), "dừng ngay từ \(s)") }
    var x = TalkFlow(); _ = x.on(.start(told: true)); _ = x.on(.stop)
    check(x.on(.allowed) == [] && x.state == .off, "đã dừng thì quyền được cấp trễ không mở micro")

    x = ready(); check(x.on(.quiet) == [.close] && x.state == .failed(.quiet), "một phút im lặng: tắt micro")
    x = speaking(); check(x.on(.quiet) == [], "đang nói thì không tính là im lặng")
    x = ready(); check(x.on(.broke) == [.close] && x.state == .failed(.broke) && x.on(.start(told: true)) == [.ask], "hỏng âm thanh: tắt, bấm lại được")
    x = TalkFlow(); _ = x.on(.start(told: true)); check(x.on(.refused(.noSpeech)) == [.close] && TalkFlow.settings(.noSpeech) != nil, "không được phép: chỉ đường")
    x = ready(); _ = x.on(.voice(true)); check(x.on(.refused(.dictationOff)) == [.close] && x.state == .failed(.dictationOff) && TalkFlow.settings(.dictationOff) != nil, "macOS tắt Đọc chính tả giữa câu: tắt micro, nói lý do, chỉ đường")
    for p in [TalkFlow.Problem.noMic, .noSpeech, .unavailable, .noAnswerer, .broke, .quiet, .dictationOff] { check(!TalkFlow.says(p).isEmpty, "có lời: \(p)") }

    check(TalkFlow.spoken(" / clear") == "clear" && TalkFlow.spoken("//task mở") == "task mở" && TalkFlow.spoken(" . ") == "", "lời nói không thành lệnh")
}
do {
    func run(_ e: inout TalkEar, _ level: Double, _ seconds: Double) -> [TalkEar.Turn] { (0..<Int((seconds / TalkEar.piece).rounded())).compactMap { _ in e.take(level) } }
    var e = TalkEar()
    check(run(&e, 60, 3) == [], "phòng yên")
    check(run(&e, 3000, 0.06) == [] && run(&e, 60, 1) == [], "tiếng gõ ngắn bỏ qua")
    check(run(&e, 2000, 1) == [.began], "bắt đầu nói")
    check(run(&e, 60, 0.6) == [] && run(&e, 2000, 0.5) == [], "nghỉ 0,6 giây giữa câu chưa phải hết")
    check(run(&e, 60, 0.7) == [] && run(&e, 60, 0.3) == [.ended], "im 0,8 giây là hết câu")
    check(e.silence >= 0.8 && !e.speaking, "biết câu thật sự dừng lúc nào")

    e = TalkEar(); _ = run(&e, 60, 2); e.guarded = true
    check(run(&e, 500, 3) == [], "tiếng của chính nó còn sót lại không ngắt lời nó")
    check(run(&e, 2500, 0.2) == [] && run(&e, 2500, 0.1) == [.began] && !e.guarded, "nói chen thật thì ngắt trong khoảng 0,3 giây")

    e = TalkEar(); _ = run(&e, 200, 8)
    check(e.floor > 150 && run(&e, 500, 1) == [] && run(&e, 1500, 0.2) == [.began], "phòng ồn: ngưỡng tự nâng")
    e = TalkEar(); check(run(&e, 2000, 50.5).contains(.ended), "không nghe quá 50 giây một câu")
    e = TalkEar(); _ = run(&e, 900, 1); e.over(room: 900); check(run(&e, 900, 2) == [], "quạt chạy liền: coi là tiếng của phòng")
    check(TalkEar.loudness([]) == 0 && abs(TalkEar.loudness([300, -300]) - 300) < 0.01, "độ to")
}
do {
    var r = TalkReader()
    check(r.take("Chào bạn", whole: false) == [], "chưa hết câu thì chưa đọc")
    check(r.take("Chào bạn. Hôm nay", whole: false) == ["Chào bạn."], "đọc ngay câu đầu")
    check(r.take("Chào bạn. Hôm nay 3.5 độ! Lạnh", whole: false) == ["Hôm nay 3.5 độ!"], "3.5 không phải hết câu")
    check(r.take("Chào bạn. Hôm nay 3.5 độ! Lạnh", whole: true) == ["Lạnh"] && r.take("Chào bạn. Hôm nay 3.5 độ! Lạnh", whole: true) == [], "phần cuối, mỗi chữ một lần")
    r = TalkReader()
    let long = "Bạn có thể chọn cháo trắng hoặc súp, còn nếu thích đậm vị hơn thì thử một bát bún miến nhiều rau nhé."
    check(r.take(long, whole: true).count == 2, "câu đầu dài: cắt ở dấu phẩy")
    r = TalkReader(); check(r.take("Một, hai, ba. ", whole: false) == ["Một, hai, ba."], "câu ngắn để nguyên")
    r = TalkReader(); check(r.take("…\n--- \n", whole: true) == [], "không có chữ thì không đọc")
}
do {
    check(TalkAI.model(saved: nil, elsewhere: "gemma-chat:latest", have: ["qwen-code", "gemma-chat"]) == "gemma-chat", "đúng model đã dùng, dù ở app kia")
    check(TalkAI.model(saved: "gone", elsewhere: nil, have: ["qwen-code", "llama"]) == "llama" && TalkAI.model(saved: nil, elsewhere: nil, have: []) == nil, "không có thì chọn model trò chuyện")
    check(TalkAI.told(company: "oMLX", soundHere: false) != TalkAI.told(company: "Anthropic", soundHere: false) && TalkAI.told(company: "oMLX", soundHere: false) != TalkAI.told(company: "oMLX", soundHere: true), "đổi nơi gửi thì báo lại")
    let l = TalkLap(quiet: 1, sure: 1.8, words: 2, sentence: 2.7, sound: 3.2)
    check(abs(l.total - 2.2) < 0.001 && abs(l.parts.model - 0.7) < 0.001 && l.line.contains("total 2.20"), "đo từng chặng")
}
print(failures == 0 ? "talk: \(checks) checks passed" : "talk: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)
