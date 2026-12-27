import AVFoundation

/// The microphone and the speaker of a call. macOS's own voice processing takes the echo out, so it works without
/// headphones. In a call it runs only between "yes" and the end; the sound goes to the other Mac and nowhere else.
/// Talking with the buddy uses it too (BuddyTalkAudio.swift), for the same reason: it must not hear itself.
final class CallAudio: @unchecked Sendable {
    /// 20 ms of your voice, and how loud it is (0…1). Called on an audio thread.
    var onVoice: @Sendable ([Int16]) -> Void = { _ in }
    var onLevel: @Sendable (Double) -> Void = { _ in }
    /// The sound could not be opened, or went away and did not come back.
    var onBroken: @Sendable () -> Void = {}

    private let q = DispatchQueue(label: "call.audio")
    private let out: CallBuffer, times: Int, lock = NSLock()
    private var engine: AVAudioEngine?, watch: NSObjectProtocol?, on = false, muted = false, tries = 0

    /// `times`: what is played comes at so many times the call's rate.
    init(times: Int = 1) { self.times = times; out = CallBuffer(times: times) }

    func play(_ s: [Int16]) { out.put(s) }
    /// Not a sound more of what waits to be played.
    func hush() { out.clear() }
    /// Muted: nothing leaves this Mac.
    func mute(_ m: Bool) {
        lock.withLock { muted = m }
        q.async { [self] in engine?.inputNode.isVoiceProcessingInputMuted = m }
    }

    func start() { q.async { [self] in on = true; tries = 0; open() } }
    /// The microphone is let go at once.
    func stop() { q.async { [self] in on = false; close(); out.clear() } }

    private func open() {
        guard on, engine == nil else { return }
        let e = AVAudioEngine()
        do {
            let input = e.inputNode
            try input.setVoiceProcessingEnabled(true)
            input.isVoiceProcessingInputMuted = lock.withLock { muted }
            let from = input.outputFormat(forBus: 0)
            guard from.channelCount > 0, from.sampleRate > 0,
                  let heard = AVAudioFormat(standardFormatWithSampleRate: CallSound.rate * Double(times), channels: 1),
                  let mic = CallMic(from: from) else { throw ShareError.closed }
            let source = AVAudioSourceNode(format: heard) { [out] _, _, frames, list in
                let b = UnsafeMutableAudioBufferListPointer(list)
                if let p = b[0].mData?.assumingMemoryBound(to: Float.self) { out.take(p, Int(frames)) }
                return noErr
            }
            e.attach(source)
            e.connect(source, to: e.mainMixerNode, format: heard)
            input.installTap(onBus: 0, bufferSize: 1024, format: from) { [weak self] buffer, _ in
                guard let self else { return }
                for s in mic.take(buffer) {
                    if self.lock.withLock({ self.muted }) { self.onLevel(0); continue }
                    self.onLevel(CallSound.level(s)); self.onVoice(s)
                }
            }
            e.prepare()
            try e.start()
        } catch { return again() }
        engine = e
        // Headphones came or went: the engine stops, and starts again on the new device.
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) { [weak self, weak e] _ in
            guard let self else { return }
            self.q.asyncAfter(deadline: .now() + 0.3) {
                guard self.on, self.engine === e, e?.isRunning != true else { return }
                self.close(); self.tries = 0; self.open()
            }
        }
    }

    /// A device that is just being switched may refuse for a moment.
    private func again() {
        tries += 1
        guard tries < 4 else { on = false; return onBroken() }
        q.asyncAfter(deadline: .now() + 0.4) { [self] in open() }
    }

    private func close() {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}

/// Turns what the microphone gives (any rate, any number of channels) into 20 ms pieces of 16 kHz mono.
final class CallMic {
    private let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: CallSound.rate, channels: 1, interleaved: true)!
    private let one: AVAudioFormat, convert: AVAudioConverter
    private var rest: [Int16] = []

    init?(from: AVAudioFormat) {
        guard let one = AVAudioFormat(standardFormatWithSampleRate: from.sampleRate, channels: 1),
              let c = AVAudioConverter(from: one, to: to) else { return nil }
        self.one = one; convert = c
    }

    func take(_ b: AVAudioPCMBuffer) -> [[Int16]] {
        // Voice processing may show several channels; the first one is the cleaned voice.
        guard b.frameLength > 0, let raw = b.floatChannelData, let mono = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: b.frameLength),
              let room = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * to.sampleRate / one.sampleRate) + 32) else { return [] }
        mono.frameLength = b.frameLength
        let step = b.stride, p = mono.floatChannelData![0]
        for i in 0..<Int(b.frameLength) { p[i] = raw[0][i * step] }
        var given = false
        convert.convert(to: room, error: nil) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return mono
        }
        if let s = room.int16ChannelData { rest += UnsafeBufferPointer(start: s[0], count: Int(room.frameLength)) }
        var pieces: [[Int16]] = []
        while rest.count >= CallSound.samples { pieces.append(Array(rest.prefix(CallSound.samples))); rest.removeFirst(CallSound.samples) }
        return pieces
    }
}
