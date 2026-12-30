import Foundation

// Servers opened together, in one tab, with one click. No views here. Not to be mixed up with the groups of commands (TermFolder).

/// Which places, in order. Places go by their id, so an edited server is still found; one that is gone keeps its place until the person
/// takes it out.
struct TermGroup: Codable, Equatable {
    var id = UUID().uuidString
    var name = "", places: [String] = []
    /// What the servers were called that were removed here since: their ids say nothing. Not in files of 1.36 and before, which ignore it.
    var names: [String: String]?

    /// It can be kept in the file. One screen is enough here: earlier versions saved such groups.
    var isFine: Bool { !name.isEmpty && name.count <= 60 && TermCommand.isLine(name) && !places.isEmpty && places.count <= TermTiling.most }

    static let fewest = 2
    enum Problem: Equatable { case noName, name, taken, few, many }
    /// What is wrong with it in a form. A name it has already stays allowed, also when another group has the same from before.
    func problem(among all: [TermGroup] = []) -> Problem? {
        let g = tidied
        if g.name.isEmpty { return .noName }
        if g.name.count > 60 || !TermCommand.isLine(g.name) { return .name }
        if all.first(where: { $0.id == id })?.name != g.name, all.contains(where: { $0.id != id && TermFolder.same($0.name, g.name) }) { return .taken }
        return places.count < Self.fewest ? .few : places.count > TermTiling.most ? .many : nil
    }
    var tidied: TermGroup {
        var g = self
        g.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        g.names = names?.filter { places.contains($0.key) }
        if g.names?.isEmpty == true { g.names = nil }
        return g
    }

    /// In it, or out of it. A server that is in it twice goes whole. False: there is no room.
    @discardableResult
    mutating func turn(_ place: String) -> Bool {
        if places.contains(place) { places.removeAll { $0 == place }; return true }
        guard places.count < TermTiling.most else { return false }
        places.append(place)
        return true
    }

    /// Those it opens, in order.
    func found(in all: [TermSession.Kind]) -> [TermSession.Kind] { places.compactMap { id in all.first { $0.id == id } } }
    /// Those that are not there any more, each once.
    func missing(from all: [TermSession.Kind]) -> [String] {
        let known = Set(all.map(\.id))
        return places.enumerated().filter { i, p in !known.contains(p) && places.firstIndex(of: p) == i }.map(\.element)
    }
    /// What a missing one is called.
    func name(ofMissing place: String) -> String {
        if place.hasPrefix("config:") { return String(place.dropFirst(7)) }
        return names?[place].map { String($0.prefix(60)) } ?? L("a removed server", "một server đã xoá")
    }
    /// "3 servers"; with this Mac in it, or a server twice, they are screens.
    var count: String {
        let n = places.count
        if places.contains("local") || Set(places).count < n { return L(n == 1 ? "1 screen" : "\(n) screens", "\(n) màn") }
        return L(n == 1 ? "1 server" : "\(n) servers", "\(n) server")
    }
}
