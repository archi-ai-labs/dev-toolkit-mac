import Foundation

// What the app draws in an answer it gives by itself: the Mac's numbers as cards, and lists as rows with an icon, a value
// and a bar instead of one long sentence. Pure. Tested in Tests/Buddy.

/// One number the app shows as a card above an answer about the Mac.
struct MacFact: Equatable {
    var value: String, label: String
    /// 0…1: a bar under the number.
    var share: Double? = nil
    /// A word in orange beside it ("Căng"): this number needs a look.
    var warn: String? = nil
}

/// A list inside an answer: ports, busy apps, the network, what the buddy can do.
struct AnswerCard: Equatable {
    struct Row: Equatable {
        var icon: String, title: String, detail = "", value = ""
        /// 0…1: a bar under the words, measured against the longest one in the card.
        var share: Double? = nil
        /// Pressing the row says this, as if typed.
        var say: String? = nil
        /// Pressing the row opens this web address in the browser.
        var open: String? = nil
    }
    var rows: [Row] = []
    /// Short names with nothing more to say about them, set side by side.
    var tags: [String] = []
    /// A quiet line under it: what a number means, how many more there are.
    var note = ""

    /// A title from the web inside a link: nothing in it can be read as Markdown or as a mark.
    static func plain(_ s: String) -> String { String(s.map { "[]*_`\\".contains($0) ? " " : $0 }).split(separator: " ").joined(separator: " ") }

    /// The same as a Markdown list: what is copied, and what is kept on disk in place of the drawing.
    var markdown: String {
        var out = rows.map { r in "- " + (r.open.flatMap(Headline.web).map { "[\(Self.plain(r.title))](\($0.absoluteString.replacingOccurrences(of: ")", with: "%29")))" } ?? "**\(r.title)**") + (r.value.isEmpty ? "" : ": \(r.value)") + (r.detail.isEmpty ? "" : " · \(r.detail)") }
        if !tags.isEmpty { out.append(tags.joined(separator: ", ")) }
        if !note.isEmpty { out.append((out.isEmpty ? "" : "\n") + "> " + note) }
        return out.joined(separator: "\n")
    }
}

/// An answer the app gives by itself: a sentence, and what is drawn under it.
struct AnswerLook: Equatable {
    var text: String, card: AnswerCard? = nil
}

enum MacFacts {
    /// The cards for what was asked; none for questions that are not about these numbers. Unknown numbers have no card.
    static func cards(_ asked: [MacQuestion], _ r: BuddyReading) -> [MacFact] {
        let all = asked.contains(.status)
        var out: [MacFact] = []
        if all || asked.contains(.cpu), let c = r.cpu {
            out.append(MacFact(value: "\(Int(c.rounded()))%", label: "CPU", share: min(1, max(0, c / 100)), warn: c > 80 ? L("Busy", "Bận") : nil))
        }
        if all || asked.contains(.ram), let m = r.ram {
            out.append(MacFact(value: "\(Int(m.rounded()))%", label: "RAM", share: min(1, max(0, m / 100)),
                               warn: r.pressure >= 4 ? L("Almost full", "Sắp đầy") : r.pressure >= 2 ? L("Tight", "Căng") : nil))
        }
        if all || asked.contains(.battery), let b = r.battery {
            out.append(MacFact(value: "\(b)%", label: r.onAC ? L("Battery, charging", "Pin, đang sạc") : L("Battery", "Pin"),
                               warn: b < 20 && !r.onAC ? L("Low", "Yếu") : nil))
        }
        if all || asked.contains(.disk), let d = r.diskFree {
            out.append(MacFact(value: bytes(d), label: L("Disk free", "Ổ đĩa trống"), warn: d < 10e9 ? L("Low", "Sắp hết") : nil))
        }
        return out
    }

    /// "34·61": the quota used in 5 hours and in 7 days, each with its bar. Empty when the text is not two numbers.
    static func quota(_ r: BuddyReading) -> [MacFact] {
        let n = (r.quota ?? "").split { !$0.isNumber }.compactMap { Double($0) }
        guard n.count == 2 else { return [] }
        return [MacFact(value: "\(Int(n[0]))%", label: L("Used in 5 hours", "Đã dùng trong 5 giờ"), share: min(1, n[0] / 100)),
                MacFact(value: "\(Int(n[1]))%", label: L("Used in 7 days", "Đã dùng trong 7 ngày"), share: min(1, n[1] / 100),
                        warn: r.quotaShort ? L("Runs out early", "Sẽ hết sớm") : nil)]
    }

    /// The time, with the date under it.
    static func time(_ now: Date) -> MacFact {
        let vi = Lang.current == .vi, f = DateFormatter()
        f.locale = Locale(identifier: vi ? "vi_VN" : "en_US")
        f.dateFormat = vi ? "HH:mm" : "h:mm a"; let clock = f.string(from: now)
        f.dateFormat = vi ? "EEEE, dd/MM/yyyy" : "EEEE, MMMM d"; let day = f.string(from: now)
        return MacFact(value: clock, label: day.prefix(1).uppercased() + day.dropFirst())
    }

    /// The cards as a Markdown list, for copying and for the kept chat.
    static func markdown(_ cards: [MacFact]) -> String {
        cards.map { "- **\($0.label)**: \($0.value)" + ($0.warn.map { " · \($0)" } ?? "") }.joined(separator: "\n")
    }

    /// "48,2 GB" in Vietnamese, "48.2 GB" in English: one decimal under 100, none above.
    static func bytes(_ b: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = max(0, b), i = 0
        while v >= 1000, i < units.count - 1 { v /= 1000; i += 1 }
        let s = v >= 100 || i == 0 ? String(Int(v.rounded())) : String(format: "%.1f", v)
        return (Lang.current == .vi ? s.replacingOccurrences(of: ".", with: ",") : s) + " " + units[i]
    }

    /// Told to the model under the cards, so it answers instead of reading the numbers out again.
    static func told(_ cards: [MacFact]) -> String {
        "The person already sees these numbers as cards above your answer: "
            + cards.map { "\($0.label) \($0.value)" + ($0.warn.map { " (\($0))" } ?? "") }.joined(separator: ", ")
            + ". Do not repeat them; start with what they mean for the question."
    }
}
