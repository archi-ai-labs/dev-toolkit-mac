import Foundation

// Talking back and forth with the buddy: you speak, it answers aloud, it listens again, with nothing pressed in between.
// This file is the rules alone, with no microphone, model or sound: who has the turn, when a sentence is over, and what is
// read aloud. The sound is in BuddyTalkAudio.swift, the two are joined in BuddyTalkMode.swift. Tested in Tests/Talk.

/// Whose turn it is, and what each thing that happens leads to.
struct TalkFlow: Equatable {
    enum State: Equatable {
        case off
        /// What will be sent where, before the first time and whenever that changes.
        case notice
        case asking
        /// The microphone is open and nobody speaks.
        case listening
        case hearing
        /// The sentence is over; its last words are being written down.
        case settling
        case thinking, speaking
        /// A button has to be pressed. The microphone is closed, so nothing said can stand in for it.
        case waiting
        case failed(Problem)
    }
    enum Problem: Equatable { case noMic, noSpeech, unavailable, noAnswerer, broke, quiet, dictationOff }
    enum Event: Equatable {
        case start(told: Bool), agree, allowed, refused(Problem)
        /// Someone began or stopped speaking, by the sound alone.
        case voice(Bool)
        case heard(String), words(String)
        /// The first sound of the answer is out.
        case sounding
        /// Everything there was to say has been said. `needsYou`: a button under the answer waits.
        case answered(needsYou: Bool)
        case resolved, quiet, broke, stop
    }
    enum Effect: Equatable {
        /// Ask macOS; open the microphone; close it for good, or only while a button waits.
        case ask, open, close, rest
        /// Start writing down what is said; the sentence is over; forget it.
        case hear, settle, drop
        case send(String), hush
    }

    private(set) var state = State.off
    /// What you have said this turn, as far as it is known.
    private(set) var words = ""
    /// Said before a pause that turned out not to be the end.
    private var before = ""

    var on: Bool { state != .off }
    /// The microphone is, or is about to be, in use.
    var live: Bool { switch state { case .asking, .listening, .hearing, .settling, .thinking, .speaking: true; default: false } }

    mutating func on(_ e: Event) -> [Effect] {
        switch (e, state) {
        case (.stop, .off): return []
        case (.stop, _):
            self = TalkFlow()
            return [.close]
        case (.start(let told), .off), (.start(let told), .failed):
            words = ""; before = ""
            state = told ? .asking : .notice
            return told ? [.ask] : []
        case (.agree, .notice): state = .asking; return [.ask]
        case (.allowed, .asking): state = .listening; return [.open]
        case (.refused(let p), .notice), (.refused(let p), .asking): return fail(p)
        case (.refused(let p), _) where live: return fail(p)   // refused in the middle: say why, do not go on listening in vain
        case (.broke, _) where live: return fail(.broke)
        case (.quiet, .listening): return fail(.quiet)

        case (.voice(true), .listening):
            words = ""; before = ""; state = .hearing
            return [.hear]
        case (.voice(true), .speaking):   // you cut in: it stops at once and listens
            words = ""; before = ""; state = .hearing
            return [.hush, .hear]
        case (.voice(true), .settling):   // only a pause: go on, and keep what was said before it
            before = words; state = .hearing
            return [.drop, .hear]
        case (.voice(false), .hearing): state = .settling; return [.settle]

        case (.heard(let t), .hearing), (.heard(let t), .settling):
            words = joined(t)
            return []
        case (.words(let t), .settling), (.words(let t), .hearing):   // while hearing: the recognizer reached its own limit
            if !t.isEmpty { words = joined(t) }
            let said = Self.spoken(words)
            before = ""
            guard !said.isEmpty else { words = ""; state = .listening; return [.drop] }   // a cough, a door
            words = said; state = .thinking
            return [.drop, .send(said)]

        case (.sounding, .thinking): state = .speaking; return []
        case (.answered(let needsYou), .thinking), (.answered(let needsYou), .speaking):
            state = needsYou ? .waiting : .listening
            return needsYou ? [.rest] : []
        case (.resolved, .waiting): state = .listening; return [.open]
        default: return []
        }
    }

    private mutating func fail(_ p: Problem) -> [Effect] {
        self = TalkFlow(); state = .failed(p)
        return [.close]
    }
    private func joined(_ t: String) -> String { before.isEmpty ? t : t.isEmpty ? before : before + " " + t }

    /// What goes to the chat. Commands begin with a slash and are typed on purpose, so speech never makes one.
    static func spoken(_ t: String) -> String {
        var s = Substring(t.trimmingCharacters(in: .whitespacesAndNewlines))
        while let c = s.first, c == "/" || c.isWhitespace { s = s.dropFirst() }
        return s.contains { $0.isLetter || $0.isNumber } ? String(s) : ""
    }

    static func says(_ p: Problem) -> String {
        switch p {
        case .noMic: VoiceFlow.says(.noMic)
        case .noSpeech: VoiceFlow.says(.noSpeech)
        case .unavailable: VoiceFlow.says(.unavailable)
        case .dictationOff: VoiceFlow.says(.dictationOff)
        case .noAnswerer: L("No AI can answer right now. Pick one in the chat first.", "Chưa có AI nào trả lời được. Chọn một AI trong chat trước nhé.")
        case .broke: L("The sound was cut off. The microphone is closed.", "Âm thanh bị ngắt. Micro đã tắt.")
        case .quiet: L("Nobody spoke for a minute, so the microphone is closed.", "Một phút không ai nói nên tôi đã tắt micro.")
        }
    }
    static func settings(_ p: Problem) -> URL? {
        switch p { case .noMic: VoiceFlow.settings(.noMic); case .noSpeech: VoiceFlow.settings(.noSpeech); case .dictationOff: VoiceFlow.settings(.dictationOff); default: nil }
    }
}

/// Tells speech from quiet by loudness alone, 20 ms at a time. Nothing leaves the Mac until it says someone speaks.
struct TalkEar {
    enum Turn: Equatable { case began, ended }
    /// Seconds. `pause`: how long you may think in the middle of a sentence.
    struct Rules { var begin = 0.10, cutIn = 0.26, pause = 0.8, most = 50.0 }
    static let piece = 0.02
    /// Loudness out of 32,768. Below `least` nothing is speech, however quiet the room.
    static let least = 260.0, leastCutIn = 800.0

    var rules = Rules()
    /// The buddy is speaking: what is left of its own voice must not count as yours.
    var guarded = false
    private(set) var speaking = false
    /// The room when nobody speaks.
    private(set) var floor = 80.0
    private var loud = 0.0, still = 0.0, length = 0.0
    /// Seconds since you were last heard: how long ago the sentence really ended.
    var silence: Double { still }

    static func loudness(_ s: [Int16]) -> Double {
        guard !s.isEmpty else { return 0 }
        return (s.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(s.count)).squareRoot()
    }

    mutating func take(_ level: Double) -> Turn? {
        let start = guarded ? max(floor * 6, Self.leastCutIn) : max(floor * 3.5, Self.least)
        if !speaking {
            if level > start { loud += Self.piece } else {
                loud = max(0, loud - Self.piece * 2)
                if !guarded { floor += (level - floor) * (level < floor ? 0.2 : 0.02) }
            }
            guard loud >= (guarded ? rules.cutIn : rules.begin) else { return nil }
            speaking = true; still = 0; length = loud; loud = 0; guarded = false
            return .began
        }
        length += Self.piece
        // Softer than what starts a sentence still belongs to it.
        if level > max(floor * 2.2, Self.least * 0.6) { still = max(0, still - Self.piece * 4) } else { still += Self.piece }
        guard still >= rules.pause || length >= rules.most else { return nil }
        speaking = false; loud = 0
        return .ended
    }

    /// Over by other signs: the words stopped although the room is loud. That loudness is the room's from now on.
    mutating func over(room: Double? = nil) { speaking = false; loud = 0; if let room { floor = max(floor, min(room, 2_000)) } }
}

/// Cuts a growing answer into pieces to read, so the first sentence is heard while the rest is still being written.
struct TalkReader {
    private var taken = 0
    /// A first piece longer than this is cut at a comma: it is heard sooner.
    static let long = 45, short = 16

    /// `text`: the whole answer so far, as it is said (NowSpeaker.plain). `whole`: nothing more is coming.
    mutating func take(_ text: String, whole: Bool) -> [String] {
        let c = Array(text)
        guard taken < c.count else { return [] }
        var out: [String] = [], from = taken
        var i = from
        while i < c.count {
            let next = i + 1 < c.count ? c[i + 1] : nil
            // "3.5", "v1.2" and an ending that may still grow ("…") are not ends.
            let end = c[i] == "\n" || (".!?…".contains(c[i]) && (next?.isWhitespace ?? whole))
            let comma = from == 0 && ",;:".contains(c[i]) && next?.isWhitespace == true && i - from >= Self.short && sentence(c, from) > Self.long
            if end || comma { add(c[from...i], &out); from = i + 1 }
            i += 1
        }
        if whole, from < c.count { add(c[from...], &out); from = c.count }
        taken = from
        return out
    }
    private func sentence(_ c: [Character], _ from: Int) -> Int { (c[from...].firstIndex { ".!?…\n".contains($0) } ?? c.count) - from }
    private func add(_ s: ArraySlice<Character>, _ out: inout [String]) {
        let t = String(s).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains(where: { $0.isLetter || $0.isNumber }) { out.append(t) }
    }
}

/// One turn, from the end of your sentence to the first sound of the answer. Seconds on one clock.
struct TalkLap: Equatable {
    /// You really stopped; it was sure; the words were final; the first sentence was written; the first sound played.
    var quiet = 0.0, sure = 0.0, words = 0.0, sentence = 0.0, sound = 0.0
    var total: Double { sound - quiet }
    var parts: (end: Double, words: Double, model: Double, voice: Double) { (sure - quiet, words - sure, sentence - words, sound - sentence) }
    var line: String {
        func f(_ d: Double) -> String { String(format: "%.2f", d) }
        let p = parts
        return "end \(f(p.end)) | words \(f(p.words)) | model \(f(p.model)) | voice \(f(p.voice)) | total \(f(total))"
    }
}

/// Which AI answers while talking, and what the person has been told about it.
enum TalkAI: String {
    /// A model on this Mac, or the one picked in the chat.
    case here, chat

    /// The model on this Mac to talk with: the one used last, there or in the other app; else one that is not made for code.
    static func model(saved: String?, elsewhere: String?, have: [String]) -> String? {
        let low = { (s: String) in s.replacingOccurrences(of: ":latest", with: "").lowercased() }
        for want in [saved, elsewhere].compactMap({ $0 }) { if let m = have.first(where: { low($0) == low(want) }) { return m } }
        return have.first { !low($0).contains("code") } ?? have.first
    }

    /// The notice is shown again when the words or the sound go somewhere new.
    static func told(company: String, soundHere: Bool) -> String { company + (soundHere ? "|mac" : "|apple") }

    /// Added to what the AI is told: it is heard, not read.
    static let manner = """
        The user is talking with you by voice: their words come from speech recognition and may hold small mistakes, and your answer is \
        read aloud. Answer in one to three short spoken sentences. No lists, tables, links, code, emoji or Markdown. Ask back when a word \
        makes no sense. A spoken yes never approves anything: what needs approval has its own button.
        """
}
