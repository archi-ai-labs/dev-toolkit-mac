import AppKit

/// Settings of both halves of Typing.
enum TypingPrefs {
    static let languageKey = "typing.language", memoryKey = "typing.languageMemory", countKey = "typing.count", maskKey = "typing.mask", passedKey = "typing.passed"
    private static var d: UserDefaults { .standard }
    /// Off until the person switches it on.
    static var language: Bool { get { d.bool(forKey: languageKey) } set { d.set(newValue, forKey: languageKey) } }
    static var count: Bool { get { d.object(forKey: countKey) as? Bool ?? true } set { d.set(newValue, forKey: countKey) } }
    static var mask: Bool { get { d.object(forKey: maskKey) as? Bool ?? true } set { d.set(newValue, forKey: maskKey) } }
    /// Suggestions the person said no to.
    static var passed: Set<String> { get { Set(d.stringArray(forKey: passedKey) ?? []) } set { d.set(newValue.sorted(), forKey: passedKey) } }
    static var memory: LanguageMemory {
        get { d.data(forKey: memoryKey).flatMap { try? JSONDecoder().decode(LanguageMemory.self, from: $0) } ?? LanguageMemory() }
        set { if let data = try? JSONEncoder().encode(newValue) { d.set(data, forKey: memoryKey) } }
    }
    /// What may be written is listed in TypingNumbers.
    static func log(_ event: String, _ props: [String: Any]) { if count { UsageLog.shared.log(event, props) } }
}

/// Brings back, in each app, the keyboard source the person last chose there (rules in AppLanguage.swift).
/// Watches only while it is switched on. Reads no keys: only which app is in front and which source is selected.
@MainActor
final class LanguageKeeper {
    static let shared = LanguageKeeper()

    private(set) var desk = LanguageDesk()
    private var sources: [KeySource] = []
    private var watching = false
    private var turn = 0            // grows with every app that comes forward and every change the person makes
    var onChange: (() -> Void)?

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Without `watching` only the page's state is read: a test run must not touch the keyboard.
    func start(watching: Bool = true) {
        desk.memory = TypingPrefs.memory
        if TypingPrefs.language, watching { watch() }
    }

    func set(_ on: Bool) {
        TypingPrefs.language = on
        if on { watch() } else { unwatch() }
    }

    func edit(_ change: (inout LanguageMemory) -> Void) {
        change(&desk.memory)
        TypingPrefs.memory = desk.memory
    }

    private func watch() {
        guard !watching else { return }
        watching = true
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sourceChanged), name: InputSources.changed, object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        arrived(NSWorkspace.shared.frontmostApplication)
    }

    private func unwatch() {
        guard watching else { return }
        watching = false; turn += 1
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        desk.away()
    }

    @objc private func activated(_ n: Notification) {
        arrived(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    private func arrived(_ app: NSRunningApplication?) {
        turn += 1
        guard let id = app?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return desk.away() }
        sources = InputSources.all()
        let hadUsual = desk.memory.usual
        let want = desk.arrived(id, now: now, current: InputSources.current(), sources: sources, secure: InputSources.secure)
        if desk.memory.usual != hadUsual { TypingPrefs.memory = desk.memory }
        guard let want else { return }
        guard InputSources.select(want) else { return desk.failed() }
        let mine = turn
        // Looked at once more, and asked for once more. Never a tug of war: a change by the person or another app ends it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.turn == mine else { return }
            if InputSources.current() != want, !InputSources.secure { InputSources.select(want) }
            if InputSources.current() == want { TypingPrefs.log("lang.auto", ["app": id, "to": want]) } else { self.desk.failed() }
        }
    }

    @objc private func sourceChanged() {
        let id = InputSources.current()
        switch desk.changed(to: id, now: now, secure: InputSources.secure, perDocument: InputSources.perDocument) {
        case .ours, .system: break
        case .person(let corrected, let early):
            turn += 1
            TypingPrefs.memory = desk.memory
            TypingPrefs.log("lang.manual", ["app": desk.app ?? "", "to": id, "corrected": corrected, "early": early])
            onChange?()
        }
    }
}
