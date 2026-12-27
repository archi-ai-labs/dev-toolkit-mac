import AVFoundation

/// Its voice, worked out here from plain waves: a soft meow, two beeps for the robot, or a short growl for the troll. No sound files.
final class CreatureVoice {
    private static let rate = 44_100.0
    private var players: [Creature.Kind: [AVAudioPlayer]] = [:], next = 0

    /// One of three that differ a little, so it does not sound like a machine.
    func say(_ kind: Creature.Kind) {
        if players[kind] == nil { players[kind] = [0, 1, 2].compactMap { try? AVAudioPlayer(data: Self.file(Self.wave(kind, $0))) } }
        guard let all = players[kind], !all.isEmpty else { return }
        next = (next + 1) % all.count
        all[next].volume = 0.35; all[next].currentTime = 0; all[next].play()
    }

    static func wave(_ kind: Creature.Kind, _ which: Int) -> [Float] { switch kind { case .cat: meow(which); case .robot: beeps(which); case .troll: growl(which) } }

    private static func meow(_ which: Int) -> [Float] {
        let long = [0.52, 0.62, 0.44][which], high = [1, 0.93, 1.09][which], n = Int(long * rate)
        /// Along a line of points: u, value.
        func along(_ u: Double, _ p: [(Double, Double)]) -> Double {
            guard let i = p.indices.dropFirst().first(where: { u <= p[$0].0 }) else { return p[p.count - 1].1 }
            let t = (u - p[i - 1].0) / (p[i].0 - p[i - 1].0), s = t * t * (3 - 2 * t)
            return p[i - 1].1 + (p[i].1 - p[i - 1].1) * s
        }
        var turn = 0.0, out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let u = Double(i) / Double(n), pitch = high * along(u, [(0, 520), (0.35, 760), (0.6, 720), (1, 430)]) * (1 + 0.012 * sin(2 * .pi * 6.5 * u * long))
            turn += pitch / rate
            // The mouth: closed for the m, wide for the a, round for the o.
            let first = along(u, [(0, 320), (0.4, 950), (1, 480)]), second = along(u, [(0, 2300), (0.4, 1750), (1, 850)])
            var v = 0.0
            for k in 1...12 where pitch * Double(k) < 9_000 {
                let f = pitch * Double(k), near = { (c: Double, w: Double) in 1 / (1 + pow((f - c) / w, 2)) }
                v += sin(2 * .pi * turn * Double(k)) * (near(first, 260) + 0.6 * near(second, 320) + 0.04) / sqrt(Double(k))
            }
            out[i] = Float(v * along(u, [(0, 0), (0.1, 0.45), (0.35, 1), (0.65, 0.8), (1, 0)]))
        }
        return even(out)
    }

    private static func beeps(_ which: Int) -> [Float] {
        let notes = [[880.0, 1174.7], [987.8, 1318.5], [1174.7, 880]][which]
        return even(notes.flatMap { f in (0..<Int(0.13 * rate)).map { i in
            let t = Double(i) / rate, u = t / 0.13, wave = sin(2 * .pi * f * t) + 0.28 * sin(6 * .pi * f * t) + 0.12 * sin(10 * .pi * f * t)
            return Float(wave * min(1, u / 0.08) * min(1, (1 - u) / 0.35))
        } })
    }
    /// Deep and rough: a low voice that shakes, through a throat that opens and closes, with breath in it.
    private static func growl(_ which: Int) -> [Float] {
        let long = [0.62, 0.74, 0.52][which], deep = [78.0, 70, 86][which], n = Int(long * rate)
        var turn = 0.0, seed: UInt32 = 7, air = 0.0, out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let u = Double(i) / Double(n), t = Double(i) / rate, pitch = deep * (1.15 - 0.35 * u) * (1 + 0.03 * sin(2 * .pi * 5 * t))
            turn += pitch / rate
            seed = seed &* 1_664_525 &+ 1_013_904_223
            air += (Double(seed >> 8) / 8_388_608 - 1 - air) * 0.12
            let throat = 380 + 330 * sin(.pi * min(1, u * 1.3))
            var v = 0.0
            for k in 1...22 { let f = pitch * Double(k); v += sin(2 * .pi * turn * Double(k) + Double(k * k) * 0.7) * (1 / (1 + pow((f - throat) / 230, 2)) + 0.3 / Double(k)) }
            let rough = 0.62 + 0.38 * sin(2 * .pi * 27 * t + 2 * sin(2 * .pi * 9 * t))
            out[i] = Float((v * rough + air * 1.6) * min(1, u / 0.12) * min(1, (1 - u) / 0.4))
        }
        return even(out)
    }
    private static func even(_ w: [Float]) -> [Float] { let top = max(w.reduce(0) { max($0, abs($1)) }, 1e-6); return w.map { $0 / top * 0.8 } }

    /// A plain WAV file, one channel, 16 bits.
    private static func file(_ w: [Float]) -> Data {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); put(UInt32(36 + w.count * 2)); d.append(Data("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16)); d.append(Data("data".utf8)); put(UInt32(w.count * 2))
        for v in w { put(Int16(max(-1, min(1, v)) * 32_000)) }
        return d
    }
}
