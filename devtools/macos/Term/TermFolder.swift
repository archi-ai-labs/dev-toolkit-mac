import Foundation

// The groups the person keeps their commands in: names only. No views here. A group is there from when it is made until it is removed,
// with commands in it or without.

enum TermFolder {
    enum Problem: Equatable { case empty, long, control, taken }

    static func tidied(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// A name as a group can have it.
    static func isFine(_ s: String) -> Bool { !s.isEmpty && s.count <= 40 && TermCommand.isLine(s) }
    /// Capitals make no other group; marks do.
    static func same(_ a: String, _ b: String) -> Bool { a.compare(b, options: .caseInsensitive) == .orderedSame }
    /// What is wrong with a new name. `old`: the one it takes the place of.
    static func problem(_ name: String, among all: [String], old: String? = nil) -> Problem? {
        let n = tidied(name)
        if n.isEmpty { return .empty }
        if n.count > 40 { return .long }
        if !TermCommand.isLine(n) { return .control }
        return all.contains { $0 != old && same($0, n) } ? .taken : nil
    }
    static func inOrder(_ all: some Sequence<String>) -> [String] {
        Set(all).subtracting([""]).sorted { let o = $0.localizedStandardCompare($1); return o == .orderedSame ? $0 < $1 : o == .orderedAscending }
    }
    /// Typed by hand in other capitals it is still the group that is there.
    static func settled(_ typed: String, _ all: [String]) -> String { let t = tidied(typed); return all.contains(t) ? t : all.first { same($0, t) } ?? t }

    // MARK: The list under the field

    enum Offer: Equatable {
        /// `hint`: the command seems to belong there.
        case pick(String, hint: Bool)
        case make(String)
    }
    /// Nothing typed: all of them. Otherwise those that have it, first the ones that begin with it; and last the way to a new one.
    static func offers(_ typed: String, _ all: [String], command: String) -> [Offer] {
        let t = tidied(typed), hint = hint(command, all)
        let found = all.filter { TermRecipe.found(t, in: $0) }
        func rank(_ s: String) -> Int { s == hint ? 0 : !t.isEmpty && TermRecipe.starts(s, with: t) ? 1 : 2 }
        let list = found.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map { Offer.pick($0.element, hint: $0.element == hint) }
        return list + (problem(t, among: all) == nil ? [.make(t)] : [])
    }
    /// The group that has the name of the program, or of the library's subject for it. Nil when that is not plain.
    static func hint(_ command: String, _ all: [String]) -> String? {
        guard let p = program(command) else { return nil }
        if let g = all.first(where: { TermRecipe.words($0).contains(p) }) { return g }
        let subjects = Set(TermRecipe.all.filter { program($0.text) == p }.map(\.group))
        return subjects.count == 1 ? all.first { TermRecipe.bare($0) == TermRecipe.bare(subjects.first!) } : nil
    }
    /// `docker` of `sudo FOO=1 /usr/bin/docker ps`.
    static func program(_ command: String) -> String? {
        for w in command.split(separator: " ") {
            if ["sudo", "env", "time", "nohup", "exec"].contains(w) || w.contains("=") && !w.contains("/") { continue }
            if w.hasPrefix("-") { return nil }
            let n = w.split(separator: "/").last.map { TermRecipe.bare(String($0)) } ?? ""
            return n.count > 1 && n.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) } ? n : nil
        }
        return nil
    }
}

extension TermRecipe {
    /// Small letters without marks.
    static func bare(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d") }
    static func words(_ s: String) -> [String] { bare(s).split { !($0.isLetter || $0.isNumber || "-_.".contains($0)) }.map(String.init) }
    static func starts(_ s: String, with t: String) -> Bool { bare(s).hasPrefix(bare(t)) }
}
