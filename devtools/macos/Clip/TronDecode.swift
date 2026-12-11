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
                                     detail: { L("Links to the transaction on Tronscan and Nile", "Link tới giao dịch trên Tronscan và Nile") })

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
                       links: [.init(label: "Tronscan", url: "\(mainnet)/address/\(base58)"),
                               .init(label: "Nile Tronscan", url: "\(nile)/address/\(base58)")])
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

    static func hash(_ s: String) -> Decoded? {
        guard s.range(of: #"^(0x)?[0-9a-fA-F]{64}$"#, options: .regularExpression) != nil else { return nil }
        let h = String(s.suffix(64)).lowercased()
        return Decoded(kind: L("64-hex hash", "Mã băm 64 hex"),
                       rows: [.init(label: L("Hash", "Mã băm"), value: h),
                              .init(label: L("Could be", "Có thể là"), value: L("a transaction ID, a block ID or a private key",
                                                                                 "mã giao dịch, mã block hoặc khoá bí mật"))],
                       copy: h, copyLabel: L("hash", "mã băm"),
                       links: [.init(label: L("Transaction · Tronscan", "Giao dịch · Tronscan"), url: "\(mainnet)/transaction/\(h)"),
                               .init(label: L("Transaction · Nile", "Giao dịch · Nile"), url: "\(nile)/transaction/\(h)")])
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
