import Foundation

// Buddy to buddy: a ping (a tap on the shoulder) and a voice call, on the same sealed connection as files and messages.
// No AppKit, no sound, no settings: the tests run both sides over a pipe. BuddyCalls asks the person and shows it,
// CallAudio has the microphone and the speaker.
//
// A Mac that knows pings and calls says so in its "pong" (v 2), so an older Dev Buddy is told apart before anything it
// would not understand is sent. Then:
//   ping   "nudge" → "ok" (why "quiet": a mark was left, nothing sounded) or "no"
//   call   "call" → "ringing" → "yes" or "no"; then voice both ways, "mute" on/off, "bye"
// Both sides say "here" every two seconds; eight seconds of nothing is a lost connection. No voice frame is sent, or
// taken, before the person called said yes.

/// How a call ended, seen from this Mac.
enum CallEnd: Equatable, Sendable {
    /// You hung up; they did; the line went quiet.
    case hungUp, theyHungUp, lost
    /// Before anyone spoke: they said no, nobody answered, the caller gave up.
    case declined, noAnswer, cancelled
    /// Never rang there: in another call, asked for quiet, you are not their friend, called too often.
    case busy, quiet, notFriend, often
    /// An older Dev Buddy without calls.
    case old

    /// The "why" of a "no".
    init(why: String?) {
        self = switch why { case "busy": .busy; case "quiet": .quiet; case "friend": .notFriend; case "often": .often; case "late": .noAnswer; default: .declined }
    }
}

/// What became of a ping on the Mac it was sent to.
enum Nudged: String, Sendable { case shown, quiet, often, friend }

/// How often one Mac may ping or call this one. This Mac keeps count, whatever the other one does.
struct CallGate: Sendable {
    static let pingGap = 30.0, callsPer = 300.0, calls = 4
    private var pinged: [String: Double] = [:], called: [String: [Double]] = [:]

    /// Seconds until `id` may ping again; nil when it may now.
    func wait(_ id: String, now: Double) -> Double? { pinged[id].flatMap { now - $0 < Self.pingGap ? Self.pingGap - (now - $0) : nil } }

    mutating func ping(_ id: String, now: Double) -> Bool {
        guard wait(id, now: now) == nil else { return false }
        pinged = pinged.filter { now - $0.value < Self.pingGap }
        pinged[id] = now
        return true
    }
    mutating func call(_ id: String, now: Double) -> Bool {
        called = called.mapValues { $0.filter { now - $0 < Self.callsPer } }.filter { !$0.value.isEmpty }
        guard (called[id]?.count ?? 0) < Self.calls else { return false }
        called[id, default: []].append(now)
        return true
    }
    /// You picked up: the calls before that no longer count against it.
    mutating func answered(_ id: String) { called[id] = nil }
}

extension ShareTalk {
    /// Whether the other Mac knows pings and calls, and the round trip to it in seconds. An older one throws `.old`.
    static func reachable(_ ch: ShareChannel) async throws -> Double {
        let t = Date()
        try await ch.say(ShareMsg(t: "ping"))
        guard (try await ch.hear("pong").v ?? 1) >= ShareWire.calls else { throw ShareError.old }
        return Date().timeIntervalSince(t)
    }

    /// Taps the person on the other Mac on the shoulder. `quiet`: it left a mark, nothing sounded there.
    static func nudge(_ ch: ShareChannel) async throws -> (rtt: Double, quiet: Bool) {
        let rtt = try await reachable(ch)
        try await ch.say(ShareMsg(t: "nudge"))
        let a = try await ch.hear()
        guard a.t == "ok" else { throw a.t == "no" ? ShareError.declined(a.why ?? "no") : ShareError.garbled }
        return (rtt, a.why == "quiet")
    }
}

/// Voice on the wire: 20 ms of 16 kHz mono, 16 bits, little-endian, after one byte for the format.
enum CallSound {
    static let rate = 16_000.0, samples = 320, format: UInt8 = 1

    static func pack(_ s: [Int16]) -> Data {
        var d = Data([format]); d.reserveCapacity(1 + s.count * 2)
        for v in s { d.append(UInt8(truncatingIfNeeded: v)); d.append(UInt8(truncatingIfNeeded: v >> 8)) }
        return d
    }
    /// nil: not a voice frame this Mac can play.
    static func unpack(_ d: Data) -> [Int16]? {
        let b = [UInt8](d)
        guard b.count == 1 + samples * 2, b[0] == format else { return nil }
        return (0..<samples).map { Int16(bitPattern: UInt16(b[1 + $0 * 2]) | UInt16(b[2 + $0 * 2]) << 8) }
    }
    /// 0…1, for the bar that shows the microphone is live.
    static func level(_ s: [Int16]) -> Double {
        guard !s.isEmpty else { return 0 }
        let mean = s.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(s.count)
        return min(1, mean.squareRoot() / 6000)
    }
}

/// Voice waiting to be played. Network frames come in bunches: it waits for 60 ms before it plays, plays silence when it
/// runs dry, and drops the oldest when more than 300 ms pile up, so the talk never drifts behind.
final class CallBuffer: @unchecked Sendable {
    static let start = 960, most = 4800, keep = 1600
    private let lock = NSLock()
    private var ring: [Int16], head = 0, count = 0, playing = false
    private let start: Int, most: Int, keep: Int
    /// `times`: how many times the call's rate it plays at; the times above stay the same.
    init(times: Int = 1) { start = Self.start * times; most = Self.most * times; keep = Self.keep * times; ring = [Int16](repeating: 0, count: most) }

    var waiting: Int { lock.withLock { count } }
    func put(_ s: [Int16]) {
        lock.withLock {
            for v in s.suffix(most) {
                if count == most { head = (head + count - keep) % most; count = keep }
                ring[(head + count) % most] = v; count += 1
            }
        }
    }
    /// Fills `n` samples, −1…1. Called on the audio thread: no allocation.
    func take(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        lock.lock(); defer { lock.unlock() }
        if !playing, count >= start { playing = true }
        for i in 0..<n {
            guard playing, count > 0 else { playing = false; out[i] = 0; continue }
            out[i] = Float(ring[head]) / 32768
            head = (head + 1) % most; count -= 1
        }
    }
    func clear() { lock.withLock { count = 0; playing = false } }
}

/// One call, either side. `run` reads until it ends; everything else may be called from any thread.
final class ShareCall: @unchecked Sendable {
    enum State: Equatable, Sendable { case connecting, ringing, talking }

    /// Seconds. The one called stops ringing first, so the caller hears "no answer" from it.
    struct Timing: Sendable {
        var beat = 2.0, silence = 8.0, ring = 40.0
    }

    let outgoing: Bool
    private let ch: ShareChannel, timing: Timing
    private let lock = NSLock()
    private var state: State, end: CallEnd?, heard = Date(), began = Date()
    /// Waiting to go, in order. Words are never dropped; voice older than 200 ms is, on a slow line.
    private var words: [ShareMsg] = [], voice: [Data] = [], last = false, lingers = false
    private let wake: AsyncStream<Void>, poke: AsyncStream<Void>.Continuation
    static let mostVoice = 10

    /// Set before `run`; called off the main thread.
    var onState: @Sendable (State) -> Void = { _ in }
    var onVoice: @Sendable ([Int16]) -> Void = { _ in }
    var onMuted: @Sendable (Bool) -> Void = { _ in }

    init(_ ch: ShareChannel, outgoing: Bool, timing: Timing = Timing()) {
        self.ch = ch; self.outgoing = outgoing; self.timing = timing
        state = outgoing ? .connecting : .ringing
        (wake, poke) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: What the person does

    /// The one called says yes or no.
    func answer(_ yes: Bool) {
        guard !outgoing else { return }
        guard yes else { return finish(.declined, ShareMsg(t: "no", why: "no")) }
        let ok = lock.withLock { () -> Bool in
            guard end == nil, state == .ringing else { return false }
            state = .talking; words.append(ShareMsg(t: "yes")); return true
        }
        if ok { poke.yield(); onState(.talking) }
    }
    func hangUp() {
        if !outgoing, lock.withLock({ state }) == .ringing { return answer(false) }
        finish(.hungUp, ShareMsg(t: "bye"))
    }
    /// Tells the other Mac, so it can show it. Not sending the voice is up to the caller.
    func mute(_ on: Bool) { say(ShareMsg(t: "mute", text: on ? "on" : "off")) }

    /// 20 ms from the microphone. Dropped unless both sides are talking.
    func speak(_ s: [Int16]) {
        let d = CallSound.pack(s)
        let ok = lock.withLock { () -> Bool in
            guard end == nil, state == .talking else { return false }
            voice.append(d)
            if voice.count > Self.mostVoice { voice.removeFirst(voice.count - Self.mostVoice) }
            return true
        }
        if ok { poke.yield() }
    }

    // MARK: Running

    /// Reads until the call is over and says how it ended. The connection is closed then.
    func run() async -> CallEnd {
        lock.withLock { heard = Date(); began = heard }
        let writer = Task { await write() }, clock = Task { await tick() }
        do {
            if outgoing {
                _ = try await ShareTalk.reachable(ch)
                say(ShareMsg(t: "call"))
            } else { say(ShareMsg(t: "ringing")) }
            // Read on for a moment after your own last word, until the other side closes.
            while true {
                let (kind, body) = try await ch.next()
                let over = lock.withLock { () -> Bool in heard = Date(); return end != nil }
                if !over { try hear(kind, body) }
                // The last word is out on both sides, or came from the other one: nothing more to wait for.
                else if kind == .msg, let m = ShareMsg.read(body, max: ShareWire.msgMax), m.t == "bye" || m.t == "no" { break }
                if lock.withLock({ end != nil && !lingers }) { break }
            }
        } catch {
            finish((error as? ShareError) == .old ? .old : .lost, nil)
        }
        clock.cancel()
        await writer.value
        ch.line.close()
        return lock.withLock { end } ?? .lost
    }

    private func hear(_ kind: ShareKind, _ body: Data) throws {
        let now = lock.withLock { state }
        switch kind {
        case .voice:
            guard now == .talking, let s = CallSound.unpack(body) else { throw ShareError.garbled }
            onVoice(s)
        case .msg:
            guard let m = ShareMsg.read(body, max: ShareWire.msgMax) else { throw ShareError.garbled }
            switch (m.t, now) {
            case ("here", _): break
            case ("ringing", .connecting) where outgoing: move(.ringing)
            case ("yes", .ringing) where outgoing: move(.talking)
            case ("no", .connecting) where outgoing, ("no", .ringing) where outgoing: finish(CallEnd(why: m.why), nil)
            case ("mute", .talking): onMuted(m.text == "on")
            case ("bye", .talking): finish(.theyHungUp, nil)
            case ("bye", _): finish(outgoing ? .declined : .cancelled, nil)
            default: throw ShareError.garbled
            }
        default: throw ShareError.garbled
        }
    }

    private func move(_ to: State) {
        guard lock.withLock({ () -> Bool in if end != nil { return false }; state = to; return true }) else { return }
        onState(to)
    }
    private func say(_ m: ShareMsg) {
        if lock.withLock({ () -> Bool in if end != nil { return false }; words.append(m); return true }) { poke.yield() }
    }

    /// The first end counts. `word` still goes to the other Mac, which closes the line once it has read it: closing here
    /// at once, with its voice still on the way, would reset the connection and the word would be lost. A Mac that does
    /// not close it is given a second.
    private func finish(_ e: CallEnd, _ word: ShareMsg?) {
        let first = lock.withLock { () -> Bool in
            guard end == nil else { return false }
            end = e; last = true; lingers = word != nil; voice = []
            if let word { words.append(word) } else { words = [] }
            return true
        }
        guard first else { return }
        poke.yield()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [ch] in ch.line.close() }
    }

    /// The only one that seals and sends: frames are counted, so they must leave in the order they were sealed.
    private func write() async {
        for await _ in wake {
            while true {
                let (word, sound, done) = lock.withLock { () -> (ShareMsg?, Data?, Bool) in
                    if !words.isEmpty { return (words.removeFirst(), nil, false) }
                    if !voice.isEmpty { return (nil, voice.removeFirst(), false) }
                    return (nil, nil, last)
                }
                do {
                    if let word { try await ch.say(word) }
                    else if let sound { try await ch.push(.voice, sound) }
                    else if done { if !lock.withLock({ lingers }) { ch.line.close() }; return }
                    else { break }
                } catch { return }   // the reader finds out why: a last word may still be waiting to be read
            }
        }
    }

    private func tick() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(timing.beat))
            if Task.isCancelled { return }
            let (quiet, rung, now) = lock.withLock { (Date().timeIntervalSince(heard), Date().timeIntervalSince(began), state) }
            if quiet > timing.silence { finish(.lost, nil); continue }
            if now != .talking, rung > timing.ring + (outgoing ? timing.silence : 0) {
                finish(.noAnswer, outgoing ? ShareMsg(t: "bye") : ShareMsg(t: "no", why: "late")); continue
            }
            // Before "call" only the ping is on its way, and its answer is what is being waited for.
            if now != .connecting { say(ShareMsg(t: "here")) }
        }
    }
}
