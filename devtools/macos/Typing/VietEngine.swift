import Foundation

/// Dev Buddy's own Vietnamese typing (trial): Telex, simple Telex and VNI. Pure: letters in, the word so far out. Nothing is kept
/// after a word ends, nothing is logged. Tested in Tests/Typing against every Vietnamese syllable and an English dictionary.
///
/// The word is worked out again from its keys at every key, so an order of keys never matters more than what was typed.
/// Marks show only while the word can still become a Vietnamese one; otherwise the letters stay as typed ("text", "user").
struct VietEngine {
    enum Method: String, CaseIterable {
        case telex, simpleTelex, vni   // simple: a "w" on its own stays a "w"
    }

    var method: Method = .simpleTelex
    /// Where the tone goes in oa, oe, uy: "hoà, thuỷ" (true) or "hòa, thủy".
    var newStyle = true
    /// A word that ends without being Vietnamese gets its letters back.
    var restore = true

    private(set) var keys: [Character] = []
    private var asTyped = false   // Esc

    /// The word as it shows now.
    var text: String { shown(work()) }
    var isEmpty: Bool { keys.isEmpty }

    /// Does this character belong to a word? Anything else ends it.
    func takes(_ c: Character) -> Bool { c.isASCII && (c.isLetter || (method == .vni && c.isNumber && !keys.isEmpty)) }

    mutating func type(_ c: Character) { keys.append(c) }

    /// Takes back the last letter shown, with the marks that sit on it; the tone moves to where it now belongs.
    mutating func backspace() {
        guard !keys.isEmpty else { return }
        let w = work()
        guard !asTyped, w.mode != .raw, showsMarks(w), let last = w.letters.last else { keys.removeLast(); if keys.isEmpty { asTyped = false }; return }
        var gone = Set(last.keys)
        if !w.letters.dropLast().contains(where: \.isVowel) { gone.formUnion(w.toneKeys) }
        keys = keys.indices.filter { !gone.contains($0) }.map { keys[$0] }
    }

    /// Esc: the letters exactly as typed, for the rest of this word.
    mutating func escape() { asTyped = true }

    /// The word is over (space, a full stop, a click elsewhere): what stays, and the engine is ready for the next one.
    mutating func end() -> String {
        defer { keys = []; asTyped = false }
        guard restore, !asTyped else { return text }
        let typed = String(keys), w = work()
        if English.kept.contains(typed.lowercased()), shown(w) != typed { return typed }
        if w.mode == .plain, let next = w.afterTone, next < typed.count, !"tnm".contains(keys[next].lowercased()) { return typed }
        guard w.mode == .live, w.isMarked else { return text }
        if w.letters.count == 1 { return text }                                  // a letter by itself: ă, ơ, đ
        if w.tone == .none, !w.letters.contains(where: \.isVowel) { return text }   // đc, đt
        return Syllable.isWhole(w.spelled, w.tone) ? text : typed
    }

    // MARK: From keys to letters

    enum Mark { case none, hat, breve, horn, bar }   // â ê ô · ă · ơ ư · đ
    enum Tone: Int, CaseIterable { case none, acute, grave, hook, tilde, dot }

    private struct Letter {
        var base: Character   // lower case
        var upper: Bool
        var mark = Mark.none
        var keys: [Int]
        var isVowel: Bool { "aeiouy".contains(base) }
    }
    private struct Work {
        enum Mode { case live, raw, plain }   // plain: a mark was taken back by a repeated key, the rest is just letters
        var letters: [Letter] = []
        var tone = Tone.none
        var toneKeys: [Int] = []
        var mode = Mode.live
        /// A repeated tone key took its tone back just before this key. "tesst" is how one types "test", whose letters spell
        /// "tét"; before anything but t, n, m the two letters are simply how the word is written: "affect", "missing".
        var afterTone: Int?
        var isMarked: Bool { tone != .none || letters.contains { $0.mark != .none } }
        var spelled: String { String(VietEngine.settled(letters).map { VietEngine.glyph($0.base, $0.mark) }) }
    }

    private func work() -> Work {
        var w = Work()
        for (i, c) in keys.enumerated() { step(&w, c, i) }
        return w
    }

    private func step(_ w: inout Work, _ c: Character, _ i: Int) {
        let k = Character(c.lowercased())
        func add() {
            w.letters.append(Letter(base: k, upper: c.isUppercase, keys: [i]))
            // Letters no Vietnamese word starts with: nothing typed later can change that.
            let short = w.letters[0].mark == .bar && !w.letters.contains(where: \.isVowel)   // đc, đt
            if w.mode == .live, !short, !Syllable.canStart(w.spelled, loose: true) { w.mode = .raw }
        }
        /// The same key again takes the mark back and leaves the letter itself: "tesst" is "test".
        func takeBack(_ also: [Int]) {
            guard showsMarks(w) else { w.mode = .raw; return add() }
            w.letters.append(Letter(base: k, upper: c.isUppercase, keys: also + [i])); w.mode = .plain
        }
        guard w.mode == .live else { return add() }

        if let tone = toneKey(k), w.letters.contains(where: \.isVowel) {
            if tone == .none {
                guard w.tone != .none else { return add() }
                w.tone = .none; w.letters[w.letters.count - 1].keys += w.toneKeys + [i]; w.toneKeys = []; return
            }
            if tone == w.tone { let used = w.toneKeys; if showsMarks(w) { w.tone = .none; w.toneKeys = [] }; takeBack(used); if w.mode == .plain { w.afterTone = i + 1 }; return }
            w.tone = tone; w.toneKeys.append(i); return
        }
        // A vowel after the tone of a word without marks is how English is spelled ("there", "more", "visa"), hardly ever how
        // Vietnamese is typed. "nguwowfi" has its marks first, and a "w" may still come last: "nguoifw".
        if method != .vni, w.tone != .none, "aeiouy".contains(k), !w.letters.contains(where: { $0.isVowel && $0.mark != .none }) { w.mode = .raw; return add() }
        for (mark, bases) in markKey(k) {
            switch mark {
            case .bar:
                guard let d = w.letters.first, d.base == "d" else { break }
                if d.mark == .bar {
                    guard w.letters.count == 1 || method == .vni else { break }
                    w.letters[0].mark = .none; let used = Array(d.keys.dropFirst()); w.letters[0].keys = [d.keys[0]]; return takeBack(used)
                }
                if w.letters.count == 1 || w.letters.contains(where: \.isVowel) { w.letters[0].mark = .bar; w.letters[0].keys.append(i); return }
            default:
                // The first place where the mark still leaves the start of a word.
                for at in places(w.letters, bases) where w.letters[at].mark != mark {
                    var next = w; next.letters[at].mark = mark; next.letters[at].keys.append(i)
                    if Syllable.canStart(next.spelled, loose: true) { w = next; return }
                }
                if let at = w.letters.lastIndex(where: { bases.contains($0.base) && $0.mark == mark && $0.keys.count > 1 }) {
                    let used = Array(w.letters[at].keys.dropFirst())
                    let could = showsMarks(w)
                    if could { w.letters[at].mark = .none; w.letters[at].keys = [w.letters[at].keys[0]] }
                    return takeBack(used)
                }
            }
        }
        if k == "w", method == .telex {
            if let last = w.letters.last, last.base == "u", last.mark == .horn, last.keys.count == 1 {   // "ww" is a w
                w.letters.removeLast(); w.mode = .plain
                w.letters.append(Letter(base: "w", upper: last.upper, keys: last.keys + [i])); return
            }
            if !w.letters.contains(where: \.isVowel) {
                var next = w; next.letters.append(Letter(base: "u", upper: c.isUppercase, mark: .horn, keys: [i]))
                if Syllable.canStart(next.spelled, loose: true) { w = next; return }
            }
        }
        add()
    }

    private func toneKey(_ k: Character) -> Tone? {
        method == .vni ? ["1": .acute, "2": .grave, "3": .hook, "4": .tilde, "5": .dot, "0": Tone.none][k]
                       : ["s": .acute, "f": .grave, "r": .hook, "x": .tilde, "j": .dot, "z": Tone.none][k]
    }
    private func markKey(_ k: Character) -> [(Mark, String)] {
        if method == .vni {
            switch k {
            case "6": return [(.hat, "aeo")]
            case "7": return [(.horn, "uo")]
            case "8": return [(.breve, "a")]
            case "9": return [(.bar, "d")]
            default: return []
            }
        }
        switch k {
        case "a", "e", "o": return [(.hat, String(k))]
        case "w": return [(.horn, "uo"), (.breve, "a")]
        case "d": return [(.bar, "d")]
        default: return []
        }
    }
    /// Where a mark may go, best first: the o of uo, the first u of uu, else the last such letter.
    private func places(_ l: [Letter], _ bases: String) -> [Int] {
        let all = l.indices.filter { bases.contains(l[$0].base) }
        return bases == "uo" ? all.filter { l[$0].base == "o" }.reversed() + all.filter { l[$0].base == "u" } : all.reversed()
    }

    /// "uơ" with a letter after it, and "ưo", are both "ươ": one w is enough for "dduowcj".
    private static func settled(_ l: [Letter]) -> [Letter] {
        var l = l
        for i in l.indices.dropLast() where l[i].base == "u" && l[i + 1].base == "o" && (i == 0 || l[i - 1].base != "q") {
            if l[i].mark == .horn, l[i + 1].mark == .none { l[i + 1].mark = .horn }
            else if l[i].mark == .none, l[i + 1].mark == .horn, i + 2 < l.count { l[i].mark = .horn }
        }
        return l
    }

    // MARK: Showing it

    /// A tone shows only on what can become a word exactly as it stands; other marks also while one is still missing ("đie").
    private func showsMarks(_ w: Work) -> Bool {
        w.mode == .plain || (w.mode == .live && (w.tone == .none || Syllable.canStart(w.spelled, loose: false, w.tone)))
    }

    private func shown(_ w: Work) -> String {
        guard !asTyped, showsMarks(w) else { return String(keys) }
        let l = Self.settled(w.letters), at = w.tone == .none ? nil : Syllable.tonePlace(w.spelled, newStyle: newStyle)
        return String(l.indices.map { i in
            let c = Self.toned(Self.glyph(l[i].base, l[i].mark), i == at ? w.tone : .none)
            return l[i].upper ? Character(c.uppercased()) : c
        })
    }

    static func glyph(_ base: Character, _ mark: Mark) -> Character {
        switch (base, mark) {
        case ("a", .hat): "â"
        case ("e", .hat): "ê"
        case ("o", .hat): "ô"
        case ("a", .breve): "ă"
        case ("o", .horn): "ơ"
        case ("u", .horn): "ư"
        case ("d", .bar): "đ"
        default: base
        }
    }
    /// One composed character (NFC), as every app expects.
    static func toned(_ c: Character, _ tone: Tone) -> Character {
        let sign = ["", "\u{301}", "\u{300}", "\u{309}", "\u{303}", "\u{323}"][tone.rawValue]
        return Character((String(c) + sign).precomposedStringWithCanonicalMapping)
    }
}

/// How a Vietnamese syllable is spelled: a beginning, a rime, a tone.
enum Syllable {
    typealias Tone = VietEngine.Tone

    static let onsets = ["", "b", "c", "ch", "d", "đ", "g", "gh", "gi", "h", "k", "kh", "l", "m", "n", "ng", "ngh", "nh", "p", "ph", "qu", "r", "s", "t", "th", "tr", "v", "x"]
    static let rimes = """
        a ac ach ai am an ang anh ao ap at au ay ăc ăk ăm ăn ăng ăp ăt âc âm ân âng âp ât âu ây
        e ec em en eng eo ep et ê êch êm ên ênh êp êt êu
        i ia ich im in inh ip it iu iêc iêm iên iêng iêp iêt iêu
        o oa oac oach oai oam oan oang oanh oao oap oat oay oăc oăm oăn oăng oăt oc oe oen oeo oet oi om on ong ooc oong op ot
        ô ôc ôi ôm ôn ông ôp ôt ơ ơi ơm ơn ơp ơt
        u ua uân uâng uât uây uc uê uêch uênh ui um un ung uơ uôc uôi uôm uôn uông uôt up ut uy uya uych uyên uyêt uynh uyt uyu
        ư ưa ưc ưi ưm ưng ưt ưu ươc ươi ươm ươn ương ươp ươt ươu
        y yêm yên yêng yêt yêu ych ynh yt
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// Which beginnings go with which rimes.
    static func fits(_ onset: String, _ rime: String) -> Bool {
        let first = rime.first!, front = "ieê".contains(first)
        switch onset {
        case "c", "g", "ng": if front || first == "y" { return onset == "g" && first == "i" } ; return true
        case "gh", "ngh": return front
        case "k": return front || rime == "y" || rime == "an"   // Bắc Kạn
        case "gi": return first != "i" && first != "y"
        case "qu": return !"ouư".contains(first)
        case "": return !["ych", "ynh", "yt"].contains(rime)
        default: return first != "y" || (rime == "y" && ["h", "l", "m", "s", "t", "v"].contains(onset))
        }
    }

    struct Entry { let onset: String, rime: String }
    static let all: [String: Entry] = {
        var d: [String: Entry] = [:]
        for o in onsets { for r in rimes where fits(o, r) { if d[o + r] == nil || o == "gi" { d[o + r] = Entry(onset: o, rime: r) } } }
        d["giêng"] = Entry(onset: "g", rime: "iêng"); d["giêc"] = Entry(onset: "g", rime: "iêc")
        return d
    }()
    private static let starts: Set<String> = Set(all.keys.flatMap(prefixes))
    /// The same with any mark not typed yet: "tie" for "tiê", "đuo" for "đươ".
    private static let looseStarts: Set<String> = {
        var set = starts
        for s in starts { set.formUnion(unmarked(Array(s))) }
        return set
    }()
    /// Starts of what ends in p, t, c, ch: only sắc and nặng go there.
    private static let openStarts: Set<String> = Set(all.filter { !isStopped($0.key) }.keys.flatMap(prefixes))

    private static func prefixes(_ s: String) -> [String] { (1...s.count).map { String(s.prefix($0)) } }
    private static func unmarked(_ s: [Character]) -> [String] {
        s.reduce([""]) { list, c in
            let plain: Character? = ["â": "a", "ă": "a", "ê": "e", "ô": "o", "ơ": "o", "ư": "u", "đ": "d"][c]
            return list.flatMap { p in [p + String(c)] + (plain.map { [p + String($0)] } ?? []) }
        }
    }
    static func isStopped(_ s: String) -> Bool { ["p", "t", "c", "k", "ch"].contains { s.hasSuffix($0) } && s.count > 1 }

    static func canStart(_ s: String, loose: Bool, _ tone: Tone = .none) -> Bool {
        if loose { return looseStarts.contains(s) }
        return tone == .none || tone == .acute || tone == .dot ? starts.contains(s) : openStarts.contains(s)
    }
    static func isWhole(_ s: String, _ tone: Tone) -> Bool {
        guard all[s] != nil else { return false }
        return isStopped(s) ? tone == .acute || tone == .dot : true
    }

    /// The letter that carries the tone.
    static func tonePlace(_ s: String, newStyle: Bool) -> Int? {
        let c = Array(s)
        if let marked = c.lastIndex(where: { "âăêôơư".contains($0) }) { return marked }
        guard var from = c.firstIndex(where: { "aeiouy".contains($0) }) else { return nil }
        var to = from
        while to + 1 < c.count, "aeiouy".contains(c[to + 1]) { to += 1 }
        if to > from, s.hasPrefix("qu") || s.hasPrefix("gi") { from += 1 }
        switch to - from {
        case 0: return from
        case 1:
            if to + 1 < c.count { return to }
            return newStyle && ["oa", "oe", "uy"].contains(String(c[from...to])) ? to : from
        default: return from + 1
        }
    }
}

/// Common English words whose keys also spell something Vietnamese that is rare, or rarely typed in that order ("best" for "bét",
/// usually "bets"). Words as common in Vietnamese ("has" is "há", "too" is "tô", "max" is "mã") are left out on purpose: Esc is
/// for those. Our own list.
enum English {
    static let kept = Set("""
        ass bass boss buss cuss diss fuss gass hiss kiss lass less loss mass mess miss moss muss pass piss puss sass sess toss
        off buff cuff huff muff puff tiff biff guff miff riff err burr purr
        dad did died see gee was wars www
        if is of or us his her how now box air pair days door poor room soon seen boom down town own seem mama papa
        best rest test nest pest west guest quest chest last past cast mast vast east list mist most host lost cost post
        must dust rust bust gust burst boast coast roast toast
        born corn horn torn worn burn turn barn learn arm harm term norm storm charm arms chart
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
