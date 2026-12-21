import Foundation

// Shell command tokenizer for the command risk classifier (CommandRisk.swift).
// Ported from agentic-ai src/safety/tokenize.ts. The TypeScript reads strings as UTF-16 code units and uses
// JavaScript regular expressions, so this file keeps both: every scan runs over `[UInt16]`, and `JSRegex`
// translates a JavaScript pattern into an equivalent ICU pattern (ASCII \w \d \b, JavaScript's \s set,
// `.` and `$` as in JavaScript, ASCII-only case folding for the `i` flag).
//
// Fail-closed: anything that cannot be split with certainty (heredoc, unbalanced quotes) becomes an
// `unparseable` segment, and the classifier keeps it at tier 2 at least.

// MARK: - JavaScript string semantics

@inline(__always) func cu(_ c: Unicode.Scalar) -> UInt16 { UInt16(c.value) }

/// String from UTF-16 code units.
func jsString(_ units: ArraySlice<UInt16>) -> String {
    units.withUnsafeBufferPointer { buffer in
        // ASCII, the usual case, is copied byte by byte: the UTF-16 decoder is much slower.
        if !buffer.contains(where: { $0 >= 0x80 }) {
            return String(unsafeUninitializedCapacity: buffer.count) { out in
                for i in 0..<buffer.count { out[i] = UInt8(truncatingIfNeeded: buffer[i]) }
                return buffer.count
            }
        }
        return String(decoding: buffer, as: UTF16.self)
    }
}

func jsString(_ units: [UInt16]) -> String { jsString(units[...]) }

func jsString<C: Collection>(_ units: C) -> String where C.Element == UInt16 { jsString(Array(units)[...]) }

/// JavaScript's `\s` (WhiteSpace and LineTerminator), also what `trim()` removes.
func jsIsSpace(_ c: UInt16) -> Bool {
    switch c {
    case 9...13, 32, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
    default: return false
    }
}

/// JavaScript line terminators: what `.` does not match.
func jsIsLineTerminator(_ c: UInt16) -> Bool { c == 10 || c == 13 || c == 0x2028 || c == 0x2029 }

func jsIsDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }

extension String {
    var u16: [UInt16] {
        // ASCII: the UTF-8 bytes are the code units, and the UTF-8 view is contiguous.
        utf8.count == utf16.count ? utf8.map { UInt16($0) } : Array(utf16)
    }
    var jsLength: Int { utf16.count }

    /// `===`: the same code units. Swift's `==` also equates canonically equivalent strings.
    func jsEquals(_ other: String) -> Bool { utf16.elementsEqual(other.utf16) }

    /// ASCII only: a UTF-8 offset is then a UTF-16 offset, and slicing needs no copy into `[UInt16]`.
    private var isASCIIOnly: Bool { utf8.count == utf16.count }

    /// `String.prototype.slice`.
    func jsSlice(_ start: Int, _ end: Int? = nil) -> String {
        if isASCIIOnly {
            let u = utf8, n = u.count
            let s = start < 0 ? max(n + start, 0) : min(start, n)
            let e = end.map { $0 < 0 ? max(n + $0, 0) : min($0, n) } ?? n
            if s >= e { return "" }
            return String(decoding: u[u.index(u.startIndex, offsetBy: s)..<u.index(u.startIndex, offsetBy: e)], as: UTF8.self)
        }
        let u = Array(utf16), n = u.count
        let s = start < 0 ? max(n + start, 0) : min(start, n)
        let e = end.map { $0 < 0 ? max(n + $0, 0) : min($0, n) } ?? n
        return s >= e ? "" : jsString(u[s..<e])
    }

    func jsAt(_ i: Int) -> UInt16? {
        let u = utf16
        guard i >= 0, i < u.count else { return nil }
        return u[u.index(u.startIndex, offsetBy: i)]
    }

    func jsStarts(_ p: String) -> Bool { utf16.starts(with: p.utf16) }
    func jsEnds(_ p: String) -> Bool { utf16.reversed().starts(with: p.utf16.reversed()) }

    func jsIndexOf(_ p: String, _ from: Int = 0) -> Int {
        let h = Array(utf16), n = Array(p.utf16)
        let start = max(0, min(from, h.count))
        if n.isEmpty { return start }
        if n.count > h.count { return -1 }
        var i = start
        while i + n.count <= h.count {
            if h[i] == n[0] && Array(h[i..<(i + n.count)]) == n { return i }
            i += 1
        }
        return -1
    }

    func jsLastIndexOf(_ p: String) -> Int {
        let h = Array(utf16), n = Array(p.utf16)
        if n.isEmpty { return h.count }
        var i = h.count - n.count
        while i >= 0 {
            if h[i] == n[0] && Array(h[i..<(i + n.count)]) == n { return i }
            i -= 1
        }
        return -1
    }

    func jsIncludes(_ p: String) -> Bool { jsIndexOf(p) != -1 }
    func jsIncludes(unit: UInt16) -> Bool { utf16.contains(unit) }

    /// `String.prototype.split` with a non-empty literal separator.
    func jsSplit(_ sep: String) -> [String] {
        let h = Array(utf16), n = Array(sep.utf16)
        var out: [String] = [], last = 0, i = 0
        while i + n.count <= h.count {
            if Array(h[i..<(i + n.count)]) == n {
                out.append(jsString(h[last..<i]))
                i += n.count
                last = i
            } else {
                i += 1
            }
        }
        out.append(jsString(h[last...]))
        return out
    }

    var jsTrim: String {
        guard let first = utf16.first, let last = utf16.last else { return self }
        if !jsIsSpace(first) && !jsIsSpace(last) { return self }
        let u = Array(utf16)
        var s = 0, e = u.count
        while s < e && jsIsSpace(u[s]) { s += 1 }
        while e > s && jsIsSpace(u[e - 1]) { e -= 1 }
        return jsString(u[s..<e])
    }

    var jsTrimStart: String {
        guard let first = utf16.first, jsIsSpace(first) else { return self }
        let u = Array(utf16)
        var s = 0
        while s < u.count && jsIsSpace(u[s]) { s += 1 }
        return jsString(u[s...])
    }

    var jsTrimEnd: String {
        guard let last = utf16.last, jsIsSpace(last) else { return self }
        let u = Array(utf16)
        var e = u.count
        while e > 0 && jsIsSpace(u[e - 1]) { e -= 1 }
        return jsString(u[..<e])
    }

    var jsLower: String { lowercased() }

    /// Removes every occurrence of the given code units.
    func jsRemoving(_ units: Set<UInt16>) -> String { jsString(utf16.filter { !units.contains($0) }) }

    /// `split(a).join(b)`: replaces every occurrence of a literal.
    func jsReplacingAll(_ a: String, _ b: String) -> String { jsSplit(a).joined(separator: b) }
}

/// Keeps the first occurrence of each value, in order (`[...new Set(list)]`).
func orderedUnique(_ list: [String]) -> [String] {
    var seen = Set<[UInt16]>(), out: [String] = []
    for s in list where seen.insert(s.u16).inserted { out.append(s) }
    return out
}

// MARK: - JavaScript regular expressions on ICU

/// A JavaScript regular expression (non-unicode mode) run by NSRegularExpression. The pattern is translated
/// so that matching follows JavaScript: `\w`, `\d`, `\b` are ASCII, `\s` is JavaScript's set, `.` stops only at
/// JavaScript line terminators, `$` is the end of input, and the `i` flag folds ASCII letters only (as
/// JavaScript does for these patterns, where ICU would also fold the Kelvin sign or ß).
final class JSRegex {
    let source: String
    let flags: String
    private let regex: NSRegularExpression

    struct SyntaxError: Error {}

    init(_ source: String, _ flags: String = "") throws {
        self.source = source
        self.flags = flags
        let icu = try JSRegex.translate(Array(source.utf16), ignoreCase: flags.contains("i"))
        do { regex = try NSRegularExpression(pattern: icu, options: []) } catch { throw SyntaxError() }
    }

    /// A pattern written in this code base, known to be valid.
    static func lit(_ source: String, _ flags: String = "") -> JSRegex {
        do { return try JSRegex(source, flags) } catch { fatalError("bad pattern: \(source)") }
    }

    struct Match {
        let index: Int
        let length: Int
        /// Group 0 is the whole match; nil for a group that did not take part.
        let groups: [String?]
        subscript(_ k: Int) -> String? { k < groups.count ? groups[k] : nil }
    }

    func test(_ s: String) -> Bool {
        let ns = s as NSString
        return regex.firstMatch(in: s, options: [], range: NSRange(location: 0, length: ns.length)) != nil
    }

    func exec(_ s: String) -> Match? {
        let ns = s as NSString
        guard let m = regex.firstMatch(in: s, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        return JSRegex.match(m, ns)
    }

    func matchAll(_ s: String) -> [Match] {
        let ns = s as NSString
        return regex.matches(in: s, options: [], range: NSRange(location: 0, length: ns.length)).map { JSRegex.match($0, ns) }
    }

    /// `String.prototype.search`.
    func search(_ s: String) -> Int { exec(s)?.index ?? -1 }

    /// `s.replace(re, text)` with a literal replacement, first match only.
    func replaceFirst(_ s: String, _ text: String) -> String {
        guard let m = exec(s) else { return s }
        return s.jsSlice(0, m.index) + text + s.jsSlice(m.index + m.length)
    }

    /// `s.replace(re /g, text)` with a literal replacement.
    func replaceAll(_ s: String, _ text: String) -> String {
        var out = "", last = 0
        for m in matchAll(s) {
            out += s.jsSlice(last, m.index) + text
            last = m.index + m.length
        }
        return out + s.jsSlice(last)
    }

    private static func match(_ m: NSTextCheckingResult, _ ns: NSString) -> Match {
        var groups: [String?] = []
        for k in 0..<m.numberOfRanges {
            let r = m.range(at: k)
            groups.append(r.location == NSNotFound ? nil : ns.substring(with: r))
        }
        return Match(index: m.range.location, length: m.range.length, groups: groups)
    }

    // MARK: translation

    private static let space = "\\t\\n\\u000B\\f\\r \\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF"
    private static let word = "A-Za-z0-9_"
    private static let boundary = "(?:(?<=[A-Za-z0-9_])(?![A-Za-z0-9_])|(?<![A-Za-z0-9_])(?=[A-Za-z0-9_]))"
    private static let notBoundary = "(?:(?<=[A-Za-z0-9_])(?=[A-Za-z0-9_])|(?<![A-Za-z0-9_])(?![A-Za-z0-9_]))"

    private static func hex(_ c: UInt16) -> String {
        let h = String(c, radix: 16, uppercase: true)
        return "\\u" + String(repeating: "0", count: 4 - h.count) + h
    }

    private static func isHex(_ c: UInt16) -> Bool { jsIsDigit(c) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102) }
    private static func isAsciiLetter(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }

    /// Code units that JavaScript's non-unicode `i` flag treats as the same letter as `c`.
    private static func caseVariants(_ c: UInt16) -> [UInt16] {
        if c < 128 {
            if c >= 65 && c <= 90 { return [c, c + 32] }
            if c >= 97 && c <= 122 { return [c, c - 32] }
            return [c]
        }
        if c >= 0xD800 && c <= 0xDFFF { return [c] }
        func canon(_ x: UInt16) -> UInt16 {
            if x >= 0xD800 && x <= 0xDFFF { return x }
            let up = Array(jsString([x]).uppercased().utf16)
            if up.count != 1 { return x }
            if x >= 128 && up[0] < 128 { return x }
            return up[0]
        }
        let target = canon(c)
        var out = [c]
        for d in [target] + Array(jsString([target]).lowercased().utf16) + Array(jsString([c]).lowercased().utf16)
        where d != c && !out.contains(d) && canon(d) == target {
            out.append(d)
        }
        return out
    }

    private static func literal(_ c: UInt16, _ ignoreCase: Bool) -> String {
        if ignoreCase {
            let v = caseVariants(c)
            if v.count > 1 { return "[" + v.map(hex).joined() + "]" }
        }
        if (c >= 48 && c <= 57) || isAsciiLetter(c) { return jsString([c]) }
        return hex(c)
    }

    private enum ClassAtom { case unit(UInt16), set(String) }

    /// Reads one escape; `i` points past the backslash.
    private static func escape(_ p: [UInt16], _ i: inout Int, inClass: Bool) throws -> ClassAtom {
        guard i < p.count else { throw SyntaxError() }
        let e = p[i]
        i += 1
        switch e {
        case cu("d"): return .set(inClass ? "0-9" : "[0-9]")
        case cu("D"): return .set("[^0-9]")
        case cu("w"): return .set(inClass ? word : "[" + word + "]")
        case cu("W"): return .set("[^" + word + "]")
        case cu("s"): return .set(inClass ? space : "[" + space + "]")
        case cu("S"): return .set("[^" + space + "]")
        case cu("n"): return .unit(10)
        case cu("r"): return .unit(13)
        case cu("t"): return .unit(9)
        case cu("v"): return .unit(11)
        case cu("f"): return .unit(12)
        case cu("u"):
            if i + 4 <= p.count, p[i..<(i + 4)].allSatisfy(isHex) {
                let v = UInt16(jsString(p[i..<(i + 4)]), radix: 16)!
                i += 4
                return .unit(v)
            }
            return .unit(e)
        case cu("x"):
            if i + 2 <= p.count, p[i..<(i + 2)].allSatisfy(isHex) {
                let v = UInt16(jsString(p[i..<(i + 2)]), radix: 16)!
                i += 2
                return .unit(v)
            }
            return .unit(e)
        case cu("c"):
            if i < p.count, isAsciiLetter(p[i]) {
                let v = p[i] % 32
                i += 1
                return .unit(v)
            }
            // Annex B: `\c` not followed by a letter is a backslash and a `c`.
            i -= 1
            return .unit(cu("\\"))
        case cu("0") where i >= p.count || !jsIsDigit(p[i]):
            return .unit(0)
        case cu("b") where inClass:
            return .unit(8)
        default:
            return .unit(e)
        }
    }

    static func translate(_ p: [UInt16], ignoreCase: Bool) throws -> String {
        var out = ""
        var i = 0
        while i < p.count {
            let c = p[i]
            switch c {
            case cu("\\"):
                i += 1
                guard i < p.count else { throw SyntaxError() }
                let e = p[i]
                if e == cu("b") { out += boundary; i += 1; continue }
                if e == cu("B") { out += notBoundary; i += 1; continue }
                if e >= cu("1") && e <= cu("9") {
                    var j = i
                    while j < p.count && jsIsDigit(p[j]) { j += 1 }
                    out += "\\" + jsString(p[i..<j])
                    i = j
                    continue
                }
                switch try escape(p, &i, inClass: false) {
                case .unit(let u): out += literal(u, ignoreCase)
                case .set(let s): out += s
                }
            case cu("."):
                out += "[^\\n\\r\\u2028\\u2029]"
                i += 1
            case cu("$"):
                out += "(?!(?s:.))"
                i += 1
            case cu("^"), cu("|"), cu("*"), cu("+"), cu("?"), cu(")"):
                out += jsString([c])
                i += 1
            case cu("("):
                if i + 1 < p.count && p[i + 1] == cu("?") {
                    if i + 2 < p.count && (p[i + 2] == cu(":") || p[i + 2] == cu("=") || p[i + 2] == cu("!")) {
                        out += jsString(p[i..<(i + 3)])
                        i += 3
                    } else if i + 3 < p.count && p[i + 2] == cu("<") && (p[i + 3] == cu("=") || p[i + 3] == cu("!")) {
                        out += jsString(p[i..<(i + 4)])
                        i += 4
                    } else if i + 2 < p.count && p[i + 2] == cu("<") {
                        var j = i + 3
                        while j < p.count && p[j] != cu(">") { j += 1 }
                        guard j < p.count else { throw SyntaxError() }
                        out += jsString(p[i...j])
                        i = j + 1
                    } else {
                        throw SyntaxError()
                    }
                } else {
                    out += "("
                    i += 1
                }
            case cu("{"):
                // A quantifier only when it reads `{n}`, `{n,}` or `{n,m}`; otherwise a literal brace (Annex B).
                var j = i + 1
                while j < p.count && jsIsDigit(p[j]) { j += 1 }
                var ok = j > i + 1
                if ok && j < p.count && p[j] == cu(",") {
                    j += 1
                    while j < p.count && jsIsDigit(p[j]) { j += 1 }
                }
                ok = ok && j < p.count && p[j] == cu("}")
                if ok {
                    out += jsString(p[i...j])
                    i = j + 1
                } else {
                    out += literal(c, ignoreCase)
                    i += 1
                }
            case cu("["):
                i += 1
                out += try translateClass(p, &i, ignoreCase: ignoreCase)
            default:
                out += literal(c, ignoreCase)
                i += 1
            }
        }
        return out
    }

    /// A character class; `i` points past `[` and ends past `]`.
    private static func translateClass(_ p: [UInt16], _ i: inout Int, ignoreCase: Bool) throws -> String {
        var negated = false
        if i < p.count && p[i] == cu("^") { negated = true; i += 1 }
        var parts: [String] = []
        var empty = true

        func atom() throws -> ClassAtom {
            let c = p[i]
            if c == cu("\\") {
                i += 1
                if i < p.count, jsIsDigit(p[i]), p[i] != cu("0") {
                    // Legacy octal escape inside a class (`\8`, `\9` are the digits themselves).
                    var v: UInt16 = 0, k = 0
                    while i < p.count && k < 3 && p[i] >= cu("0") && p[i] <= cu("7") {
                        v = v * 8 + (p[i] - cu("0")); i += 1; k += 1
                    }
                    if k == 0 { let d = p[i]; i += 1; return .unit(d) }
                    return .unit(v)
                }
                return try escape(p, &i, inClass: true)
            }
            i += 1
            return .unit(c)
        }

        func addUnit(_ u: UInt16) {
            parts.append(ignoreCase ? caseVariants(u).map(hex).joined() : hex(u))
        }

        func addRange(_ lo: UInt16, _ hi: UInt16) {
            parts.append(hex(lo) + "-" + hex(hi))
            guard ignoreCase else { return }
            let upLo = max(lo, 65), upHi = min(hi, 90)
            if upLo <= upHi { parts.append(hex(upLo + 32) + "-" + hex(upHi + 32)) }
            let lowLo = max(lo, 97), lowHi = min(hi, 122)
            if lowLo <= lowHi { parts.append(hex(lowLo - 32) + "-" + hex(lowHi - 32)) }
            if hi >= 128 && Int(hi) - Int(max(lo, 128)) < 4096 {
                for u in max(lo, 128)...hi where caseVariants(u).count > 1 { addUnit(u) }
            }
        }

        func add(_ a: ClassAtom) {
            switch a {
            case .unit(let u): addUnit(u)
            case .set(let s): parts.append(s)
            }
        }

        while true {
            guard i < p.count else { throw SyntaxError() }
            if p[i] == cu("]") { i += 1; break }
            empty = false
            let first = try atom()
            if i + 1 < p.count && p[i] == cu("-") && p[i + 1] != cu("]") {
                i += 1
                let second = try atom()
                switch (first, second) {
                case (.unit(let lo), .unit(let hi)):
                    if lo > hi { throw SyntaxError() }
                    addRange(lo, hi)
                default:
                    add(first); add(.unit(cu("-"))); add(second)
                }
            } else {
                add(first)
            }
        }
        if empty { return negated ? "(?s:.)" : "(?!)" }
        return "[" + (negated ? "^" : "") + parts.joined() + "]"
    }
}

// MARK: - Segments

/// One independent piece of a shell command line.
final class CommandSegment {
    /// The text of the piece, shown to the person.
    var raw: String
    /// argv after quotes and wrappers (sudo, ssh, bash -c…) are removed.
    var argv: [String]
    /// Wrappers removed, outermost first.
    var wrappers: [String]
    /// Files written by `>`, `>>`. `/dev/null` is not counted.
    var redirectTargets: [String]
    /// Files fed to stdin with `<`.
    var readTargets: [String]
    /// Names of variables assigned right before the command (`VAR=x cmd`, `env VAR=x cmd`).
    var envAssignments: [String]
    /// Could not be split with certainty: the classifier keeps it at tier 2 at least.
    var unparseable: Bool
    /// Target host when the piece runs after `ssh`.
    var sshHost: String?
    /// Folders a wrapper moves into before running (`env -C dir`, `sudo -D dir`), outermost first.
    var chdirs: [String]
    /// Operator after this piece (`&&`, `||`, `;`, `|`, `&`, newline), empty at the end.
    var joiner: String
    /// Grouping brackets and shell keywords removed from the ends of the piece. Empty when none.
    var grammar: [String]

    init(raw: String, argv: [String], wrappers: [String], redirectTargets: [String], readTargets: [String],
         envAssignments: [String], unparseable: Bool, sshHost: String?, chdirs: [String], joiner: String,
         grammar: [String] = []) {
        self.raw = raw
        self.argv = argv
        self.wrappers = wrappers
        self.redirectTargets = redirectTargets
        self.readTargets = readTargets
        self.envAssignments = envAssignments
        self.unparseable = unparseable
        self.sshHost = sshHost
        self.chdirs = chdirs
        self.joiner = joiner
        self.grammar = grammar
    }

    func copy() -> CommandSegment {
        CommandSegment(raw: raw, argv: argv, wrappers: wrappers, redirectTargets: redirectTargets, readTargets: readTargets,
                       envAssignments: envAssignments, unparseable: unparseable, sshHost: sshHost, chdirs: chdirs,
                       joiner: joiner, grammar: grammar)
    }
}

enum CommandTokenize {
    private static let maxDepth = 6

    /// Wrappers that are simply skipped to reach the real command.
    static let passthrough: Set<String> = ["nohup", "time", "command", "exec", "builtin", "setsid", "eatmydata"]

    /// Wrappers with their own flags around a real command.
    private static let flaggedPassthrough: Set<String> = ["stdbuf", "ionice"]

    /// Flags of a wrapper that take a separate value.
    private static let flagArgWrappers: [String: Set<String>] = [
        "nice": ["-n"],
        "timeout": ["-s", "--signal", "-k", "--kill-after"],
        "xargs": ["-n", "-P", "-I", "-i", "-d", "-E", "-s", "-a", "--max-args", "--replace"],
        "watch": ["-n", "--interval"],
        "stdbuf": ["-i", "-o", "-e", "--input", "--output", "--error"],
        "ionice": ["-c", "-n", "--class", "--classdata"],
    ]

    /// Shells that take a command string after `-c`.
    private static let shellC: Set<String> = ["bash", "sh", "zsh", "dash", "ksh", "ash"]

    /// getopt_long style flags of a wrapper.
    struct OptionSpec {
        /// Short flags that take a value, separate (`-u x`) or glued (`-ux`).
        let shortValue: [UInt16]
        /// Long flags by full name: the equivalent short flag if any, and whether it takes a separate value.
        let long: [(name: String, short: String?, value: Bool)]

        func lookup(_ name: String) -> (short: String?, value: Bool)? {
            long.first { $0.name == name }.map { ($0.short, $0.value) }
        }
    }

    struct ParsedOption {
        let flag: String
        let value: String?
    }

    private static let envOptions = OptionSpec(shortValue: "uCSPa".u16, long: [
        ("ignore-environment", "i", false), ("null", "0", false), ("unset", "u", true), ("chdir", "C", true),
        ("split-string", "S", true), ("argv0", "a", true), ("debug", "v", false), ("block-signal", nil, false),
        ("default-signal", nil, false), ("ignore-signal", nil, false), ("list-signal-handling", nil, false),
        ("help", nil, false), ("version", nil, false),
    ])

    static let sudoOptions = OptionSpec(shortValue: "aCcDghpRrTtUu".u16, long: [
        ("auth-type", "a", true), ("close-from", "C", true), ("login-class", "c", true), ("chdir", "D", true),
        ("group", "g", true), ("host", "h", true), ("prompt", "p", true), ("chroot", "R", true), ("role", "r", true),
        ("command-timeout", "T", true), ("type", "t", true), ("other-user", "U", true), ("user", "u", true),
        ("askpass", "A", false), ("bell", "B", false), ("background", "b", false), ("preserve-env", "E", false),
        ("edit", "e", false), ("set-home", "H", false), ("help", nil, false), ("login", "i", false),
        ("remove-timestamp", "K", false), ("reset-timestamp", "k", false), ("list", "l", false),
        ("no-update", "N", false), ("non-interactive", "n", false), ("preserve-groups", "P", false),
        ("stdin", "S", false), ("shell", "s", false), ("version", "V", false), ("validate", "v", false),
    ])

    private static let doasOptions = OptionSpec(shortValue: "auC".u16, long: [])

    /// Full name of a long flag written in full or abbreviated, or nil when unknown or ambiguous.
    private static func longOptionName(_ typed: String, _ spec: OptionSpec) -> String? {
        if spec.lookup(typed) != nil { return typed }
        let hits = spec.long.filter { $0.name.jsStarts(typed) }
        return hits.count == 1 ? hits[0].name : nil
    }

    /// Reads the flags at the head of `args` up to the first operand, or right after `--`.
    static func parseOptions(_ args: [String], _ spec: OptionSpec, stopAt: String? = nil) -> (options: [ParsedOption], rest: [String]) {
        var options: [ParsedOption] = []
        var i = 0
        while i < args.count {
            let a = args[i]
            if a == "--" {
                options.append(ParsedOption(flag: "--", value: nil))
                return (options, Array(args[(i + 1)...]))
            }
            if !a.jsStarts("-") || a == "-" { break }
            if a.jsStarts("--") {
                let eq = a.jsIndexOf("=")
                let typed = (eq == -1 ? a : a.jsSlice(0, eq)).jsSlice(2)
                let name = longOptionName(typed, spec)
                let def = name.flatMap { spec.lookup($0) }
                let flag = def?.short.map { "-" + $0 } ?? "--" + (name ?? typed)
                i += 1
                if eq != -1 {
                    options.append(ParsedOption(flag: flag, value: a.jsSlice(eq + 1)))
                } else if def?.value == true {
                    options.append(ParsedOption(flag: flag, value: i < args.count ? args[i] : nil))
                    i += 1
                } else {
                    options.append(ParsedOption(flag: flag, value: nil))
                }
                if flag == stopAt { return (options, Array(args[min(i, args.count)...])) }
                continue
            }
            i += 1
            let u = a.u16
            var j = 1
            while j < u.count {
                let flag = "-" + jsString([u[j]])
                if spec.shortValue.contains(u[j]) {
                    let value: String?
                    if j < u.count - 1 {
                        value = jsString(u[(j + 1)...])
                    } else {
                        value = i < args.count ? args[i] : nil
                        i += 1
                    }
                    options.append(ParsedOption(flag: flag, value: value))
                    if flag == stopAt { return (options, Array(args[min(i, args.count)...])) }
                    break
                }
                options.append(ParsedOption(flag: flag, value: nil))
                j += 1
            }
        }
        return (options, Array(args[min(i, args.count)...]))
    }

    /// One layer of `env` with flags.
    struct EnvLayer {
        var rest: [String]
        var flags: [String]
        var assigned: [String]
        var chdirs: [String]
        var unparseable: Bool
    }

    private static let maxEnvLayers = 8

    /// Name of a `VAR=` assignment at the head of a word, or nil.
    static func assignmentName(_ s: String) -> String? {
        let u = s.u16
        guard let first = u.first, (first >= 65 && first <= 90) || (first >= 97 && first <= 122) || first == 95 else { return nil }
        var k = 1
        while k < u.count {
            let c = u[k]
            if c == cu("=") { return jsString(u[..<k]) }
            if !((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || jsIsDigit(c)) { return nil }
            k += 1
        }
        return nil
    }

    /// Reads one `env` layer: flags, then `-` (that is `-i`), then `VAR=x` assignments. `-S` is split by the
    /// rules of `env -S` and read on as if written on the command line; every plausible split is returned,
    /// the main one first.
    private static func parseEnv(_ args: [String]) -> [EnvLayer] {
        var layers: [EnvLayer] = []
        func visit(_ start: [String], _ flags0: [String], _ assigned0: [String], _ chdirs0: [String], _ unparseable: Bool, _ round: Int) {
            if layers.count >= maxEnvLayers { return }
            var flags = flags0, assigned = assigned0, chdirs = chdirs0
            let parsed = parseOptions(start, envOptions, stopAt: "-S")
            var rest = parsed.rest
            var split: String?
            for o in parsed.options {
                flags.append(o.flag)
                if o.flag == "-C", let v = o.value { chdirs.append(v) }
                if o.flag == "-P" { assigned.append("PATH") }
                if o.flag == "-S" { split = o.value ?? "" }
            }
            if let split, round < 8 {
                let pieces = splitEnvString(split)
                for argv in pieces.variants {
                    visit(argv + rest, flags, assigned, chdirs, unparseable || pieces.unbalanced, round + 1)
                }
                return
            }
            if rest.first == "-" {
                flags.append("-")
                rest.removeFirst()
            }
            while let head = rest.first, let name = assignmentName(head) {
                assigned.append(name)
                rest.removeFirst()
            }
            layers.append(EnvLayer(rest: rest, flags: flags, assigned: assigned, chdirs: chdirs, unparseable: unparseable))
        }
        visit(args, [], [], [], false, 0)
        return layers
    }

    /// Splits the string of `env -S` by the rules of `env` itself (GNU and BSD). Unknown escapes are read two
    /// ways, dropping and keeping the backslash, and the caller classifies both.
    private static func splitEnvString(_ text: String) -> (variants: [[String]], unbalanced: Bool) {
        let s = text.u16
        func run(_ keepUnknown: Bool) -> (argv: [String], unknown: Bool, unbalanced: Bool) {
            var argv: [String] = []
            var current: [UInt16] = []
            var started = false, inSingle = false, inDouble = false, unknown = false
            func push() {
                if started { argv.append(jsString(current)) }
                current = []
                started = false
            }
            func add(_ t: [UInt16]) {
                current += t
                started = true
            }
            var i = 0
            scan: while i < s.count {
                let ch = s[i]
                defer { i += 1 }
                if !inSingle && !inDouble && jsIsSpace(ch) { push(); continue }
                if !inSingle && !inDouble && ch == cu("#") && !started { break }
                if ch == cu("'") && !inDouble { inSingle.toggle(); started = true; continue }
                if ch == cu("\"") && !inSingle { inDouble.toggle(); started = true; continue }
                if ch == cu("$") && !inSingle {
                    var close = -1
                    if i + 1 < s.count && s[i + 1] == cu("{") {
                        var k = i + 2
                        while k < s.count && s[k] != cu("}") { k += 1 }
                        close = k < s.count ? k : -1
                    }
                    if close == -1 {
                        unknown = true
                        add([ch])
                        continue
                    }
                    add(Array(s[i...close]))
                    i = close
                    continue
                }
                if ch != cu("\\") { add([ch]); continue }

                let next: UInt16? = i + 1 < s.count ? s[i + 1] : nil
                if inSingle && next != cu("\\") && next != cu("'") { add([ch]); continue }
                guard let nx = next else {
                    unknown = true
                    if keepUnknown { add([ch]) }
                    break scan
                }
                i += 1
                switch nx {
                case cu("\""), cu("'"), cu("\\"), cu("$"), cu("#"):
                    add([nx])
                case cu("_"):
                    if inDouble { add([32]) } else { push() }
                case cu("c"):
                    if !inDouble { break scan }
                    unknown = true
                    add(keepUnknown ? "\\c".u16 : "c".u16)
                case cu("t"): add([9])
                case cu("n"): add([10])
                case cu("r"): add([13])
                case cu("f"): add([12])
                case cu("v"): add([11])
                default:
                    unknown = true
                    add(keepUnknown ? [cu("\\"), nx] : [nx])
                }
            }
            push()
            return (argv, unknown, inSingle || inDouble)
        }
        let main = run(false)
        if !main.unknown { return ([main.argv], main.unbalanced) }
        let kept = run(true)
        let same = kept.argv.map(\.u16) == main.argv.map(\.u16)
        return (same ? [main.argv] : [main.argv, kept.argv], main.unbalanced || kept.unbalanced)
    }

    /// Splits a command line into a flat list of pieces, including the commands inside `$(…)`, backticks,
    /// `bash -c '…'` and `ssh host '…'`.
    static func tokenize(_ command: String) -> [CommandSegment] {
        var out: [CommandSegment] = []
        walk(command, [], nil, 0, &out)
        if out.isEmpty {
            out.append(CommandSegment(raw: command, argv: [], wrappers: [], redirectTargets: [], readTargets: [],
                                      envAssignments: [], unparseable: true, sshHost: nil, chdirs: [], joiner: ""))
        }
        return out
    }

    private static func walk(_ source: String, _ wrappers: [String], _ sshHost: String?, _ depth: Int, _ out: inout [CommandSegment],
                             _ inheritedEnv: [String] = [], _ inheritedChdirs: [String] = [], _ outerJoiner: String = "") {
        if depth > maxDepth {
            out.append(CommandSegment(raw: source, argv: [], wrappers: wrappers, redirectTargets: [], readTargets: [],
                                      envAssignments: inheritedEnv, unparseable: true, sshHost: sshHost,
                                      chdirs: inheritedChdirs, joiner: outerJoiner))
            return
        }

        let scan = splitTopLevel(source)
        // A substitution runs while the words are expanded, outside any `&&` chain, so it is joined with `;`.
        for sub in scan.substitutions {
            walk(sub, wrappers + ["$()"], sshHost, depth + 1, &out, inheritedEnv, inheritedChdirs, ";")
        }

        for (k, piece) in scan.segments.enumerated() {
            let trimmed = piece.jsTrim
            if trimmed.isEmpty { continue }

            let stripped = stripRedirects(trimmed)
            let grouped = stripGrammar(stripped.command, trimmed)
            let inner = splitArgv(grouped.text)
            // A piece made only of a keyword, such as `}` or `then`, stays as it was.
            let useInner = !inner.argv.isEmpty
            let parsed = useInner ? inner : splitArgv(stripped.command)
            let joiner = scan.joiners[k].isEmpty ? outerJoiner : scan.joiners[k]
            let base = CommandSegment(raw: trimmed, argv: parsed.argv, wrappers: wrappers, redirectTargets: stripped.targets,
                                      readTargets: stripped.reads, envAssignments: inheritedEnv,
                                      unparseable: scan.unparseable || parsed.unbalanced, sshHost: sshHost,
                                      chdirs: inheritedChdirs, joiner: joiner)
            if useInner && !grouped.grammar.isEmpty { base.grammar = grouped.grammar }

            if base.unparseable || base.argv.isEmpty {
                out.append(base)
                continue
            }
            if let unwrapped = unwrap(base, depth, &out) { out.append(unwrapped) }
        }
    }

    private static let leadingKeyword = JSRegex.lit(#"^(\{|\}|then|do|else|elif)(?=\s|$)"#)
    private static let escapedCloser = JSRegex.lit(#"(^|[^\\])(\\\\)*\\\)$"#)

    /// Removes grouping brackets and shell keywords from a piece whose redirects are already gone.
    private static func stripGrammar(_ text: String, _ raw: String) -> (text: String, grammar: [String]) {
        var grammar: [String] = []
        var s = text.jsTrim
        if s.jsStarts("((") { return (s, grammar) }
        var opened = 0
        while true {
            if s.jsStarts("(") {
                grammar.append("(")
                opened += 1
                s = s.jsSlice(1).jsTrimStart
                continue
            }
            guard let keyword = leadingKeyword.exec(s) else { break }
            grammar.append(keyword[1]!)
            s = s.jsSlice(keyword.length).jsTrimStart
        }

        var excess = parenExcess(raw) + opened
        while excess > 0 && s.jsEnds(")") && !escapedCloser.test(s) {
            grammar.append(")")
            s = s.jsSlice(0, -1).jsTrimEnd
            excess -= 1
        }
        return (s, grammar)
    }

    /// Number of extra `)` in a piece, counted outside quotes, skipping the unit after a backslash.
    static func parenExcess(_ source: String) -> Int {
        let s = source.u16
        var depth = 0
        var quote: UInt16 = 0
        var i = 0
        while i < s.count {
            let ch = s[i]
            if ch == cu("\\") && quote != cu("'") { i += 2; continue }
            if quote != 0 {
                if ch == quote { quote = 0 }
                i += 1
                continue
            }
            if ch == cu("'") || ch == cu("\"") { quote = ch; i += 1; continue }
            if ch == cu("(") { depth += 1 } else if ch == cu(")") { depth -= 1 }
            i += 1
        }
        return -depth
    }

    private static let durationPattern = JSRegex.lit(#"^\d+(\.\d+)?[smhd]?$"#)

    static func commandBase(_ head: String) -> String {
        head.jsIncludes("/") ? head.jsSlice(head.jsLastIndexOf("/") + 1) : head
    }

    /// Removes wrapper layers. Returns the final piece to classify, or nil when the wrapper already pushed
    /// its inner commands into `out` (`bash -c`, `ssh host cmd`).
    private static func unwrap(_ seg: CommandSegment, _ depth: Int, _ out: inout [CommandSegment]) -> CommandSegment? {
        var argv = seg.argv
        var wrappers = seg.wrappers
        var env = seg.envAssignments
        var chdirs = seg.chdirs
        var sshHost = seg.sshHost
        var unparseable = seg.unparseable
        var guardCount = 0
        // Other splits of `env -S`, pushed into `out` right after the main piece.
        var alternatives: [CommandSegment] = []

        func variant(_ a: [String], _ w: [String], _ e: [String], _ c: [String], _ u: Bool, _ h: String?) -> CommandSegment {
            let s = seg.copy()
            s.argv = a; s.wrappers = w; s.envAssignments = e; s.chdirs = c; s.unparseable = u; s.sshHost = h
            return s
        }

        loop: while !argv.isEmpty {
            guardCount += 1
            if guardCount > 12 { break }
            let head = argv[0]
            let name = commandBase(head)

            // `VAR=value` before the command: removed to reach the real command, but the name is kept.
            if let assign = assignmentName(head) {
                env.append(assign)
                argv.removeFirst()
                continue
            }

            if passthrough.contains(name) && argv.count > 1 {
                wrappers.append(name)
                argv.removeFirst()
                continue
            }

            if flaggedPassthrough.contains(name) && argv.count > 1 {
                let rest = skipWrapperFlags(Array(argv.dropFirst()), flagArgWrappers[name] ?? [])
                if rest.isEmpty { break }
                wrappers.append(name)
                argv = rest
                continue
            }

            if name == "env" && argv.count > 1 {
                let layers = parseEnv(Array(argv.dropFirst()))
                guard let layer = layers.first else { break }
                func tag(_ l: EnvLayer) -> String { l.flags.isEmpty ? "env" : "env " + l.flags.joined(separator: " ") }
                for other in layers.dropFirst() {
                    if other.rest.isEmpty { continue }
                    let alt = unwrap(variant(other.rest, wrappers + [tag(other)], env + other.assigned, chdirs + other.chdirs,
                                             unparseable || other.unparseable, sshHost), depth, &alternatives)
                    if let alt { alternatives.append(alt) }
                }
                env += layer.assigned
                chdirs += layer.chdirs
                if layer.unparseable { unparseable = true }
                if layer.rest.isEmpty {
                    // `env FOO=bar` or `env -0` only print the environment.
                    if !layer.flags.isEmpty { wrappers.append(tag(layer)) }
                    break
                }
                wrappers.append(tag(layer))
                argv = layer.rest
                continue
            }

            if name == "sudo" && argv.count > 1 {
                let parsed = parseOptions(Array(argv.dropFirst()), sudoOptions)
                for o in parsed.options where o.flag == "-D" { if let v = o.value { chdirs.append(v) } }
                wrappers.append("sudo")
                // `sudo -e` is `sudoedit`: every operand is a file edited as root. The old reading, the rest as a
                // command, is still classified as its own piece.
                if parsed.options.contains(where: { $0.flag == "-e" }) {
                    if !parsed.rest.isEmpty {
                        let legacy = unwrap(variant(parsed.rest, wrappers, env, chdirs, unparseable, sshHost), depth, &alternatives)
                        if let legacy { alternatives.append(legacy) }
                    }
                    argv = ["sudoedit"] + parsed.rest
                    break
                }
                argv = parsed.rest
                continue
            }

            if name == "sudoedit" && argv.count > 1 {
                argv = [head] + parseOptions(Array(argv.dropFirst()), sudoOptions).rest
                break
            }

            if name == "doas" && argv.count > 1 {
                wrappers.append("doas")
                argv = parseOptions(Array(argv.dropFirst()), doasOptions).rest
                continue
            }

            // `watch` joins its arguments into one string run by sh, so the joined string is parsed again.
            if name == "watch" && argv.count > 1 {
                let rest = skipWrapperFlags(Array(argv.dropFirst()), flagArgWrappers["watch"] ?? [])
                if !rest.isEmpty {
                    walk(rest.joined(separator: " "), wrappers + ["watch"], sshHost, depth + 1, &out, env, chdirs, seg.joiner)
                    out += alternatives
                    return nil
                }
                break
            }

            if (name == "nice" || name == "timeout" || name == "xargs") && argv.count > 1 {
                wrappers.append(name)
                argv = skipWrapperFlags(Array(argv.dropFirst()), flagArgWrappers[name] ?? [])
                if name == "timeout", let first = argv.first, durationPattern.test(first) {
                    argv.removeFirst()
                }
                continue
            }

            if shellC.contains(name) {
                let flagIndex = argv.indices.first { $0 > 0 && (argv[$0] == "-c" || argv[$0] == "-lc" || argv[$0] == "-ic") }
                if let flagIndex, flagIndex + 1 < argv.count {
                    walk(argv[flagIndex + 1], wrappers + [name + " -c"], sshHost, depth + 1, &out, env, chdirs, seg.joiner)
                    out += alternatives
                    return nil
                }
                wrappers.append(name)
                argv.removeFirst()
                continue
            }

            if name == "ssh" {
                let parsedSsh = parseSsh(argv)
                if let remote = parsedSsh.remoteCommand {
                    walk(remote, wrappers + ["ssh"], parsedSsh.host, depth + 1, &out, env, [], seg.joiner)
                    out += alternatives
                    return nil
                }
                // `ssh host` with no command opens an interactive shell.
                wrappers.append("ssh")
                sshHost = parsedSsh.host
                break
            }

            if name == "docker" && argv.count > 1 && (argv[1] == "exec" || (argv.count > 2 && argv[1] == "compose" && argv[2] == "exec")) {
                let start = argv[1] == "exec" ? 2 : 3
                let rest = skipDockerExecArgs(Array(argv[min(start, argv.count)...]))
                if !rest.isEmpty {
                    wrappers.append("docker exec")
                    argv = rest
                    continue loop
                }
            }

            break
        }

        let result = variant(argv, wrappers, env, chdirs, unparseable, sshHost)
        if alternatives.isEmpty { return result }
        out.append(result)
        out += alternatives
        return nil
    }

    private static func skipWrapperFlags(_ argv: [String], _ flagsWithValue: Set<String>) -> [String] {
        var i = 0
        while i < argv.count {
            let a = argv[i]
            if !a.jsStarts("-") { break }
            if a == "--" { i += 1; break }
            if flagsWithValue.contains(a) { i += 2; continue }
            i += 1
        }
        return Array(argv[min(i, argv.count)...])
    }

    /// Skips the flags and the container name of `docker exec` to reach the command run inside.
    private static func skipDockerExecArgs(_ argv: [String]) -> [String] {
        let withValue: Set<String> = ["-u", "--user", "-w", "--workdir", "-e", "--env", "--env-file", "--index"]
        var i = 0
        while i < argv.count {
            let a = argv[i]
            if !a.jsStarts("-") { break }
            if withValue.contains(a) { i += 2; continue }
            i += 1
        }
        return Array(argv[min(i + 1, argv.count)...])
    }

    /// Splits `ssh [flags] host [command…]` into the host and the remote command.
    private static func parseSsh(_ argv: [String]) -> (host: String?, remoteCommand: String?) {
        let withValue: Set<String> = ["-o", "-p", "-i", "-l", "-F", "-J", "-L", "-R", "-D", "-b", "-c", "-E", "-e", "-I", "-m", "-O", "-Q", "-S", "-W", "-w"]
        var i = 1
        while i < argv.count {
            let a = argv[i]
            if !a.jsStarts("-") { break }
            if withValue.contains(a) { i += 2; continue }
            i += 1
        }
        guard i < argv.count else { return (nil, nil) }
        let host = argv[i]
        let rest = Array(argv[(i + 1)...])
        if rest.isEmpty { return (host, nil) }
        return (host, rest.joined(separator: " "))
    }

    struct TopLevelScan {
        var segments: [String]
        var joiners: [String]
        var substitutions: [String]
        var unparseable: Bool
    }

    /// Cuts the string at `;`, `&&`, `||`, `|`, `&`, newline (outside quotes) and collects `$(…)` and
    /// backtick contents to parse on their own.
    private static func splitTopLevel(_ text: String) -> TopLevelScan {
        let source = text.u16
        var segments: [String] = []
        var joiners: [String] = []
        var substitutions: [String] = []
        var unparseable = false
        var current: [UInt16] = []
        func cut(_ joiner: String) {
            segments.append(jsString(current))
            joiners.append(joiner)
            current = []
        }
        var inSingle = false, inDouble = false
        var i = 0
        while i < source.count {
            let ch = source[i]
            let next: UInt16? = i + 1 < source.count ? source[i + 1] : nil
            let prev: UInt16? = i > 0 ? source[i - 1] : nil
            defer { i += 1 }

            if inSingle {
                if ch == cu("'") { inSingle = false }
                current.append(ch)
                continue
            }
            if ch == cu("\\"), let next {
                current += [ch, next]
                i += 1
                continue
            }
            if ch == cu("'") && !inDouble { inSingle = true; current.append(ch); continue }
            if ch == cu("\"") { inDouble.toggle(); current.append(ch); continue }

            // Heredoc: free content that cannot be parsed, so fail closed.
            if !inDouble && ch == cu("<") && next == cu("<") { unparseable = true; current.append(ch); continue }

            // Process substitution `<(cmd)` and `>(cmd)`.
            if !inDouble && (ch == cu("<") || ch == cu(">")) && next == cu("(") {
                let end = matchParen(source, i + 1)
                if end < 0 { unparseable = true; current.append(ch); continue }
                substitutions.append(jsString(source[(i + 2)..<end]))
                current += source[i...end]
                i = end
                continue
            }

            if ch == cu("$") && next == cu("(") {
                let end = matchParen(source, i + 1)
                if end < 0 { unparseable = true; current.append(ch); continue }
                substitutions.append(jsString(source[(i + 2)..<end]))
                current += source[i...end]
                i = end
                continue
            }

            if ch == cu("`") {
                var end = i + 1
                while end < source.count && source[end] != cu("`") { end += 1 }
                if end >= source.count { unparseable = true; current.append(ch); continue }
                substitutions.append(jsString(source[(i + 1)..<end]))
                current += source[i...end]
                i = end
                continue
            }

            if !inDouble {
                if ch == cu(";") || ch == 10 { cut(jsString([ch])); continue }
                if ch == cu("&") && next == cu("&") { cut("&&"); i += 1; continue }
                if ch == cu("|") && next == cu("|") { cut("||"); i += 1; continue }
                // `2>&1` and `&>` are redirects, not separators.
                if ch == cu("&") && next == cu(">") { current.append(ch); continue }
                if ch == cu("&") && prev == cu(">") { current.append(ch); continue }
                // `>|` is the shell's forced overwrite, not a pipe.
                if ch == cu("|") && prev == cu(">") { current.append(ch); continue }
                if ch == cu("|") { cut("|"); continue }
                if ch == cu("&") { cut("&"); continue }
            }

            current.append(ch)
        }

        cut("")
        if inSingle || inDouble { unparseable = true }
        return TopLevelScan(segments: segments, joiners: joiners, substitutions: substitutions, unparseable: unparseable)
    }

    private static func matchParen(_ source: [UInt16], _ openIndex: Int) -> Int {
        var depth = 0
        var i = openIndex
        while i < source.count {
            if source[i] == cu("(") {
                depth += 1
            } else if source[i] == cu(")") {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return -1
    }

    /// Removes the redirects from a piece and collects the files written (`>`, `>>`) and read (`<`).
    /// `2>&1` and `> /dev/null` are not writes.
    private static func stripRedirects(_ text: String) -> (command: String, targets: [String], reads: [String]) {
        let segment = text.u16
        var targets: [String] = []
        var reads: [String] = []
        var out: [UInt16] = []
        var inSingle = false, inDouble = false
        var i = 0
        while i < segment.count {
            let ch = segment[i]
            if ch == cu("\\") && i + 1 < segment.count { out += [ch, segment[i + 1]]; i += 2; continue }
            if ch == cu("'") && !inDouble { inSingle.toggle(); out.append(ch); i += 1; continue }
            if ch == cu("\"") && !inSingle { inDouble.toggle(); out.append(ch); i += 1; continue }
            if inSingle || inDouble { out.append(ch); i += 1; continue }

            let isRedirect = ch == cu(">") || (ch == cu("<") && (i + 1 >= segment.count || segment[i + 1] != cu("<")))
            let lastIsFd = out.last.map { jsIsDigit($0) || $0 == cu("&") } ?? false
            let fdPrefixed = lastIsFd && ch == cu(">")
            if !isRedirect && !fdPrefixed { out.append(ch); i += 1; continue }

            // Drop the fd digit already copied (the `2` of `2>`).
            if fdPrefixed { out.removeLast() }

            var j = i
            while j < segment.count && (segment[j] == cu(">") || segment[j] == cu("<") || segment[j] == cu("&")
                                        || (segment[j] == cu("|") && j > 0 && segment[j - 1] == cu(">"))) { j += 1 }
            let isWrite = segment[i..<j].contains(cu(">"))
            while j < segment.count && segment[j] == 32 { j += 1 }
            var target: [UInt16] = []
            while j < segment.count && !jsIsSpace(segment[j]) { target.append(segment[j]); j += 1 }
            let t = jsString(target)
            let skip = target.isEmpty || target.allSatisfy(jsIsDigit) || t == "/dev/null" || t == "/dev/stdout" || t == "/dev/stderr"
            if !skip {
                if isWrite { targets.append(stripQuotes(t)) } else { reads.append(stripQuotes(t)) }
            }
            i = j
        }
        return (jsString(out).jsTrim, targets, reads)
    }

    private static func stripQuotes(_ token: String) -> String {
        let u = token.u16
        if u.count >= 2 {
            let first = u[0], last = u[u.count - 1]
            if (first == cu("'") && last == cu("'")) || (first == cu("\"") && last == cu("\"")) { return jsString(u[1..<(u.count - 1)]) }
        }
        return token
    }

    /// Cuts one piece into argv, removing quotes and keeping unexpanded variables as written.
    static func splitArgv(_ text: String) -> (argv: [String], unbalanced: Bool) {
        let segment = text.u16
        var argv: [String] = []
        var current: [UInt16] = []
        var started = false, inSingle = false, inDouble = false
        func push() {
            if started {
                argv.append(jsString(current))
                current = []
                started = false
            }
        }
        var i = 0
        while i < segment.count {
            let ch = segment[i]
            if ch == cu("\\") && i + 1 < segment.count && !inSingle {
                current.append(segment[i + 1])
                started = true
                i += 2
                continue
            }
            if ch == cu("'") && !inDouble { inSingle.toggle(); started = true; i += 1; continue }
            if ch == cu("\"") && !inSingle { inDouble.toggle(); started = true; i += 1; continue }
            if !inSingle && !inDouble && jsIsSpace(ch) { push(); i += 1; continue }
            current.append(ch)
            started = true
            i += 1
        }
        push()
        return (argv, inSingle || inDouble)
    }
}
