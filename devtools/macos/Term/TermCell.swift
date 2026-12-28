import Foundation

// One character on the terminal's screen, and how wide a character is. Everything here is plain memory: the hot path
// (100,000 lines as fast as they come) must not allocate or count references.

/// Colours are one word: 0 is the terminal's own colour, `palette | 0…255`, or `rgb | RRGGBB`.
enum TermColour {
    static let standard: UInt32 = 0
    static let palette: UInt32 = 1 << 24
    static let rgb: UInt32 = 2 << 24
}

enum TermFlag {
    static let bold: UInt16 = 1, dim: UInt16 = 2, italic: UInt16 = 4, underline: UInt16 = 8
    static let inverse: UInt16 = 16, hidden: UInt16 = 32, strike: UInt16 = 64
    /// What a program can switch on; the others belong to the cell.
    static let style: UInt16 = 127
    /// Two columns wide; its right half; and the empty last column before a wide character that went to the next row.
    static let wide: UInt16 = 256, tail: UInt16 = 512, spacer: UInt16 = 1024
}

struct TermCell: Equatable {
    var ch: UInt32 = 32
    var fg: UInt32 = 0
    var bg: UInt32 = 0
    var flags: UInt16 = 0
    /// Marks drawn on top of the character (TermMarks), 0 for none.
    var marks: UInt16 = 0

    @inline(__always) func sameStyle(_ o: TermCell) -> Bool {
        fg == o.fg && bg == o.bg && (flags ^ o.flags) & TermFlag.style == 0
    }
}

/// Marks that have no single character of their own with their letter: kept once each, a limited number of them, so output
/// made to waste memory cannot.
final class TermMarks {
    static let most = 4096, longest = 8
    private var lists: [[UInt32]] = [[]]
    private var ids: [[UInt32]: UInt16] = [[]: 0]
    private var composed: [UInt64: UInt32] = [:]

    func list(_ id: UInt16) -> [UInt32] { Int(id) < lists.count ? lists[Int(id)] : [] }

    /// The set `id` with one more mark; unchanged when it is long enough or there are too many sets.
    func adding(_ mark: UInt32, to id: UInt16) -> UInt16 {
        let now = list(id)
        guard now.count < Self.longest else { return id }
        let next = now + [mark]
        if let known = ids[next] { return known }
        guard lists.count < Self.most else { return id }
        lists.append(next)
        ids[next] = UInt16(lists.count - 1)
        return UInt16(lists.count - 1)
    }

    /// Letter and mark as one character, where there is one: every Vietnamese letter, as file names on a Mac spell them apart.
    func compose(_ letter: UInt32, _ mark: UInt32) -> UInt32? {
        let key = UInt64(letter) << 32 | UInt64(mark)
        if let c = composed[key] { return c == 0 ? nil : c }
        var made: UInt32 = 0
        if let a = Unicode.Scalar(letter), let b = Unicode.Scalar(mark) {
            var s = String.UnicodeScalarView(); s.append(a); s.append(b)
            let one = String(s).precomposedStringWithCanonicalMapping.unicodeScalars
            if one.count == 1, let c = one.first { made = c.value }
        }
        if composed.count >= Self.most { composed.removeAll(keepingCapacity: true) }
        composed[key] = made
        return made == 0 ? nil : made
    }
}

/// Columns a character takes: 0 for marks and invisible ones, 2 for East Asian and emoji, 1 for the rest.
enum TermWidth {
    private static let known: UnsafeMutablePointer<UInt8> = {   // 0 not asked yet, otherwise width + 1
        let p = UnsafeMutablePointer<UInt8>.allocate(capacity: 0x20000)
        p.initialize(repeating: 0, count: 0x20000)
        return p
    }()
    private static let lock = NSLock()

    @inline(__always) static func of(_ c: UInt32) -> Int {
        c < 0x300 ? 1 : lookUp(c)
    }

    private static func lookUp(_ c: UInt32) -> Int {
        guard c < 0x20000 else { return (0x20000...0x3FFFD).contains(c) ? 2 : (0xE0000...0xE0FFF).contains(c) ? 0 : 1 }
        lock.lock(); defer { lock.unlock() }
        if known[Int(c)] != 0 { return Int(known[Int(c)]) - 1 }
        let w = work(c)
        known[Int(c)] = UInt8(w + 1)
        return w
    }

    private static let wide: [ClosedRange<UInt32>] = [
        0x1100...0x115F, 0x2329...0x232A, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
        0xA960...0xA97F, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE10...0xFE19, 0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6,
        0x16FE0...0x18DFF, 0x1AFF0...0x1B2FF, 0x1F200...0x1F202, 0x1F210...0x1F23B, 0x1F240...0x1F248,
    ]

    private static func work(_ c: UInt32) -> Int {
        guard let s = Unicode.Scalar(c) else { return 1 }
        switch s.properties.generalCategory {
        case .nonspacingMark, .enclosingMark: return 0
        case .format: return c == 0xAD ? 1 : 0
        default: break
        }
        if (0x1160...0x11FF).contains(c) { return 0 }   // the inner parts of a Korean syllable
        if s.properties.isEmojiPresentation { return 2 }
        return wide.contains { $0.contains(c) } ? 2 : 1
    }
}
