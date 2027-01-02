import CryptoKit
import Foundation

// Buddy to buddy: the rules of the wire, with no network and no files. ShareNet.swift moves the bytes.
//
// Who may send: your own Macs on Tailscale (the same Tailscale account, checked with `tailscale whois`), and any Mac
// on the LAN while you opened that for ten minutes. Every file is still asked about, yes or no. There is no code.
//
// Each Mac has its own signing key (Ed25519), kept in its keychain; its id is a fingerprint of that key. Each
// connection: both sides send a fresh X25519 key and sign everything said in the greeting, so nobody in the middle
// can swap a key or a name, and a Mac that once sent you a file is known again by its key, not by its name. The bytes
// are then sealed (ChaCha20-Poly1305) with keys for this connection only, one per direction, counted nonces: a frame
// that was changed, replayed or reordered fails to open and the connection ends.

enum ShareWire {
    static let port: UInt16 = 47820
    static let service = "_devbuddy._tcp"
    static let version = 1
    /// Said in "pong" from 1.29 on: this Mac knows pings and calls (ShareCall.swift). Older ones say nothing.
    static let calls = 2
    /// From 1.46 on: two Macs in step (Sync/).
    static let sync = 3
    /// Before both sides proved the key: small JSON only.
    static let plainMax = 4096
    /// A piece of a file.
    static let chunk = 256 * 1024
    /// A sealed frame: one piece, its kind byte and the seal.
    static let sealedMax = chunk + 64
    /// From the first byte to a proven key.
    static let helloWithin = 10.0
    /// Between two frames once the key is proven (the person may take a while to say yes).
    static let idle = 120.0
    /// A pairing code lives this long.
    static let pairFor = 120.0
    /// The person on the other Mac has this long to say yes.
    static let askFor = 60.0
    /// Filler accepted for measuring the speed, per connection.
    static let probeMax = 4 * 1024 * 1024
    /// Room left on the disk after the file.
    static let spare: Int64 = 1_000_000_000
    /// A sealed word, once the key is proven: room for a message.
    static let msgMax = 16 * 1024
    /// A message, in UTF-8 bytes.
    static let textMax = 4000
    /// A message waits this long for an answer, the first one from a LAN Mac included (it may be asked about).
    static let tellWithin = askFor + 15

    /// 4-byte length (big-endian), then the payload.
    static func frame(_ d: Data) -> Data {
        var n = UInt32(d.count).bigEndian
        return Data(bytes: &n, count: 4) + d
    }
    static func length(_ head: Data) -> Int {
        head.prefix(4).reduce(0) { $0 << 8 | Int($1) }
    }
}

/// Everything said on the wire, before and after the key: one shape, few fields used each time.
struct ShareMsg: Codable, Equatable {
    var t: String
    var id: String? = nil, name: String? = nil
    /// Public key, nonce, commitment or proof, base64.
    var k: String? = nil
    var addrs: [String]? = nil
    var file: String? = nil, size: Int64? = nil, folder: Bool? = nil
    var secs: Double? = nil, rate: Double? = nil, route: String? = nil
    var sha: String? = nil, why: String? = nil
    /// A message (t "say").
    var text: String? = nil
    /// A signing key (p) and a signature (sig), base64.
    var p: String? = nil, sig: String? = nil
    var v: Int? = nil

    func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    /// `max`: plainMax before the key, msgMax after it.
    static func read(_ d: Data, max: Int = ShareWire.plainMax) -> ShareMsg? {
        guard d.count <= max, let m = try? JSONDecoder().decode(ShareMsg.self, from: d), m.t.count <= 16 else { return nil }
        return m
    }
    var bytes: Data? { k.flatMap { Data(base64Encoded: $0) } }
    var signingKey: Data? { p.flatMap { Data(base64Encoded: $0) } }
    var signature: Data? { sig.flatMap { Data(base64Encoded: $0) } }
}

/// What a sealed frame carries.
enum ShareKind: UInt8 { case msg = 0, data = 1, filler = 2, voice = 3 }

enum ShareError: Error, Equatable {
    case closed, timeout, tooBig, garbled, sealBroken
    /// Not let in (not your Mac, the LAN is closed), or a signature was wrong.
    case refused
    /// The person said no, or the other Mac could not take it ("no", "busy", "space", "late").
    case declined(String)
    /// The file arrived different from what was sent.
    case damaged
    case cancelled
    /// An older Dev Buddy, without what was asked of it.
    case old
}

/// The keys of one connection, after both sides proved the paired key.
struct ShareSession {
    private let out: SymmetricKey, inn: SymmetricKey
    private var sent: UInt64 = 0, got: UInt64 = 0

    init(key: SymmetricKey, client: Data, server: Data, isClient: Bool) {
        let salt = client + server
        func k(_ info: String) -> SymmetricKey { HKDF<SHA256>.deriveKey(inputKeyMaterial: key, salt: salt, info: Data(info.utf8), outputByteCount: 32) }
        let c2s = k("devbuddy share v1 c2s"), s2c = k("devbuddy share v1 s2c")
        out = isClient ? c2s : s2c; inn = isClient ? s2c : c2s
    }

    private static func nonce(_ n: UInt64) -> ChaChaPoly.Nonce {
        var be = n.bigEndian
        return try! ChaChaPoly.Nonce(data: Data(count: 4) + Data(bytes: &be, count: 8))
    }

    mutating func seal(_ kind: ShareKind, _ body: Data) throws -> Data {
        guard body.count <= ShareWire.chunk, sent < .max else { throw ShareError.tooBig }
        let box = try ChaChaPoly.seal(Data([kind.rawValue]) + body, using: out, nonce: Self.nonce(sent))
        sent += 1
        return Data(box.ciphertext) + Data(box.tag)   // the nonce is counted on both sides, never sent
    }

    mutating func open(_ d: Data) throws -> (ShareKind, Data) {
        guard d.count >= 17, d.count <= ShareWire.sealedMax else { throw ShareError.tooBig }
        guard let box = try? ChaChaPoly.SealedBox(nonce: Self.nonce(got), ciphertext: d.dropLast(16), tag: d.suffix(16)),
              let plain = try? ChaChaPoly.open(box, using: inn), let first = plain.first, let kind = ShareKind(rawValue: first)
        else { throw ShareError.sealBroken }
        got += 1
        return (kind, Data(plain.dropFirst()))
    }
}

/// The greeting: who is who, and the keys of this connection.
enum ShareHello {
    static func nonce() -> Data { Data((0..<32).map { _ in UInt8.random(in: 0...255) }) }

    /// A Mac's id: the first 20 hex digits of the SHA-256 of its signing key. A name can be copied; this can't.
    static func id(_ signingKey: Data) -> String { String(SHA256.hash(data: signingKey).map { String(format: "%02x", $0) }.joined().prefix(20)) }

    /// Everything both sides said, in order, signed by each.
    static func transcript(clientEph: Data, serverEph: Data, clientKey: Data, serverKey: Data, clientName: String, serverName: String) -> Data {
        Data("devbuddy hello v2".utf8) + clientEph + serverEph + clientKey + serverKey + Data("\(clientName)|\(serverName)".utf8)
    }
    static func signed(_ t: Data, role: String) -> Data { Data("devbuddy sign v2 \(role)".utf8) + t }

    static func key(secret: SharedSecret, transcript t: Data) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(SHA256.hash(data: t)), sharedInfo: Data("devbuddy key v2".utf8), outputByteCount: 32)
    }
}

/// A name from the other Mac, made safe to save: no folders, no hidden or control characters (a right-to-left mark can
/// make "photo‮gpj.app" look like a picture), not hidden, not too long. Never overwrites.
enum ShareName {
    static let maxBytes = 200

    static func clean(_ raw: String) -> String {
        var s = String(String.UnicodeScalarView(raw.precomposedStringWithCanonicalMapping.unicodeScalars.compactMap { u -> Unicode.Scalar? in
            switch u.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: return nil
            default: return "/\\:".unicodeScalars.contains(u) ? "-" : u
            }
        }))
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while let f = s.first, f == "." || f == " " || f == "-" { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.utf8.count > maxBytes {
            let ext = (s as NSString).pathExtension, keep = ext.isEmpty || ext.utf8.count > 16 ? "" : "." + ext
            var stem = keep.isEmpty ? s : String(s.dropLast(keep.count))
            while stem.utf8.count + keep.utf8.count > maxBytes { stem.removeLast() }
            s = stem.trimmingCharacters(in: .whitespaces) + keep
        }
        return s.isEmpty ? "file" : s
    }

    /// "a.pdf", else "a 2.pdf", "a 3.pdf"…
    static func free(_ name: String, taken: (String) -> Bool) -> String {
        guard taken(name) else { return name }
        let ext = (name as NSString).pathExtension, stem = (name as NSString).deletingPathExtension
        for i in 2... {
            let n = ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)"
            if !taken(n) { return n }
        }
        return name
    }
}

/// A message from the other Mac, made safe to show: no control characters but line breaks and tabs, no marks that turn
/// text around or hide it, at most three empty lines in a row, not too long. Empty when nothing is left.
enum ShareText {
    /// The reactions there are: one tap each, nothing else is taken.
    static let reactions = ["👍", "❤️", "😂", "😮", "😢", "🙏"]

    /// A message id from the wire: a UUID, nothing else.
    static func noteID(_ s: String?) -> String? {
        guard let s, s.count == 36, let u = UUID(uuidString: s) else { return nil }
        return u.uuidString
    }

    /// Only emoji, at most three: shown large, without a bubble.
    static func onlyEmoji(_ s: String) -> Bool {
        let t = s.filter { !$0.isWhitespace }
        guard !t.isEmpty, t.count <= 3 else { return false }
        return t.allSatisfy { c in c.unicodeScalars.contains { $0.properties.isEmojiPresentation } || (c.unicodeScalars.count > 1 && c.unicodeScalars.first!.properties.isEmoji) }
    }

    static func clean(_ raw: String) -> String {
        var s = String(String.UnicodeScalarView(raw.precomposedStringWithCanonicalMapping.unicodeScalars.compactMap { u -> Unicode.Scalar? in
            if u == "\n" || u == "\t" { return u }
            if u == "\r" { return nil }
            // The joiner keeps emoji whole; every other format character (bidi marks, zero-width spaces) goes.
            if u.value == 0x200D || u.value == 0xFE0F { return u }
            switch u.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned: return nil
            case .lineSeparator, .paragraphSeparator: return "\n"
            default: return u
            }
        }))
        while s.contains("\n\n\n\n") { s = s.replacingOccurrences(of: "\n\n\n\n", with: "\n\n\n") }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.utf8.count > ShareWire.textMax { s.removeLast() }
        return s
    }
}

/// How long it will take, from a short measurement on the real connection.
enum ShareETA {
    /// Bytes a second, from `bytes` sent in `seconds`, less one round trip.
    static func rate(bytes: Int, seconds: Double, rtt: Double) -> Double {
        Double(bytes) / max(seconds - rtt, 0.001)
    }
    static func seconds(size: Int64, rate: Double, rtt: Double) -> Double {
        Double(size) / max(rate, 1) + rtt * 2
    }
    /// Times and speeds also come from the other Mac, and `Int(_:)` stops the app on a number it can't hold.
    private static func sane(_ v: Double, most: Double) -> Double { v.isNaN ? 0 : min(max(v, 0), most) }
    static func words(_ said: Double) -> String {
        let s = sane(said, most: 1e9)
        if s < 1.5 { return L("under 2 seconds", "dưới 2 giây") }
        if s < 60 { let n = Int(s.rounded()); return L("about \(n) seconds", "khoảng \(n) giây") }
        if s < 3600 {
            let m = Int(s / 60), r = Int(s) % 60
            return m < 10 && r >= 15 ? L("about \(m) min \(r / 15 * 15) s", "khoảng \(m) phút \(r / 15 * 15) giây") : L("about \(Int((s / 60).rounded())) minutes", "khoảng \(Int((s / 60).rounded())) phút")
        }
        let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
        return L("about \(h) h \(m) min", "khoảng \(h) giờ \(m) phút")
    }
    static func speed(_ rate: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(sane(rate, most: 1e15)), countStyle: .file) + "/s"
    }
}

/// Addresses another buddy may be reached at: private IPv4 only (LAN or Tailscale), so a peer cannot make this Mac
/// connect anywhere on the internet.
enum ShareAddr {
    static func octets(_ ip: String) -> [Int]? {
        let p = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 4 else { return nil }
        let n = p.compactMap { s -> Int? in s.count <= 3 && s.allSatisfy(\.isNumber) ? Int(s) : nil }
        return n.count == 4 && n.allSatisfy({ $0 <= 255 }) ? n : nil
    }
    static func tailnet(_ ip: String) -> Bool {
        guard let o = octets(ip) else { return false }
        return o[0] == 100 && (64...127).contains(o[1])
    }
    static func lan(_ ip: String) -> Bool {
        guard let o = octets(ip) else { return false }
        return o[0] == 10 || (o[0] == 172 && (16...31).contains(o[1])) || (o[0] == 192 && o[1] == 168)
    }
    /// Tailscale's IPv6 range, fd7a:115c:a1e0::/48.
    static func tailnet6(_ ip: String) -> Bool { ip.lowercased().hasPrefix("fd7a:115c:a1e0:") }
    /// IPv6 on the LAN: link-local (fe80::/10) or unique local (fc00::/7) other than Tailscale's. Bonjour often gives these.
    static func lan6(_ ip: String) -> Bool {
        let l = ip.lowercased()
        guard l.contains(":"), !tailnet6(l), let head = l.split(separator: ":").first, head.count == 4, let n = UInt16(head, radix: 16) else { return false }
        return (n & 0xffc0) == 0xfe80 || (n & 0xfe00) == 0xfc00
    }
    /// This Mac itself (the fake buddy in Tests/Share): treated like the LAN, so it is let in only while the LAN is open.
    static func loopback(_ ip: String) -> Bool { octets(ip)?.first == 127 }
    static func usable(_ list: [String]?) -> [String] {
        Array((list ?? []).filter { tailnet($0) || lan($0) }.prefix(8))
    }
}

/// Too many failed tries from one address: it is not listened to for a while.
struct ShareGate {
    static let most = 5, window = 600.0
    private var fails: [String: [Double]] = [:]

    mutating func failed(_ host: String, now: Double) {
        fails[host, default: []].append(now)
        fails = fails.mapValues { $0.filter { now - $0 < Self.window } }.filter { !$0.value.isEmpty }
    }
    func blocked(_ host: String, now: Double) -> Bool {
        (fails[host] ?? []).filter { now - $0 < Self.window }.count >= Self.most
    }
}
