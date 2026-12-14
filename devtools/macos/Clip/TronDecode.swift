import CryptoKit
import Foundation

/// An optional rule of the ⌃⇧T T decoder. Each has a stable id, so Settings can switch it off
/// and later rules (written by hand or by an AI) can sit beside it.
struct DecodeRule {
    let id: String
    let name: () -> String
    let detail: () -> String
}

/// TRON values in a selection: a wallet address (base58 `T…` or hex `41…`) and a 64-hex hash.
/// Pure and offline. A hash is never looked up: it may be a transaction, a block or a private key,
/// so the panel only offers links the user chooses to open.
enum TronDecode {
    static let addressRule = DecodeRule(id: "tron.address",
                                        name: { L("TRON wallet address", "Địa chỉ ví TRON") },
                                        detail: { L("T… ↔ hex 41…, with Tronscan and Nile links", "T… ↔ hex 41…, kèm link Tronscan và Nile") })
    static let hashRule = DecodeRule(id: "tron.hash",
                                     name: { L("64-hex hash", "Mã băm 64 hex") },
                                     detail: { L("Transaction or block, with Tronscan and Nile links", "Giao dịch hoặc block, kèm link Tronscan và Nile") })

    static let mainnet = "https://tronscan.org/#"
    static let nile = "https://nile.tronscan.org/#"

    // MARK: Address

    static func address(_ s: String) -> Decoded? {
        let base58: String, hex: String
        if s.range(of: #"^T[1-9A-HJ-NP-Za-km-z]{33}$"#, options: .regularExpression) != nil, let h = hexAddress(fromBase58: s) {
            base58 = s; hex = h
        } else if s.range(of: #"^(0x)?41[0-9a-fA-F]{40}$"#, options: .regularExpression) != nil {
            hex = String(s.suffix(42)).lowercased()
            guard let b = base58Address(fromHex: hex) else { return nil }
            base58 = b
        } else { return nil }
        return Decoded(kind: L("TRON address", "Địa chỉ TRON"),
                       rows: [.init(label: "Hex", value: hex),
                              .init(label: "Base58", value: base58),
                              .init(label: L("EVM (20 bytes)", "EVM (20 byte)"), value: "0x" + hex.dropFirst(2))],
                       copy: hex, copyLabel: "hex",
                       links: links(L("Wallet", "Ví"), "address/\(base58)"))
    }

    /// `T…` → `41…` (lowercase), or nil when the checksum is wrong or the prefix is not mainnet 0x41.
    static func hexAddress(fromBase58 s: String) -> String? {
        guard let bytes = base58Decode(s), bytes.count == 25, bytes[0] == 0x41 else { return nil }
        let body = Array(bytes[0..<21])
        guard Array(checksum(body)) == Array(bytes[21..<25]) else { return nil }
        return body.map { String(format: "%02x", $0) }.joined()
    }

    static func base58Address(fromHex hex: String) -> String? {
        var body: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let b = UInt8(hex[i..<j], radix: 16) else { return nil }
            body.append(b); i = j
        }
        guard body.count == 21, body[0] == 0x41 else { return nil }
        return base58Encode(body + checksum(body))
    }

    // MARK: 64-hex hash

    /// A block ID starts with the block number in its first 8 bytes, so it opens with eight zeros;
    /// a transaction ID (a SHA-256) does so about once in 4 billion. Anything else is treated as a transaction.
    static func hash(_ s: String) -> Decoded? {
        guard s.range(of: #"^(0x)?[0-9a-fA-F]{64}$"#, options: .regularExpression) != nil else { return nil }
        let h = String(s.suffix(64)).lowercased()
        if h.hasPrefix("00000000"), let n = UInt64(h.prefix(16), radix: 16), n > 0 {
            return Decoded(kind: L("TRON block #\(n)", "Block TRON #\(n)"),
                           rows: [.init(label: L("Block ID", "Mã block"), value: h),
                                  .init(label: L("Block number", "Số block"), value: String(n))],
                           copy: h, copyLabel: L("block ID", "mã block"),
                           links: links("Block", "block/\(n)"))   // the number is already in the header
        }
        return Decoded(kind: L("TRON transaction", "Giao dịch TRON"),
                       rows: [.init(label: L("Transaction ID", "Mã giao dịch"), value: h)],
                       copy: h, copyLabel: L("transaction ID", "mã giao dịch"),
                       links: links(L("Transaction", "Giao dịch"), "transaction/\(h)"),
                       caution: L("64 hex can also be a private key. If it is one, do not paste it into any website.",
                                  "64 hex cũng có thể là khoá bí mật. Nếu đúng vậy, đừng dán nó vào trang web nào."))
    }

    /// The same page on mainnet and on Nile: a value does not say which network it belongs to.
    private static func links(_ target: String, _ path: String) -> [Decoded.Link] {
        [.init(target: target, title: "Tronscan · mainnet", url: "\(mainnet)/\(path)", key: "O"),
         .init(target: target, title: "Nile · testnet", url: "\(nile)/\(path)", key: "N")]
    }

    // MARK: Base58Check

    private static let alphabet = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8)

    private static func checksum(_ body: [UInt8]) -> [UInt8] {
        Array(SHA256.hash(data: Data(SHA256.hash(data: Data(body)))).prefix(4))
    }

    static func base58Decode(_ s: String) -> [UInt8]? {
        var out: [UInt8] = []   // little-endian base-256
        for c in s.utf8 {
            guard var carry = alphabet.firstIndex(of: c).map({ Int($0) }) else { return nil }
            for k in out.indices {
                carry += Int(out[k]) * 58
                out[k] = UInt8(carry & 0xFF); carry >>= 8
            }
            while carry > 0 { out.append(UInt8(carry & 0xFF)); carry >>= 8 }
        }
        let zeros = s.utf8.prefix { $0 == alphabet[0] }.count
        return Array(repeating: 0, count: zeros) + out.reversed()
    }

    static func base58Encode(_ bytes: [UInt8]) -> String {
        var out: [UInt8] = []   // little-endian base-58 digits
        for b in bytes {
            var carry = Int(b)
            for k in out.indices {
                carry += Int(out[k]) << 8
                out[k] = UInt8(carry % 58); carry /= 58
            }
            while carry > 0 { out.append(UInt8(carry % 58)); carry /= 58 }
        }
        let zeros = bytes.prefix { $0 == 0 }.count
        return String(repeating: "1", count: zeros) + String(decoding: out.reversed().map { alphabet[Int($0)] }, as: UTF8.self)
    }
}
