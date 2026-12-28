import Foundation

/// Finds keys, tokens, private keys and passwords inside a text, and writes the text again without them.
/// Pure: patterns only, nothing is sent, stored or logged.
///
/// Made to stay quiet on what developers copy all day: hashes, UUIDs, wallet addresses, transaction ids, code that only
/// names a secret (`process.env.API_KEY`) and placeholders. So a bare 64-digit hex string is not reported: a private key and a
/// transaction id look the same. With a name in front (`PRIVATE_KEY=…`) it is.
enum SecretScan {
    enum Kind: String, CaseIterable {
        case privateKey, apiKey, token, password, phrase

        /// Written into the masked text, so always English: the reader is another app, often an AI.
        var word: String {
            switch self {
            case .privateKey: "private key"
            case .apiKey: "API key"
            case .token: "token"
            case .password: "password"
            case .phrase: "recovery phrase"
            }
        }
        /// For the person.
        var label: String {
            switch self {
            case .privateKey: L("Private key", "Khoá riêng")
            case .apiKey: "API key"
            case .token: "Token"
            case .password: L("Password", "Mật khẩu")
            case .phrase: L("Recovery phrase", "Cụm từ khôi phục")
            }
        }
    }

    struct Finding: Equatable {
        var range: NSRange
        var kind: Kind
    }

    /// Every secret, in order, none overlapping another.
    static func find(_ text: String) -> [Finding] {
        // Cheap: most clips hold none of these and stop here.
        guard text.utf8.count >= 6 else { return [] }
        let ns = text as NSString, all = NSRange(location: 0, length: ns.length)
        var found: [Finding] = []
        for rule in shapes where rule.hints.contains(where: { text.contains($0) }) {
            rule.regex.enumerateMatches(in: text, range: all) { m, _, _ in
                guard let m else { return }
                let r = m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range
                if rule.check?(ns.substring(with: r)) ?? true { found.append(Finding(range: r, kind: rule.kind)) }
            }
        }
        found += named(text, ns, all)
        if found.isEmpty, isPhrase(text) { found = [Finding(range: all, kind: .phrase)] }
        return merged(found)
    }

    static func hasSecret(_ text: String) -> Bool { !find(text).isEmpty }

    /// The text with each secret replaced by what it was, such as `<hidden API key, 51 characters>`. A password's length is not told.
    static func masked(_ text: String, _ findings: [Finding]) -> String {
        let out = NSMutableString(string: text)
        for f in findings.reversed() { out.replaceCharacters(in: f.range, with: mark(f)) }
        return out as String
    }
    static func masked(_ text: String) -> String { masked(text, find(text)) }

    static func mark(_ f: Finding) -> String {
        switch f.kind {
        case .password, .phrase: "<hidden \(f.kind.word)>"
        default: "<hidden \(f.kind.word), \(f.range.length) characters>"
        }
    }

    // MARK: Secrets that can be told by their shape

    private struct Shape {
        var kind: Kind
        /// One of these must be in the text before the pattern is tried at all.
        var hints: [String]
        var regex: NSRegularExpression
        var check: ((String) -> Bool)?
    }

    private static func shape(_ kind: Kind, _ hints: [String], _ pattern: String, check: ((String) -> Bool)? = nil) -> Shape {
        Shape(kind: kind, hints: hints, regex: try! NSRegularExpression(pattern: pattern), check: check)
    }

    /// Not glued to a longer word on the left. Every issuer's documented prefix, then the length it really has or more.
    private static let from = #"(?<![A-Za-z0-9_\-])"#
    private static let shapes: [Shape] = [
        shape(.privateKey, ["PRIVATE KEY"], #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----[\s\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----|\z)"#),
        shape(.privateKey, ["AGE-SECRET-KEY-"], from + #"AGE-SECRET-KEY-1[0-9A-Z]{40,}"#),
        shape(.apiKey, ["sk-"], from + #"sk-[A-Za-z0-9_\-]{20,}"#, check: mixed),
        shape(.apiKey, ["k_live_", "k_test_"], from + #"[sr]k_(?:live|test)_[A-Za-z0-9]{16,}"#),
        shape(.apiKey, ["whsec_"], from + #"whsec_[A-Za-z0-9+/=]{24,}"#),
        shape(.apiKey, ["AIza"], from + #"AIza[0-9A-Za-z_\-]{35}"#),
        shape(.apiKey, ["AKIA", "ASIA"], from + #"A[KS]IA[0-9A-Z]{16}(?![0-9A-Za-z])"#),
        shape(.apiKey, ["gsk_", "xai-", "tvly-", "pplx-", "re_", "SG.", "dop_v1_", "shpat_", "key-"],
              from + #"(?:(?:gsk_|xai-|pplx-)[A-Za-z0-9]{32,}|tvly-[A-Za-z0-9\-]{24,}|re_[A-Za-z0-9]{8}_[A-Za-z0-9]{20,}|SG\.[A-Za-z0-9_\-]{16,}\.[A-Za-z0-9_\-]{30,}|dop_v1_[a-f0-9]{64}|shpat_[a-fA-F0-9]{32}|key-[a-f0-9]{32})"#),
        shape(.token, ["ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_"], from + #"(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})"#),
        shape(.token, ["glpat-", "npm_", "pypi-", "hf_", "ya29."],
              from + #"(?:glpat-[A-Za-z0-9_\-]{20,}|npm_[A-Za-z0-9]{36}|pypi-[A-Za-z0-9_\-]{50,}|hf_[A-Za-z0-9]{30,}|ya29\.[A-Za-z0-9_\-]{30,})"#),
        shape(.token, ["xox", "xapp-", "hooks.slack.com"],
              from + #"(?:xox[abeoprs]-[A-Za-z0-9\-]{10,}|xapp-[A-Za-z0-9\-]{20,})|hooks\.slack\.com/services/(T[A-Z0-9]+/B[A-Z0-9]+/[A-Za-z0-9]{16,})"#),
        // Telegram: the bot's number, a colon, 35 characters.
        shape(.token, [":AA"], from + #"\d{8,10}:AA[A-Za-z0-9_\-]{33}(?![A-Za-z0-9_\-])"#),
        shape(.token, ["eyJ"], from + #"eyJ[A-Za-z0-9_\-]{8,}\.eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{16,}"#),
        // scheme://name:password@host
        shape(.password, ["://"], #"[A-Za-z][A-Za-z0-9+.\-]*://[^\s:/@"'<>]*:([^\s/@"'<>]+)@[^\s"'<>]"#, check: { real($0, min: 3) }),
        shape(.token, ["?", "&"], #"(?i)[?&](?:access_token|refresh_token|id_token|api_?key|apikey|token|secret|client_secret|password|x-amz-signature|x-amz-security-token|sig|signature)=([^\s&#"'<>]{8,})"#, check: { real($0, min: 8) }),
        shape(.token, ["earer ", "asic ", "EARER ", "ASIC "], #"(?i)\bauthorization["']?\s*[:=]\s*["']?(?:bearer|basic|token)\s+([A-Za-z0-9._~+/=\-]{8,})"#, check: { real($0, min: 8) }),
        shape(.token, ["earer "], #"\b[Bb]earer\s+([A-Za-z0-9._~+/=\-]{20,})"#, check: mixed),
        // curl -u name:password, --password x, --token=x
        shape(.password, ["-u ", "--user "], #"\bcurl\b[^\n]*?\s(?:-u|--user)\s+["']?[^\s:"']+:([^\s"']+)"#, check: { real($0, min: 3) }),
        shape(.token, ["--"], #"(?i)--(?:[a-z\-]*(?:password|passwd|secret|token|api-?key))(?:=|\s+)["']?([^\s"'\-][^\s"']{5,})"#, check: { real($0, min: 6) && odd($0) }),
    ]

    // MARK: Secrets that a name in front gives away

    /// NAME=value, name: value, "name": "value", mật khẩu: value. The name decides, then the value must look like one.
    private static let pair = try! NSRegularExpression(pattern:
        #"(?im)(?<![\p{L}\p{N}_$.\-])(["'`]?)((?:[A-Za-z][A-Za-z0-9_.\-]{0,63}?)|m[ậa]t kh[ẩa]u|passphrase|recovery phrase|seed phrase|private key|api key|client secret|cụm từ khôi phục)\1[ \t]*(=|:=|:)[ \t]*(?:"([^"\n]*)"|'([^'\n]*)'|`([^`\n]*)`|([^\s"'`][^\n]*))"#)

    private static func named(_ text: String, _ ns: NSString, _ all: NSRange) -> [Finding] {
        guard text.contains("=") || text.contains(":") else { return [] }
        var out: [Finding] = [], at = 0
        // Not enumerateMatches: a pair whose name is harmless may hold another one further on (`docker run -e X=… -e Y=…`).
        while at < all.length, let m = pair.firstMatch(in: text, range: NSRange(location: at, length: all.length - at)) {
            let name = ns.substring(with: m.range(at: 2)), sign = ns.substring(with: m.range(at: 3))
            let after = NSMaxRange(m.range(at: 3))
            guard let kind = kind(ofName: name) else { at = after; continue }
            let quoted = (4...6).map(m.range(at:)).first { $0.location != NSNotFound }
            var r = quoted ?? m.range(at: 7)
            let env = sign == "=" && name == name.uppercased()
            var value = ns.substring(with: r)
            if kind == .phrase {
                let words = value.split(separator: " ")
                if words.count >= 11 { out.append(Finding(range: r, kind: .phrase)) }
                at = NSMaxRange(r); continue
            }
            if quoted == nil {
                let rest = value
                value = String(value.prefix { !$0.isWhitespace })
                r.length = (value as NSString).length
                // `password: string,` and `token = next() || x` are code; a line of its own is a setting.
                if !env, !rest.dropFirst(value.count).allSatisfy(\.isWhitespace), sign != ":" || !odd(value) { at = after; continue }
                while let last = value.last, ",;)".contains(last) { value.removeLast(); r.length -= 1 }
            }
            if real(value, min: env ? 4 : 6), quoted == nil ? !isCode(value) : !value.contains(" ") || env, env || odd(value), !isAddress(value) {
                out.append(Finding(range: r, kind: kind))
            }
            at = max(NSMaxRange(r), after)
        }
        return out
    }

    /// What a name says its value is; nil when it says nothing or says "not a secret" (MAX_TOKENS, TOKEN_ADDRESS, PUBLIC_KEY).
    static func kind(ofName raw: String) -> Kind? {
        var words: [String] = [], word = ""
        var before: Character = "_"
        for c in raw {
            if !c.isLetter && !c.isNumber { if !word.isEmpty { words.append(word); word = "" } }
            else {
                if c.isUppercase, before.isLowercase, !word.isEmpty { words.append(word); word = "" }   // clientSecret
                word += c.lowercased()
            }
            before = c
        }
        if !word.isEmpty { words.append(word) }
        guard let last = words.last else { return nil }
        let harmless: Set = ["id", "ids", "name", "url", "uri", "path", "file", "address", "addr", "ttl", "expires", "expiry", "expiration", "count",
                             "limit", "type", "length", "size", "header", "prefix", "symbol", "decimals", "hint", "policy", "field", "label", "price", "contract", "enabled", "version"]
        if harmless.contains(last) || words.contains("public") || words.contains("pub") { return nil }
        let joined = words.joined(separator: " ")
        if ["mnemonic", "seed phrase", "recovery phrase", "cụm từ khôi phục"].contains(where: joined.hasSuffix) { return .phrase }
        if joined.hasSuffix("private key") || joined == "privkey" || joined.hasSuffix("signing key") { return .privateKey }
        if ["password", "passwd", "pwd", "passphrase", "pass", "pgpassword"].contains(last) || last.hasSuffix("password")
            || ["mật khẩu", "mat khau"].contains(joined) { return .password }
        if last == "token" || last == "secret" || last == "jwt" || joined.hasSuffix("secret key") || last == "credential" || last == "credentials" { return .token }
        if last == "apikey" || ["api key", "access key", "auth key", "encryption key", "master key", "account key", "service key", "role key"].contains(where: joined.hasSuffix) { return .apiKey }
        // SECRET_KEY_BASE, TOKEN_PROD: the word first, a place or a number after it.
        if words.count > 1, words.contains("secret") || words.contains("password") { return .token }
        return nil
    }

    // MARK: Is this value real?

    /// Not a placeholder and not a pointer to where the value is kept.
    static func real(_ v: String, min: Int) -> Bool {
        guard v.count >= min else { return false }
        if v.hasPrefix("$") || v.hasPrefix("<") || v.hasPrefix("{{") || v.hasPrefix("%") && v.hasSuffix("%") || v.hasPrefix("[") { return false }
        if v.hasPrefix("op://") || v.hasPrefix("vault:") || v.hasPrefix("arn:") { return false }
        if Set(v).count <= 2 { return false }                         // ********, xxxxxxxx
        if v.contains("…") || v.contains("...") || v.contains("***") { return false }
        let low = v.lowercased()
        let said: Set = ["password", "passwd", "secret", "token", "changeme", "change-me", "change_me", "undefined", "required", "optional",
                         "string", "example", "placeholder", "redacted", "hidden", "none", "null", "true", "false", "bearer"]
        if said.contains(low) { return false }
        return !["your-", "your_", "yourapi", "yourpass", "yourtoken", "yoursecret", "example-", "insert-", "replace-", "replace_"].contains(where: low.hasPrefix)
            && !low.hasSuffix("_here") && !low.hasSuffix("-here")
    }

    /// Something no ordinary word has: a digit or a sign inside, or a length no word reaches.
    static func odd(_ v: String) -> Bool {
        v.count >= 24 || v.contains { $0.isNumber || !($0.isLetter || "-_. ".contains($0)) }
    }

    /// `sk-` and `Bearer` also begin ordinary words (sk-estimator-html-repr-doc-link): a key has digits or both cases in it.
    private static func mixed(_ v: String) -> Bool {
        let body = v.dropFirst(3)
        return body.contains(where: \.isNumber) && body.contains(where: \.isLetter) && (body.contains(where: \.isUppercase) || body.filter(\.isNumber).count >= 4)
    }

    /// `process.env.KEY`, `getToken()`, `user.password`, `tokens[0]`, `await x`: code that names a secret.
    private static func isCode(_ v: String) -> Bool {
        if v.contains("(") || v.contains("[") || v.contains("{") || v.contains("=>") || v.contains("??") || v.contains("||") { return true }
        return v.range(of: #"^[A-Za-z_][A-Za-z_]*(?:[?!]?\.[A-Za-z_][A-Za-z0-9_]*)+$"#, options: .regularExpression) != nil
            || ["await", "new", "this", "self", "let", "const", "function"].contains(v)
    }

    /// A wallet or contract address: TRON (T and 33 more), Ethereum (0x and 40 hex digits).
    static func isAddress(_ v: String) -> Bool {
        v.range(of: #"^(?:T[1-9A-HJ-NP-Za-km-z]{33}|0x[0-9a-fA-F]{40})$"#, options: .regularExpression) != nil
    }

    /// The whole clip is 12, 15, 18, 21 or 24 plain words, as a wallet's recovery phrase is. The words left out are the commonest
    /// English ones that are not on the wallets' word list, so an ordinary sentence is not taken for one.
    static func isPhrase(_ text: String) -> Bool {
        guard text.utf8.count <= 260 else { return false }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard [12, 15, 18, 21, 24].contains(words.count),
              words.allSatisfy({ (3...8).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isLowercase } }) else { return false }
        let prose: Set<Substring> = ["the", "and", "for", "with", "from", "are", "was", "were", "but", "not", "has", "had", "have", "its", "our", "your", "they",
                                     "then", "them", "been", "would", "could", "should", "into", "which", "please", "his", "her", "she", "how", "why", "all"]
        return !words.contains(where: prose.contains)
    }

    private static func merged(_ list: [Finding]) -> [Finding] {
        var out: [Finding] = []
        for f in list.sorted(by: { $0.range.location != $1.range.location ? $0.range.location < $1.range.location : $0.range.length > $1.range.length }) {
            guard let last = out.last, f.range.location < NSMaxRange(last.range) else { out.append(f); continue }
            out[out.count - 1].range.length = max(NSMaxRange(last.range), NSMaxRange(f.range)) - last.range.location
        }
        return out
    }
}
