import AppKit
import AVFoundation
import Combine
import SwiftUI

// Pings and voice calls with other buddies: who may, whether this is a good moment, the ringing, and the card beside the
// buddy. The wire is ShareCall, the sound CallAudio. Only your own Macs and trusted friends; never picked up by itself.
// While you are quiet, focusing or presenting nothing sounds and nothing shows: a mark waits in Messages.

/// What the card shows. Changed only by BuddyCalls.
@MainActor final class CallModel: ObservableObject {
    enum Stage: Equatable { case connecting, ringing, incoming, talking, over }
    /// How it ended, in words. `again`: calling once more makes sense. `mic`: the microphone is not allowed.
    struct Outcome: Equatable { var title: String, detail = "", ok = false, again = false, mic = false }

    @Published var stage = Stage.over
    @Published var peer: SharePeer?
    @Published var until = Date()
    @Published var began = Date()
    @Published var muted = false
    @Published var theirMuted = false
    @Published var level = 0.0
    @Published var outcome: Outcome?
    weak var owner: BuddyCalls?
    var name: String { peer.map { ShareSelf.label($0.id, $0.name, device: $0.device) } ?? "" }
}

@MainActor final class BuddyCalls {
    private weak var company: BuddyCompany?
    private let hub: ShareHub
    private weak var messages: BuddyMessages?
    let model = CallModel()
    private var window: BesidePanel<CallCard>?
    private var gate = CallGate(), sent = CallGate()
    private let audio = CallAudio(), bell = CallBell()
    /// The call on now; `turn` tells its news from that of one that is over.
    private var call: ShareCall?, dialing: Task<Void, Never>?, turn = 0, answering = false
    private var watching: AnyCancellable?, hide: Timer?, pinging = Set<String>()
    /// Windows the card must not cover: the share sheet, the messages, the chat. Set by BuddyController.
    var avoid: () -> [CGRect] = { [] }
    /// A call was picked up: the buddy's own microphone is let go.
    var onTalking: () -> Void = {}

    init(company: BuddyCompany, hub: ShareHub, messages: BuddyMessages) {
        self.company = company; self.hub = hub; self.messages = messages
        model.owner = self
        // The card is measured once it has drawn the new stage, never in the middle of the change.
        watching = model.$stage.map { _ in () }.merge(with: model.$outcome.map { _ in () }).receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { if self?.window?.isVisible == true { self?.resize() } } }
        hub.nudge = { [weak self] p in await self?.pinged(p) ?? .friend }
        hub.call = { [weak self] ch, p in
            guard let self else { try? await ch.say(ShareMsg(t: "no", why: "friend")); return }
            await self.incoming(ch, p)
        }
    }

    var live: Bool { model.stage != .over }

    func stop() {
        hangUp()
        turn += 1; call = nil; dialing?.cancel()
        audio.stop(); bell.stop(); hide?.invalidate()
        model.stage = .over
        window?.close(); window = nil
    }

    // MARK: Pings

    /// Your ping: the other buddy looks up and sounds once. What became of it stays in the conversation.
    func ping(_ id: String) {
        guard let messages, let peer = messages.peer(id), !pinging.contains(id) else { return }
        let name = ShareSelf.label(peer.id, peer.name, device: peer.device), now = Date().timeIntervalSince1970
        if let left = sent.wait(id, now: now) {
            company?.sign(L("Pinged just now. Again in \(Int(left.rounded(.up))) s", "Vừa ping xong. Ping lại sau \(Int(left.rounded(.up))) giây"), icon: "clock") {}
            return
        }
        guard let to = messages.reach(id) else { return pingFailed(peer, CallWords.away(name)) }
        pinging.insert(id)
        Task {
            defer { pinging.remove(id) }
            do {
                let r = try await hub.ping(to)
                _ = sent.ping(id, now: Date().timeIntervalSince1970)
                let ms = max(1, Int((r.rtt * 1000).rounded()))
                let words = r.quiet ? L("\(name) is busy: your ping waits in their messages", "\(name) đang bận: ping chờ trong Tin nhắn bên đó")
                                    : L("\(name) got your ping · \(ms) ms", "\(name) đã nhận ping · \(ms) ms")
                messages.event(.ping, with: peer, mine: true, ok: true, why: r.quiet ? L("busy, left a mark", "đang bận, để lại dấu") : "\(ms) ms")
                if !messages.viewing(id) { company?.sign(words, icon: r.quiet ? "moon" : "checkmark.circle") { [weak self] in self?.messages?.open(id) } }
            } catch { pingFailed(peer, CallWords.pingWhy(error, name)) }
        }
    }

    private func pingFailed(_ p: SharePeer, _ why: String) {
        messages?.event(.ping, with: p, mine: true, ok: false, why: why)
        if messages?.viewing(p.id) != true { company?.sign(why, icon: "exclamationmark.circle") { [weak messages] in messages?.open(p.id) } }
    }

    /// Someone pings this Mac.
    private func pinged(_ p: SharePeer) -> Nudged {
        guard Self.may(p) else { return .friend }
        guard gate.ping(p.id, now: Date().timeIntervalSince1970) else { return .often }
        messages?.event(.ping, with: p, mine: false, ok: true)
        // In a call the card is up and you are talking: the mark is enough.
        if company?.hushed != false || live { return .quiet }
        bell.ping()
        company?.nudged()
        let name = ShareSelf.label(p.id, p.name, device: p.device)
        if messages?.viewing(p.id) != true { company?.sign(L("\(name) pings you", "\(name) ping bạn"), icon: "hand.wave.fill") { [weak messages] in messages?.open(p.id) } }
        Self.announce(L("\(name) pings you", "\(name) ping bạn"))
        return .shown
    }

    private static func may(_ p: SharePeer) -> Bool { p.trust == .mine || p.trust == .friend }

    // MARK: Calling

    func dial(_ id: String) {
        guard !live else { return show() }
        guard let messages, let peer = messages.peer(id) else { return }
        begin(peer, .connecting)
        let mine = turn
        Self.microphone { [weak self] ok in
            guard let self, self.turn == mine, self.model.stage == .connecting else { return }
            guard ok else { return self.over(CallWords.noMic) }
            guard let to = messages.reach(id) else { return self.missed(CallWords.away(self.model.name)) }
            self.dialing = Task { await self.dial(to, turn: mine) }
        }
    }

    private func dial(_ to: ShareTarget, turn mine: Int) async {
        let ch: ShareChannel
        do { ch = try await hub.connect(to) } catch {
            guard turn == mine, model.stage == .connecting else { return }
            return missed(CallWords.connectWhy(error, model.name))
        }
        // Cancelled while it was connecting.
        guard turn == mine, model.stage == .connecting else { ch.line.close(); return }
        await run(ShareCall(ch, outgoing: true), turn: mine)
    }

    private func incoming(_ ch: ShareChannel, _ p: SharePeer) async {
        func no(_ why: String) async { try? await ch.say(ShareMsg(t: "no", why: why)) }
        guard Self.may(p) else { return await no("friend") }
        // Both called at the same time: the one with the smaller id goes through, on both Macs.
        let crossed = model.peer?.id == p.id && (model.stage == .connecting || model.stage == .ringing)
        if crossed, ShareSelf.me.id < p.id { return await no("busy") }
        guard gate.call(p.id, now: Date().timeIntervalSince1970) else { return await no("often") }
        if live, !crossed {
            messages?.event(.missed, with: p, mine: false, ok: true, why: L("you were in a call", "bạn đang có cuộc gọi khác"))
            return await no("busy")
        }
        if !crossed, company?.hushed != false {
            messages?.event(.missed, with: p, mine: false, ok: true, why: L("you were busy", "lúc bạn đang bận"))
            return await no("quiet")
        }
        if crossed { let old = call; turn += 1; call = nil; dialing?.cancel(); old?.hangUp() }
        begin(p, .incoming)
        model.until = Date().addingTimeInterval(ShareCall.Timing().ring)
        bell.ring()
        company?.nudged()
        Self.announce(L("\(model.name) is calling", "\(model.name) đang gọi"))
        await run(ShareCall(ch, outgoing: false), turn: turn)
    }

    private func run(_ c: ShareCall, turn mine: Int) async {
        call = c
        c.onState = { [weak self] s in Task { @MainActor in self?.moved(s, mine) } }
        c.onVoice = { [audio] s in audio.play(s) }
        c.onMuted = { [weak self] on in Task { @MainActor in if self?.turn == mine { self?.model.theirMuted = on } } }
        audio.onVoice = { [weak c] s in c?.speak(s) }
        audio.onLevel = { [weak self] l in Task { @MainActor in self?.heard(l, mine) } }
        audio.onBroken = { [weak self] in Task { @MainActor in if self?.turn == mine { self?.broken = true; self?.call?.hangUp() } } }
        let end = await c.run()
        if turn == mine { ended(end) }
    }
    private var broken = false

    private func moved(_ s: ShareCall.State, _ mine: Int) {
        guard turn == mine, live else { return }
        switch s {
        case .connecting: break
        case .ringing: model.stage = .ringing; model.until = Date().addingTimeInterval(ShareCall.Timing().ring); bell.wait()
        case .talking:
            bell.stop(); onTalking()
            model.began = Date(); model.stage = .talking
            audio.mute(model.muted); audio.start()
        }
    }

    /// Ten times a second is enough for a bar.
    private func heard(_ l: Double, _ mine: Int) {
        guard turn == mine, model.stage == .talking, Date().timeIntervalSince(lastLevel) > 0.1 else { return }
        lastLevel = Date()
        let to = model.muted ? 0 : l
        if abs(to - model.level) > 0.02 { model.level = to }
    }
    private var lastLevel = Date.distantPast

    // MARK: The buttons

    /// You pick up. The microphone is asked for now, if macOS has not been asked before; it opens only once allowed.
    func answer() {
        guard model.stage == .incoming, !answering, let c = call else { return }
        answering = true; bell.stop()
        let mine = turn
        Self.microphone { [weak self] ok in
            guard let self else { return }
            self.answering = false
            guard self.turn == mine, self.model.stage == .incoming else { return }
            guard ok else { self.refusedMic = true; return c.answer(false) }
            if let id = self.model.peer?.id { self.gate.answered(id) }
            c.answer(true)
        }
    }
    private var refusedMic = false

    /// Decline, cancel or hang up, whichever it is now.
    func hangUp() {
        guard live else { return }
        guard let call else {
            // Not connected yet: nothing rang there.
            dialing?.cancel(); turn += 1
            return close()
        }
        audio.stop(); bell.stop()   // at once, whatever the line does
        call.hangUp()
    }
    func mute() { model.muted.toggle(); if model.muted { model.level = 0 }; audio.mute(model.muted); call?.mute(model.muted) }
    func again() { if let id = model.peer?.id { dial(id) } }
    /// The ✕ on the card: only when the call is over.
    func close() {
        bell.stop(); hide?.invalidate()
        model.stage = .over; model.outcome = nil
        window?.orderOut(nil); company?.calling = false
    }

    // MARK: Over

    private func begin(_ p: SharePeer, _ s: CallModel.Stage) {
        turn += 1; hide?.invalidate(); broken = false; refusedMic = false; answering = false
        call = nil
        model.peer = p; model.muted = false; model.theirMuted = false; model.level = 0; model.outcome = nil
        model.stage = s
        company?.calling = true
        show()
    }

    private func ended(_ e: CallEnd) {
        audio.stop(); bell.stop()
        let was = model.stage, name = model.name, secs = Date().timeIntervalSince(model.began)
        guard let p = model.peer else { return }
        let mine = call?.outgoing ?? true
        call = nil
        if was == .talking {
            messages?.event(.call, with: p, mine: mine, ok: true, secs: secs)
            bell.end()
            if broken { return over(CallWords.noSound) }
            return over(e == .lost ? .init(title: L("Connection lost", "Mất kết nối"), detail: L("The line to \(name) went quiet after \(CallWords.clock(secs)).", "Đường truyền tới \(name) bị ngắt sau \(CallWords.clock(secs))."), again: true)
                                   : .init(title: L("Call ended", "Đã kết thúc"), detail: CallWords.clock(secs), ok: true))
        }
        if was == .incoming {
            messages?.event(e == .declined ? .declined : .missed, with: p, mine: false, ok: true, seen: e == .declined)
            if refusedMic { return over(CallWords.noMic) }
            if e == .declined { return close() }
            return over(.init(title: L("Missed call", "Cuộc gọi nhỡ"), detail: name, again: true))
        }
        if e == .hungUp {   // you gave up
            messages?.event(.missed, with: p, mine: true, ok: true, why: L("cancelled", "đã huỷ"))
            return close()
        }
        missed(CallWords.why(e, name), again: e != .old && e != .notFriend)
    }

    /// Your call did not get through. `again`: false when calling once more would end the same way.
    private func missed(_ why: String, again: Bool = true) {
        if let p = model.peer { messages?.event(.missed, with: p, mine: true, ok: false, why: why) }
        over(.init(title: L("Call not connected", "Chưa gọi được"), detail: why, again: again))
    }

    private func over(_ o: CallModel.Outcome) {
        audio.stop(); bell.stop(); call = nil
        model.outcome = o; model.stage = .over
        company?.calling = false
        show()
        // Good news goes by itself; what needs a look stays longer. The conversation keeps both.
        hide = Timer.scheduledTimer(withTimeInterval: o.ok ? 4 : 20, repeats: false) { [weak self] _ in MainActor.assumeIsolated { if self?.live == false { self?.close() } } }
    }

    // MARK: The card

    private func show() {
        if window == nil { window = BesidePanel(CallCard(m: model), shadow: true) }
        window?.appearance = BuddyTheme.now.appearance
        resize()
        window?.orderFrontRegardless()
    }
    private func resize() {
        guard let w = window else { return }
        w.setContentSize(w.show(CallCard(m: model)))
        place()
    }
    func place() {
        guard let w = window, let o = company?.beside(w.frame.size, clear: avoid()) else { return }
        w.setFrameOrigin(o)
    }

    // MARK: The microphone

    /// Asked for on the first call, never before.
    private static func microphone(_ done: @escaping @MainActor (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: done(true)
        case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { ok in Task { @MainActor in done(ok) } }
        default: done(false)
        }
    }
    func openMicSettings() { Permissions.openSettings(.microphone); close() }

    private static func announce(_ s: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// macOS's own sounds, at the volume the person chose for alerts and music.
@MainActor final class CallBell {
    private var timer: Timer?, sound: NSSound?
    private func play(_ name: String, _ volume: Float) {
        sound?.stop()
        sound = NSSound(named: name)?.copy() as? NSSound
        sound?.volume = volume; sound?.play()
    }
    private func loop(_ name: String, _ volume: Float, every s: Double) {
        stop(); play(name, volume)
        timer = Timer.scheduledTimer(withTimeInterval: s, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.play(name, volume) } }
    }
    func ping() { play("Ping", 0.7) }
    /// Someone calls you.
    func ring() { loop("Glass", 0.9, every: 1.8) }
    /// It rings over there.
    func wait() { loop("Tink", 0.3, every: 2.5) }
    func end() { stop(); play("Pop", 0.5) }
    func stop() { timer?.invalidate(); timer = nil; sound?.stop(); sound = nil }
}

/// Why it did not work, in words.
enum CallWords {
    static func clock(_ s: Double) -> String { let n = max(0, Int(s)); return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60) }

    static func away(_ name: String) -> String { L("\(name) can't be reached. Its Dev Buddy may be off or on another network.", "Chưa kết nối được \(name). Có thể Dev Buddy bên đó đang tắt hoặc ở mạng khác.") }
    static func old(_ name: String) -> String { L("\(name) has an older Dev Buddy without pings and calls. Update it there first.", "Dev Buddy bên \(name) là bản cũ, chưa có ping và gọi. Cần cập nhật bên đó trước.") }
    static func friend(_ name: String) -> String { L("\(name) has not marked this Mac as a trusted friend yet.", "\(name) chưa đánh dấu máy này là bạn tin cậy.") }
    static func other(_ name: String) -> String { L("Another Mac answered in place of \(name), so nothing was sent.", "Một máy khác trả lời thay cho \(name) nên không gửi gì.") }

    static func why(_ e: CallEnd, _ name: String) -> String {
        switch e {
        case .declined: L("\(name) declined.", "\(name) đã từ chối.")
        case .noAnswer: L("\(name) did not answer. They will see a missed call.", "\(name) không trả lời. Bên đó sẽ thấy cuộc gọi nhỡ.")
        case .busy: L("\(name) is in another call.", "\(name) đang có cuộc gọi khác.")
        case .quiet: L("\(name) is busy and did not ring. They will see a missed call.", "\(name) đang bận nên máy không đổ chuông. Bên đó sẽ thấy cuộc gọi nhỡ.")
        case .often: L("You called \(name) several times just now. Try again in a few minutes.", "Bạn vừa gọi \(name) nhiều lần. Thử lại sau vài phút.")
        case .notFriend: friend(name)
        case .old: old(name)
        default: L("The connection to \(name) was lost.", "Mất kết nối tới \(name).")
        }
    }
    /// Before anything was asked: it could not be reached, or it closed the door.
    static func connectWhy(_ e: Error, _ name: String) -> String { (e as? ShareError) == .refused ? other(name) : away(name) }

    static func pingWhy(_ e: Error, _ name: String) -> String {
        switch e as? ShareError {
        case .old: old(name)
        case .declined("friend"): friend(name)
        case .declined("often"): L("You pinged \(name) a moment ago. Wait 30 seconds.", "Bạn vừa ping \(name). Đợi 30 giây nhé.")
        case .refused: other(name)
        default: away(name)
        }
    }

    @MainActor static var noMic: CallModel.Outcome { .init(title: L("Microphone is off", "Chưa được dùng micro"), detail: L("Dev Buddy needs the microphone for calls. Allow it in System Settings, then call again.", "Gọi thoại cần micro. Cho phép trong Cài đặt hệ thống rồi gọi lại."), mic: true) }
    @MainActor static var noSound: CallModel.Outcome { .init(title: L("Sound stopped", "Mất âm thanh"), detail: L("The microphone or speaker could not be opened. Check the sound device, then call again.", "Không mở được micro hoặc loa. Kiểm tra thiết bị âm thanh rồi gọi lại."), again: true) }
}

// MARK: The card

struct CallCard: View {
    @ObservedObject var m: CallModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let p = m.peer { ShieldIcon(trust: p.trust, size: 28).hint(ShareSheetView.shieldHint(p.trust)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    status.font(.system(size: 12)).foregroundStyle(Tone.quiet)
                }
                Spacer(minLength: 0)
                if m.stage == .incoming { CountdownRing(until: m.until, total: ShareCall.Timing().ring) }
                if m.stage == .over { IconButton("xmark", L("Close", "Đóng")) { m.owner?.close() } }
            }
            if m.stage == .talking { microphone }
            if m.stage != .over || m.outcome?.again == true || m.outcome?.mic == true { buttons }
        }
        .padding(12)
        .frame(width: 280, alignment: .leading)
        .font(.system(size: 13)).foregroundStyle(Tone.ink)
        .buddyHints()
        .buddySurface(radius: BuddyTheme.now.inner)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Call with \(m.name)", "Cuộc gọi với \(m.name)"))
    }

    private var title: String { m.stage == .over ? m.outcome?.title ?? "" : m.name }

    @ViewBuilder private var status: some View {
        switch m.stage {
        case .connecting: Text(L("Connecting…", "Đang kết nối…"))
        case .ringing: Text(L("Ringing…", "Đang đổ chuông…"))
        case .incoming: Text(L("is calling you", "đang gọi bạn"))
        case .talking:
            HStack(spacing: 6) {
                TimelineView(.periodic(from: m.began, by: 1)) { c in Text(CallWords.clock(c.date.timeIntervalSince(m.began))).monospacedDigit() }
                if m.theirMuted { Label(L("their mic is off", "bên kia tắt mic"), systemImage: "mic.slash") }
            }
        case .over: Text(m.outcome?.detail ?? "").fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Always there while the microphone is open: what it is doing, and a bar that moves with your voice.
    private var microphone: some View {
        HStack(spacing: 8) {
            Image(systemName: m.muted ? "mic.slash.fill" : "mic.fill").font(.system(size: 12)).foregroundStyle(m.muted ? Tone.quiet : Tone.ok).frame(width: 16).accessibilityHidden(true)
            Text(m.muted ? L("Mic off", "Mic đang tắt") : L("Mic on", "Mic đang bật")).font(.system(size: 12, weight: .medium))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tone.line)
                    Capsule().fill(Tone.ok).frame(width: g.size.width * m.level).opacity(m.level > 0.01 ? 1 : 0)
                }
            }
            .frame(height: 4).accessibilityHidden(true)
        }
        .padding(.horizontal, 10).frame(minHeight: 30)
        .background(Tone.pill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
        .hint(m.muted ? L("Nothing you say leaves this Mac", "Tiếng của bạn không rời khỏi máy này") : L("\(m.name) hears you; nothing is recorded", "\(m.name) đang nghe bạn nói; không ghi âm"))
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            switch m.stage {
            case .connecting, .ringing: Choice(L("Cancel call", "Huỷ cuộc gọi"), raised: true) { m.owner?.hangUp() }
            case .incoming:
                Choice(L("Answer", "Nghe"), main: true) { m.owner?.answer() }
                Choice(L("Decline", "Từ chối"), raised: true) { m.owner?.hangUp() }
            case .talking:
                Choice(L("Hang up", "Gác máy"), main: true) { m.owner?.hangUp() }
                Choice(m.muted ? L("Turn mic on", "Bật mic") : L("Turn mic off", "Tắt mic"), raised: true) { m.owner?.mute() }
            case .over:
                if m.outcome?.mic == true { Choice(L("Open Settings", "Mở Cài đặt"), main: true) { m.owner?.openMicSettings() } }
                else { Choice(L("Call again", "Gọi lại"), main: true) { m.owner?.again() } }
            }
        }
    }
}
