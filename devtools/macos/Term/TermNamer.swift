import AppKit

/// The names on offer in one form: the rules' at once, and the model's after them where the person chose that and the rules are
/// not sure. It only ever offers; what is typed is the form's own business.
@MainActor final class TermNamer {
    /// Asks Haiku or the model on this Mac: which, the words for the system, the question; its answer, or nil. Set by the app.
    static var ask: ((TermNamingMode, String, String) async -> String?)?
    /// Whether that one can be used now, and which model it is.
    static var look: (TermNamingMode) async -> TermNamingModel = { _ in TermNamingModel() }
    /// How long after the command was left. The group may still be typed then, which starts it again.
    static var rest = Duration.milliseconds(700)
    /// Each question that was answered is asked once. In memory only.
    private static var known: [String: String] = [:]
    static func forget() { known = [:] }

    private(set) var names: [String] = []
    var onChange: () -> Void = {}
    private var wait: Task<Void, Never>?, last: (text: String, group: String)?, asked = false
    let mode: TermNamingMode
    init(_ mode: TermNamingMode = .saved()) { self.mode = mode }

    /// `open`: nothing was typed as the name, so a better one may still come. Someone who types their own is not asked for.
    /// `writing`: the keyboard is in the command. Half a command goes nowhere; a question that is under way for the same one stays.
    func command(_ text: String, group: String, among all: [TermCommand], closed: [String], open: Bool, writing: Bool = false) {
        guard mode != .off else { return }
        let same = last.map { $0 == (text, group) } ?? false
        if !same || !open { stop() }
        if !same {
            last = (text, group); asked = false
            let own = TermNaming.command(text, group: group, among: all, closed: closed)
            asked = own.sure   // then there is nothing to ask
            set(own.list)
        }
        guard mode.asks, open, !writing, !asked, wait == nil, let ask = Self.ask else { return }
        let own = names, mode = mode
        wait = Task { [weak self] in
            try? await Task.sleep(for: Self.rest)
            if Task.isCancelled { return }
            var answer = ""
            if let question = TermNaming.question(text, group: group, among: all, closed: closed) {
                let kept = mode.rawValue + question
                if let old = Self.known[kept] { answer = old } else {
                    let said = await ask(mode, TermNaming.system, question)
                    if Task.isCancelled { return }
                    if Self.known.count >= 100 { Self.known = [:] }
                    if let said { answer = said; Self.known[kept] = said }
                }
            }
            guard let self else { return }
            self.wait = nil; self.asked = true
            let better = TermNaming.read(answer, command: text, taken: all.filter { TermFolder.same($0.group, group) }.map(\.name))
            if !better.isEmpty { self.set(TermNaming.good(better + own, taken: [])) }
        }
    }
    func set(_ list: [String]) { if mode != .off, list != names { names = list; onChange() } }
    /// The form is gone, or the command is another: no answer is waited for.
    func stop() { wait?.cancel(); wait = nil }
}
