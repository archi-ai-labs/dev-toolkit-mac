import Foundation

// The Mac's numbers as cards above an answer, drawn by the app. Pure. Tested in Tests/Buddy.

/// One number the app shows as a card above an answer about the Mac.
struct MacFact: Equatable {
    var value: String, label: String
    /// 0…1: a bar under the number.
    var share: Double? = nil
    /// A word in orange beside it ("Căng"): this number needs a look.
    var warn: String? = nil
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
