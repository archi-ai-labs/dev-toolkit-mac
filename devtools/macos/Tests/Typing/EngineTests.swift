import Foundation

// Dev Buddy's own Telex/VNI (Typing/VietEngine.swift): every syllable the spelling allows, typed in the orders people use; an
// English dictionary; the backspace key; Esc.

func engineTests(_ check: (Bool, String) -> Void) {
    func typed(_ keys: String, _ method: VietEngine.Method = .simpleTelex, newStyle: Bool = true, live: Bool = false) -> String {
        var e = VietEngine(); e.method = method; e.newStyle = newStyle
        for c in keys { e.type(c) }
        return live ? e.text : e.end()
    }

    // By hand
    for (keys, want) in [
        ("tieengs", "tiếng"), ("Vieetj", "Việt"), ("DDaay", "Đây"), ("DDAWNG", "ĐĂNG"), ("ddieeuf", "điều"), ("dieeufd", "điều"), ("dduowcj", "được"), ("nguoiwf", "người"), ("nguwowfi", "người"),
        ("thuowr", "thuở"), ("thuowngr", "thưởng"), ("khuyru", "khuyru"), ("khuyur", "khuỷu"), ("quyeenf", "quyền"), ("quoocs", "quốc"), ("quas", "quá"), ("quys", "quý"),
        ("gif", "gì"), ("gias", "giá"), ("giuwax", "giữa"), ("gieengs", "giếng"), ("gieets", "giết"), ("hoaf", "hoà"), ("toans", "toán"), ("ngoeof", "ngoèo"), ("cuar", "của"), ("muaw", "mưa"),
        ("luuw", "lưu"), ("huouw", "hươu"), ("yeeu", "yêu"), ("ddawks", "đắk"), ("ddc", "đc"), ("aw", "ă"), ("dd", "đ"), ("hoawcj", "hoặc"), ("nghieeng", "nghiêng"), ("khuya", "khuya"),
        ("toasn", "toán"), ("tasz", "ta"), ("tasf", "tà"), ("xoong", "xông"), ("xooong", "xoong"),
        // taken back, English, code
        ("tesst", "test"), ("aaa", "aa"), ("ddd", "dd"), ("aww", "aw"), ("text", "text"), ("expect", "expect"), ("user", "user"), ("pass", "pass"), ("affect", "affect"), ("missing", "missing"),
        ("password", "password"), ("there", "there"), ("Best", "Best"), ("bets", "bét"), ("its", "ít"), ("chaos", "cháo"), ("bee", "bê"), ("has", "há"), ("data", "data"), ("keep", "keep"), ("www", "www"), ("window", "window"), ("feature", "feature"),
        ("process", "process"), ("access", "access"), ("deploy", "deploy"), ("test", "test"), ("TODO", "TODO"),
    ] { let got = typed(keys); check(got == want, "Telex \(keys): \(got), wanted \(want)") }
    for (keys, want) in [("tu", "tu"), ("tw", "tư"), ("nhwng", "nhưng"), ("nhwngx", "những"), ("w", "ư"), ("ww", "w"), ("trwowngf", "trường"), ("window", "window")] {
        let got = typed(keys, .telex); check(got == want, "full Telex \(keys): \(got), wanted \(want)")
    }
    check(typed("tw") == "tw", "simple Telex: a w by itself is a w")
    for (keys, want) in [("tie6ng1", "tiếng"), ("tieng61", "tiếng"), ("d9uoc75", "được"), ("duoc759", "được"), ("d9a8ng", "đăng"), ("hoa2", "hoà"), ("h2", "h2"), ("mp3", "mp3"), ("a11", "a1"), ("there", "there"), ("user", "user")] {
        let got = typed(keys, .vni); check(got == want, "VNI \(keys): \(got), wanted \(want)")
    }
    check(typed("hoaf", newStyle: false) == "hòa" && typed("thuyr", newStyle: false) == "thủy" && typed("hoanf", newStyle: false) == "hoàn", "the older place of the tone")
    check(typed("tieengs").unicodeScalars.count == 5, "one composed character for each letter")

    // Esc, the end of a word, backspace
    var e = VietEngine()
    for c in "hasn" { e.type(c) }
    check(e.text == "hán", "before Esc"); e.escape(); check(e.text == "hasn", "Esc: as typed"); e.type("s"); check(e.text == "hasns" && e.end() == "hasns", "and so for the rest of the word")
    for c in "has" { e.type(c) }
    check(e.end() == "há" && e.isEmpty && e.text == "", "the next word starts afresh")
    for c in "tieengsd" { e.type(c) }
    check(e.text == "tieengsd", "a slip: the letters show"); e.backspace(); check(e.text == "tiếng", "taken back: the word is there again")
    e.backspace(); check(e.text == "tiến", "backspace takes one letter, not one key"); e.backspace(); e.backspace(); check(e.text == "tí", "and the marks on it; the tone moves to the letter left: \(e.text)")
    e.backspace(); e.backspace(); e.backspace(); check(e.isEmpty, "to nothing, and no further")
    e.restore = false
    for c in "keep" { e.type(c) }
    check(e.end() == "kêp", "without the restore a word stays as it showed")

    // Every syllable with every tone it can take
    let telex: [Character: String] = ["â": "aa", "ê": "ee", "ô": "oo", "ă": "aw", "ơ": "ow", "ư": "uw", "đ": "dd"]
    let vni: [Character: String] = ["â": "a6", "ê": "e6", "ô": "o6", "ă": "a8", "ơ": "o7", "ư": "u7", "đ": "d9"]
    let late: [Character: (String, String)] = ["â": ("a", "a"), "ê": ("e", "e"), "ô": ("o", "o"), "ă": ("a", "w"), "ơ": ("o", "w"), "ư": ("u", "w"), "đ": ("d", "d")]
    let tones = ["", "s", "f", "r", "x", "j"], digits = ["", "1", "2", "3", "4", "5"]
    var count = 0, wrong: [String: [String]] = [:], taken: [String] = []
    func note(_ how: String, _ keys: String, _ want: String, _ got: String) {
        count += 1
        guard got != want else { return }
        if English.kept.contains(keys.lowercased()) { taken.append(keys) } else { wrong[how, default: []].append("\(keys)>\(got) (\(want))") }
    }
    for s in Syllable.all.keys.sorted() {
        for tone in VietEngine.Tone.allCases where Syllable.isWhole(s, tone) {
            var want = Array(s)
            if tone != .none, let at = Syllable.tonePlace(s, newStyle: true) { want[at] = VietEngine.toned(want[at], tone) }
            let word = String(want), t = tones[tone.rawValue], plain = s.contains("oo")
            guard !plain else { continue }   // "xoong" needs a third o, checked by hand
            let each = s.map { telex[$0] ?? String($0) }.joined()
            note("marks, then the tone", each + t, word, typed(each + t))
            note("in full Telex", each + t, word, typed(each + t, .telex))
            note("VNI", s.map { vni[$0] ?? String($0) }.joined() + digits[tone.rawValue], word, typed(s.map { vni[$0] ?? String($0) }.joined() + digits[tone.rawValue], .vni))
            var body = "", tail = ""   // every mark after the letters, one w for ươ
            for c in s { if let (b, m) = late[c] { body += b; if !(m == "w" && tail.contains("w")) { tail += m } } else { body.append(c) } }
            note("marks last", body + tail + t, word, typed(body + tail + t))
            note("the tone before the w", body + tail.filter { $0 != "w" } + t + tail.filter { $0 == "w" }, word, typed(body + tail.filter { $0 != "w" } + t + tail.filter { $0 == "w" }))
            // Backspace: always one character less, and at the end nothing.
            var b = VietEngine()
            for c in each + t { b.type(c) }
            var n = b.text.count, fine = true
            while !b.isEmpty, n > 0 { b.backspace(); if b.text.count != n - 1 { fine = false }; n -= 1 }
            note("backspace", each + t, "ok", fine && b.isEmpty ? "ok" : "no")
        }
    }
    for (how, list) in wrong.sorted(by: { $0.key < $1.key }) { check(false, "\(how): \(list.count) wrong, such as \(list.prefix(12).joined(separator: ", "))") }
    check(wrong.isEmpty && count > 20_000, "\(count) typed syllables")
    print("\(Syllable.all.count) syllables without tones, \(count) typings right; given to English: \(Set(taken).sorted().joined(separator: " "))")

    // English
    let common = """
        the be to of and a in that have it for not on with he you do at but by from they we say she an will my one all would there their what so up out if about who get which go me when make can like time no just him know take people
        into year your good some could them see other than then now look only come over think also back after use two how our work first well way even new want because any these give day most us is are was were had did more very much
        where should such through before between again same another while last might great old off men still under never home may part long made each those both during here must house world school number every water always place
        life few open together next children side feet mile night walk white sea took river four carry state once book hear stop without second later miss idea enough eat face watch far really almost above girl mountain cut young talk
        soon list song leave family music color stand sun question area mark horse problem complete room knew since ever piece told friends easy order red door sure become top ship across today short better best however hours
        code error server commit push merge branch terminal deploy token secret password address search button window screen file user test text build release version feature issue review session agent prompt model
        """.split(whereSeparator: \.isWhitespace).map(String.init)
    let lost = common.filter { typed($0) != $0 }
    check(lost.isEmpty, "\(common.count) common English words stay: \(lost.joined(separator: " "))")
    if let book = try? String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8) {
        let words = book.split(separator: "\n").map { $0.lowercased() }.filter { $0.count > 1 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
        let changed = words.filter { typed($0) != $0 }.count
        check(changed * 200 < words.count, "of \(words.count) dictionary words \(changed) change (under half a percent)")
        print("English dictionary: \(changed) of \(words.count) words change")
    }
}
