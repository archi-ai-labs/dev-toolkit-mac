import AppKit
import Carbon.HIToolbox
import WebKit

/// Clipboard stack (merged from ClipStack): ⌘⇧V bezel, quick translation (⌃⇧T twice),
/// and the Clip tab of the popover (ClipHistoryBridge below gives the page the history only when it asks).
///
/// History lives only in RAM and is never written to disk.
/// Since the merge it shares a process with Dev Buddy (which has network access): the old
/// sandbox guarantee no longer applies, so the code itself must never send `store` anywhere.
@MainActor
final class ClipController: NSObject {
    /// The translate shortcut is a double tap, the same way DeepL uses one chord twice.
    private let translateDoublePress: TimeInterval = 0.5

    /// Only these switches are persisted. Prefixed: Dev Buddy shares the same UserDefaults.
    private enum Pref {
        static let autoPaste = "clip.autoPaste"
        static let clearOnLock = "clip.clearOnLock"
        static let paused = "clip.paused"                   // recording switched off by the person; stays off after a relaunch
        static let translateEngine = "clip.translateEngine"
        static let translateEngines = "clip.translateEngines"
        static let translateSource = "clip.translateSource"
        static let translateTarget = "clip.translateTarget"
        static let decodeRulesOff = "clip.decodeRulesOff"   // ids of optional ⌃⇧T T rules the user switched off
        static let autoDecode = "clip.autoDecode"           // show the badge when a selection decodes, no hotkey
    }

    private var autoDecode: Bool {
        get { defaults.bool(forKey: Pref.autoDecode) }
        set { defaults.set(newValue, forKey: Pref.autoDecode); applyAutoDecode() }
    }
    private let selectionWatcher = SelectionWatcher()
    private let badge = SelectionBadge()

    private var decodeRulesOff: Set<String> {
        get { Set(defaults.stringArray(forKey: Pref.decodeRulesOff) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Pref.decodeRulesOff) }
    }

    private let store = ClipStore()
    private let watcher = PasteboardWatcher()
    private let secrets = SecretMemo()
    /// The app a clip picked in the panel goes to: the last one in front that is not Dev Buddy.
    /// Known from the first moment: opened by hand, the app itself is soon in front, and nobody "came to front" before it.
    private var lastFront = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? nil : $0 }
    private var bezel: BezelController!
    /// Set by the app once the vault exists: a name chosen in the bezel, and whether to type it.
    var onVaultUse: ((String, Bool) -> Void)?
    /// Reads one Vault value already chosen for translation. The secret stays in this process.
    var onVaultValue: ((String, @escaping (String?) -> Void) -> Void)?
    /// No starred key: the bezel's Vault control opens the panel on the Vault tab.
    var onOpenVault: (() -> Void)?
    private var hotKey: HotKey?
    private var translateHotKey: HotKey?
    private var speakHotKey: HotKey?
    private var lastTranslatePress: Date?
    private var isTranslating = false
    private lazy var grabber: SelectionGrabber = {
        let g = SelectionGrabber(watcher: watcher, keys: copyKeys, mayPress: { Paster.hasPermission }, press: { Paster.sendCommand(CGKeyCode(kVK_ANSI_C), overTyping: $0) })
        // The last copy is on the clipboard again, at another place of its count.
        g.onRestored = { [weak self] before in
            guard let self, self.lastCopy?.counts.contains(before) == true else { return }
            self.lastCopy?.counts.insert(self.watcher.count)
        }
        return g
    }()
    private let appleTranslator = AppleTranslator()
    private let haikuClient = PortClient(provider: AiProxyAPI.claudeProvider, model: HaikuAPI.model)
    private let openRouterClient = PortClient(provider: AiProxyAPI.openRouterProvider, model: OpenRouterAPI.model)
    /// One result per model for this sentence and this language pair. Switching back does not translate again.
    private var tabCache: [TranslateEngine: (source: String, pair: String, text: String, terms: [HaikuAPI.Term])] = [:]
    /// The panel with a translation or a decoded value, made when it is first shown: most days nobody asks for it, and it held 2 MB.
    private var translatePanel: TranslatePanel {
        if let madePanel { return madePanel }
        let p = TranslatePanel()
        prepare(p); madePanel = p
        return p
    }
    private var madePanel: TranslatePanel?
    private let defaults = UserDefaults.standard

    private var autoPaste: Bool {
        get { defaults.bool(forKey: Pref.autoPaste) }
        set { defaults.set(newValue, forKey: Pref.autoPaste) }
    }
    private var clearOnLock: Bool {
        get { defaults.bool(forKey: Pref.clearOnLock) }
        set { defaults.set(newValue, forKey: Pref.clearOnLock) }
    }
    private var canAutoPaste: Bool { autoPaste && Paster.hasPermission }
    private var engine: TranslateEngine {
        get { TranslateEngine(rawValue: defaults.string(forKey: Pref.translateEngine) ?? "") ?? .apple }
        set { defaults.set(newValue.rawValue, forKey: Pref.translateEngine) }
    }
    /// Every model with a ring. Order is always Apple, Haiku, OpenRouter. At least one stays on.
    private var engines: [TranslateEngine] {
        get {
            let raw = defaults.string(forKey: Pref.translateEngines) ?? ""
            let picked = Set(raw.split(separator: ",").compactMap { TranslateEngine(rawValue: String($0)) })
            let ordered = TranslateEngine.order.filter { picked.contains($0) }
            return ordered.isEmpty ? [engine] : ordered
        }
        set {
            let ordered = TranslateEngine.order.filter { newValue.contains($0) }
            let kept = ordered.isEmpty ? [TranslateEngine.apple] : ordered
            defaults.set(kept.map(\.rawValue).joined(separator: ","), forKey: Pref.translateEngines)
            defaults.set(kept[0].rawValue, forKey: Pref.translateEngine)
        }
    }
    private var sourceLang: TranslateLang {
        get { TranslateLang(rawValue: defaults.string(forKey: Pref.translateSource) ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: Pref.translateSource) }
    }
    private var targetLang: TranslateLang {
        get {
            let stored = TranslateLang(rawValue: defaults.string(forKey: Pref.translateTarget) ?? "") ?? .vi
            return stored == .auto ? .vi : stored
        }
        set { defaults.set((newValue == .auto ? TranslateLang.vi : newValue).rawValue, forKey: Pref.translateTarget) }
    }

    func start() {
        defaults.register(defaults: [Pref.autoPaste: true, Pref.clearOnLock: true, Pref.autoDecode: true,
                                     Pref.translateEngine: TranslateEngine.apple.rawValue,
                                     Pref.translateSource: TranslateLang.auto.rawValue,
                                     Pref.translateTarget: TranslateLang.vi.rawValue])
        if defaults.object(forKey: Pref.translateEngines) == nil {
            defaults.set(engine.rawValue, forKey: Pref.translateEngines)
        }
        let clip = HotkeyPrefs.binding(HotkeyPrefs.clip)
        bezel = BezelController(store: store, holdModifiers: clip.nsMods,
                                holdSymbol: clip.symbol) { [weak self] text, masked in self?.choose(text, masked: masked) }
        bezel.onDelete = { [weak self] in self?.forgetOldMasks() }
        bezel.maskFor = { [weak self] text in self?.mask(text) }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(cameToFront(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        bezel.willAutoPaste = { [weak self] in self?.canAutoPaste ?? false }
        bezel.vaultRows = {
            let starred = VaultFavorites.names()
            return VaultStore.catalogSnapshot().compactMap { entry -> (name: String, kind: String, kindId: String)? in
                guard starred.contains(entry.name) else { return nil }
                let kind = entry.kinds.first
                return (name: entry.name, kind: kind?.label ?? "", kindId: kind?.rawValue ?? "")
            }
        }
        bezel.onVaultPick = { [weak self] name, paste in self?.onVaultUse?(name, paste) }
        bezel.onOpenVault = { [weak self] in self?.onOpenVault?() }
        bezel.hasVault = { !VaultStore.catalogSnapshot().isEmpty }

        watchCopies()
        bindClipHotkeys()
        observeLockAndSleep()
        selectionWatcher.onActivity = { [weak self] in self?.badge.activity() }
        selectionWatcher.onMouseDown = { [weak self] in self?.madePanel?.closeIfPassive() }
        selectionWatcher.onSelection = { [weak self] text in self?.selectionChanged(text) }
        selectionWatcher.readByCopy = { [weak self] in
            guard let self, !self.isTranslating else { return nil }
            return try? await self.grabber.grab(silent: true)
        }
        applyAutoDecode()
        VaultStore.preloadCatalog()
        KeyStore.preloadPresence { [weak self] in self?.onChange?() }
        // No Vault preload here: the AI port usually still holds the key, and a read after a rebuild
        // can bring up the Keychain dialog. The key is read only when the port answers 401.

    }

    private func prepare(_ p: TranslatePanel) {
        p.onCopy = { [weak self] translation in
            self?.store.push(translation)
            self?.watcher.write(translation)
        }
        // The panel's model row is the same set as Settings. Turning one on translates it; a cached one is shown again.
        p.onEngines = { [weak self] chosen, source in
            guard let self else { return }
            let turningOnHaiku = chosen.contains(.haiku) && !self.engines.contains(.haiku)
            self.engines = chosen
            if turningOnHaiku, VaultKeyChoice.name(for: .haiku) == nil, KeyStore.sessionRead() == nil {
                self.enterAPIKey()
            }
            Task { await self.translate(source) }
        }
        p.canOpen = { Self.tool(for: $0.kind) != nil }
        p.onOpen = { [weak self] decoded, source in
            guard let tool = Self.tool(for: decoded.kind) else { return }
            self?.onOpenTool?(tool, source)
        }
    }

    /// The history and the card on ⌘C C; no shortcut and no window yet.
    func watchCopies() {
        watcher.onText = { [weak self] text in self?.store.push(text); self?.secrets.prepare(text); self?.forgetOldMasks(); self?.onChange?() }
        watcher.onCopy = { [weak self] types, text, count in self?.copied(types, text, count) }
        watcher.isPaused = defaults.bool(forKey: Pref.paused)
        watcher.start()
        listenForDouble()
    }

    /// Register both clipboard shortcuts from the saved bindings. A failure leaves that one nil
    /// (`hotKeyMissing` on the snapshot) and does not unregister the other.
    private func bindClipHotkeys() {
        let clip = HotkeyPrefs.binding(HotkeyPrefs.clip)
        hotKey = nil
        hotKey = HotKey(id: 1, keyCode: clip.keyCode, modifiers: clip.carbonMods) { [weak self] in
            self?.onShortcut?(); self?.bezel.trigger()
        }
        let translate = HotkeyPrefs.binding(HotkeyPrefs.translate)
        translateHotKey = nil
        if HotkeyPrefs.isOn(HotkeyPrefs.translate) { translateHotKey = HotKey(id: 2, keyCode: translate.keyCode, modifiers: translate.carbonMods) { [weak self] in
            self?.onShortcut?(); self?.translatePressed()
        } }
        let speak = HotkeyPrefs.binding(HotkeyPrefs.speak)
        speakHotKey = nil
        if HotkeyPrefs.isOn(HotkeyPrefs.speak) { speakHotKey = HotKey(id: 3, keyCode: speak.keyCode, modifiers: speak.carbonMods) { [weak self] in
            self?.speakPressed()
        } }
        bezel.setHold(modifiers: clip.nsMods, symbol: clip.symbol)
    }

    /// History as ⌘⇧V shows it, from elsewhere in the app (FlickSign). One that is open stays as it is.
    var historyShown: Bool { bezel.isVisible }
    func closeHistory() { bezel.cancel() }
    func openHistory() { onShortcut?(); if !bezel.isVisible { bezel.trigger() } }

    /// Install `next` for `id` (`clip`, `translate` or `speak`). If macOS rejects it, the previous chords are put back.
    func tryRebind(_ id: String, to next: HotkeyBinding) -> Bool {
        let ours = [HotkeyPrefs.clip, HotkeyPrefs.translate, HotkeyPrefs.speak]
        let previous = ours.map { ($0, HotkeyPrefs.binding($0)) }
        HotkeyPrefs.save(id, next)
        bindClipHotkeys()
        if !isBound(id) {
            for (other, binding) in previous { HotkeyPrefs.save(other, binding) }
            bindClipHotkeys()
            return false
        }
        onChange?()
        return true
    }

    private func isBound(_ id: String) -> Bool {
        !HotkeyPrefs.isOn(id) || (id == HotkeyPrefs.clip ? hotKey : id == HotkeyPrefs.translate ? translateHotKey : speakHotKey) != nil
    }
    /// A shortcut was switched on or off (HotkeyPrefs). False: macOS or another app has the chord.
    func rebindSwitched(_ id: String) -> Bool { bindClipHotkeys(); onChange?(); return isBound(id) }

    func stop() { store.clear() }

    // MARK: Clip tab of the popover

    /// Called whenever the history or a switch changes, so an open Clip tab can repaint.
    var onChange: (() -> Void)?
    /// A text was copied while the card is off (not while paused): the buddy may point at what it is. Called on the main thread.
    var onCopied: ((String) -> Void)?
    /// What the decoder calls this text, with the decoders switched off in Settings left out. nil: not a machine value.
    func decodedKind(_ text: String) -> String? { SelectionDecode.decode(text, disabled: decodeRulesOff)?.kind }
    /// Translates a text dropped on the buddy, in the translate panel, with the engines chosen there.
    func translateText(_ text: String) { Task { await translate(text) } }
    /// Shows the decoded text in the same panel as the translate hotkey.
    func openDecoded(_ text: String) {
        guard let d = SelectionDecode.decode(text, disabled: decodeRulesOff) else { return }
        translatePanel.showDecoded(source: text, d)
    }
    /// Called before a clip chosen in the popover is pasted: the popover must close and give focus back.
    var onPickFromPage: (() -> Void)?
    /// "Open in Dev Buddy" in the ⌃⇧T panel: which page tool fits the decoded value (ts, jwt, json, b64, url) and the value.
    var onOpenTool: ((String, String) -> Void)?

    /// What the Clip tab shows. The history crosses into the page only while it asks for it.
    func snapshot() -> [String: Any] {
        var clipboardDenied = false
        if #available(macOS 15.4, *) { clipboardDenied = NSPasteboard.general.accessBehavior == .alwaysDeny }
        return [
            "items": store.items.map { text -> [String: Any] in
                let kind = ClipKind.of(text)
                var row: [String: Any] = ["text": text, "kind": kind.label, "k": "\(kind)", "sub": ClipFormat.menuSubtitle(text, kind: kind)]
                if let mask = mask(text) { row["masked"] = mask.masked; row["secret"] = mask.what }
                return row
            },
            "capacity": store.capacity, "paused": watcher.isPaused,
            "autoPaste": autoPaste, "needsAccessibility": !Paster.hasPermission, "clearOnLock": clearOnLock,
            "hotKeyMissing": hotKey == nil, "translateHotKeyMissing": !isBound(HotkeyPrefs.translate),
            "clipboardDenied": clipboardDenied, "engine": engines[0].rawValue,
            "engines": engines.map(\.rawValue), "haikuKeyReady": KeyStore.present,
            "vaultKey": VaultKeyChoice.name(for: .haiku) ?? "",
            "vaultByEngine": [
                "haiku": VaultKeyChoice.name(for: .haiku) ?? "",
                "openrouter": VaultKeyChoice.name(for: .openrouter) ?? "",
            ],
            "vaultKeys": VaultStore.catalogSnapshot().sorted { a, b in
                let ak = a.kinds.contains(.apiKey), bk = b.kinds.contains(.apiKey)
                if ak != bk { return ak && !bk }
                return a.name < b.name
            }.map { ["name": $0.name, "kinds": $0.kinds.map(\.rawValue)] },
            "shortcut": HotkeyPrefs.binding(HotkeyPrefs.clip).label,
            "translateShortcut": HotkeyPrefs.isOn(HotkeyPrefs.translate) ? HotkeyPrefs.binding(HotkeyPrefs.translate).label : "",
            "copyButton": copyState(),
            "autoDecode": autoDecode,
            "decodeRules": SelectionDecode.optionalRules.map { ["id": $0.id, "name": $0.name(), "detail": $0.detail(), "on": !decodeRulesOff.contains($0.id)] },
            "sourceLang": sourceLang.rawValue,
            "targetLang": targetLang.rawValue,
            "langs": TranslateLang.allCases.map { ["id": $0.rawValue, "name": $0.name] },
        ]
    }

    /// Page → app. Clips are named by their text, not an index: the stack can shift meanwhile.
    func handle(_ body: [String: Any]) {
        if let text = body["pick"] as? String {
            onPickFromPage?()
            choose(text, masked: mask(text).map { PasteMask.masksFirst($0.place) } ?? false)
        } else if let text = body["copyMasked"] as? String, let mask = mask(text) {
            watcher.write(mask.masked)
            TypingPrefs.log("paste.secret", ["place": "copy", "masked": true])
        } else if let text = body["copy"] as? String {
            store.push(text); watcher.write(text)
        } else if let text = body["remove"] as? String, let i = store.items.firstIndex(of: text) {
            store.remove(at: i)
        } else if body["clear"] != nil { store.clear(); forgetOldMasks() }
        else if body["pause"] != nil { togglePause() }
        else if body["autoPaste"] != nil { toggleAutoPaste() }
        else if body["clearOnLock"] != nil { toggleClearOnLock() }
        else if body["autoDecode"] != nil { autoDecode.toggle() }
        else if let id = body["decodeRule"] as? String, SelectionDecode.optionalRules.contains(where: { $0.id == id }) {
            if decodeRulesOff.contains(id) { decodeRulesOff.remove(id) } else { decodeRulesOff.insert(id) }
        }
        else if let on = body["copyButton"] as? Bool { copyMemory.on = on; listenForDouble(); if !on { badge.hide() } }
        else if let on = body["copyLookup"] as? Bool { lookUp = on }
        else if let on = body["copyQuad9"] as? Bool { quad9 = on }
        else if let app = body["copyApp"] as? String, app.count < 200, let on = body["on"] as? Bool { copyMemory.set(app, on: on) }
        else if let id = body["copyLang"] as? String, let lang = TranslateLang(rawValue: id), Self.copyLangOrder.contains(lang), let on = body["on"] as? Bool {
            copyLangs = copyLangs.filter { $0 != lang } + (on ? [lang] : [])
        }
        else if let text = body["tryCopy"] as? String, text.count < 500 {
            tried = (text, ProcessInfo.processInfo.systemUptime)
            if !copyMemory.on || tried!.at - twiceAt < 1 { showTried() }
        }   // the start page's sentence, copied on that page
        else if body["grant"] != nil { grantAccessibility() }
        else if let e = body["engine"] as? String, let picked = TranslateEngine(rawValue: e) {
            toggle(picked)
        } else if let name = body["vaultKey"] as? String {
            let target = TranslateEngine(rawValue: body["for"] as? String ?? "") ?? .haiku
            let provider = target == .haiku ? "claude" : "openrouter"
            if name.isEmpty {
                VaultKeyChoice.save(nil, for: target)
            } else {
                AiVaultPush.remember(provider: provider, name: name)
                AiVaultPush.push(provider: provider, name: name) { _ in }
            }
            tabCache = tabCache.filter { $0.key != target }
            refreshOpenTranslation()
        } else if let code = body["sourceLang"] as? String, let lang = TranslateLang(rawValue: code) {
            sourceLang = lang
            tabCache.removeAll()
            refreshOpenTranslation()
        } else if let code = body["targetLang"] as? String, let lang = TranslateLang(rawValue: code), lang != .auto {
            targetLang = lang
            tabCache.removeAll()
            refreshOpenTranslation()
        }
        else if body["enterKey"] != nil { enterAPIKey() }
        else if body["deleteKey"] != nil { deleteAPIKey() }
        if body["remove"] != nil { forgetOldMasks() }
        onChange?()
    }

    // MARK: Choosing a clip

    /// Chooses by content, not index: the stack can shift while the menu/bezel is open.
    /// With `masked`, the clipboard gets the masked text, so a later ⌘V pastes that too: the real one never comes back by surprise.
    /// The stack keeps the real one.
    private func choose(_ text: String, masked: Bool) {
        store.push(text)
        let mask = mask(text)
        watcher.write(masked ? mask?.masked ?? text : text)
        if let mask {
            TypingPrefs.log("paste.secret", ["place": mask.place.rawValue, "masked": masked])
            if masked { MaskNotice.shared.show(mask, pasted: canAutoPaste) { [weak self] in self?.watcher.write(text) } }
        }
        onDid?(.clip)
        guard autoPaste else { return }
        guard Paster.hasPermission else { return PermissionCard.shared.couldNotPaste() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { Paster.sendCommandV() }
    }

    /// The masked side of a clip, for the app being pasted into; nil when it holds no secret or masking is off.
    private func mask(_ text: String) -> ClipMask? {
        guard TypingPrefs.mask else { return nil }
        let found = secrets.findings(text)
        guard !found.isEmpty else { return nil }
        let (place, name) = pasteTarget()
        return ClipMask(masked: SecretScan.masked(text, found), kinds: found.map(\.kind), count: found.count, place: place, appName: name)
    }

    /// Where a paste would go now: our own chat or terminal while one has the keyboard, else the app in front, or the one before us.
    func pasteTarget() -> (PasteMask.Place, String) {
        switch NSApp.keyWindow {
        case is ChatPanel: return (.chat, "Dev Buddy")
        case is TermWindow: return (.terminal, "")
        default:
            let front = NSWorkspace.shared.frontmostApplication
            let app = front?.processIdentifier == getpid() ? lastFront : front
            return (PasteMask.place(app?.bundleIdentifier ?? ""), app?.localizedName ?? "")
        }
    }

    @objc private func cameToFront(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.processIdentifier != getpid() else { return }
        lastFront = app
    }
    private func forgetOldMasks() { secrets.keep(only: store.items) }

    /// `use` with the newest text in the history, for the card's second button; nil when nothing was copied yet.
    private func lastCopied(_ use: @escaping (String) -> Void) -> (() -> Void)? {
        store.items.first.map { text in { use(text) } }
    }

    /// The person used one of the shortcuts for real; the start page ticks it off.
    var onShortcut: (() -> Void)?
    enum Did: String { case clip, translate, speak }
    var onDid: ((Did) -> Void)?

    // MARK: Read aloud (⌃⇧S)

    /// Reads the selected text aloud; pressed while it reads, it stops. Vietnamese uses the voice kit when it is
    /// downloaded (Settings › Voice), anything else the macOS voice. The text goes nowhere but this Mac.
    private func speakPressed() {
        if NowSpeaker.shared.owner == "selection" { NowSpeaker.shared.stop(); return }
        guard Paster.hasPermission else {
            return PermissionCard.shared.need(.speak, instead: lastCopied { NowSpeaker.shared.speak($0, owner: "selection") }) { _ in }
        }
        Task {
            let source: String
            do { source = try await grabber.grab() } catch {
                translatePanel.showError((error as? TranslateError)?.message ?? "\(error)")
                return
            }
            onDid?(.speak)
            UsageLog.shared.log("hotkey.speak", ["len": UsageText.lengthBucket(source)])
            NowSpeaker.shared.speak(source, owner: "selection")
        }
    }

    // MARK: Translate (⌃⇧T T)

    private func translatePressed() {
        let now = Date()
        if let last = lastTranslatePress, now.timeIntervalSince(last) < translateDoublePress {
            lastTranslatePress = nil
            Task { await translateSelection() }
        } else {
            lastTranslatePress = now
            // Usage log: a press that is still alone when the window closes never became a double tap.
            DispatchQueue.main.asyncAfter(deadline: .now() + translateDoublePress) { [weak self] in
                guard let self, self.lastTranslatePress == now else { return }
                UsageLog.shared.log("hotkey.translate", ["press": "single"])
            }
        }
    }

    private func translateSelection() async {
        guard !isTranslating else { return }
        guard Paster.hasPermission else {
            UsageLog.shared.log("hotkey.translate", ["press": "double", "result": "permission"])
            return PermissionCard.shared.need(.translate, instead: lastCopied { [weak self] text in
                self?.onDid?(.translate)
                Task { await self?.translate(text) }
            }) { _ in }
        }
        isTranslating = true
        defer { isTranslating = false }
        let started = UsageClock.now()
        func logPress(_ result: String) {
            UsageLog.shared.log("hotkey.translate", ["press": "double", "result": result, "grabMs": UsageClock.ms(since: started),
                                                     "app": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""])
        }
        let source: String
        do { source = try await grabber.grab() } catch {
            logPress("error")
            translatePanel.showError((error as? TranslateError)?.message ?? "\(error)")
            return
        }
        if let decoded = SelectionDecode.decode(source, disabled: decodeRulesOff) {   // a timestamp or a token: decode it, nothing to translate
            logPress("decode")
            translatePanel.showDecoded(source: source, decoded)
            return
        }
        logPress("translate")
        onDid?(.translate)
        await translate(source)
    }

    // MARK: Decode on selection (no hotkey)

    private func applyAutoDecode() {
        if autoDecode { selectionWatcher.start() } else { selectionWatcher.stop(); badge.hide() }
    }

    /// A selection that is not a machine value does nothing. One that decodes shows the badge; when the decoded
    /// value (or the selection) also reads as prose in another language, the badge offers Translate beside Decode.
    /// It translates only when that is pressed (cloud models then get the text), never reaches the clip history,
    /// and otherwise sends nothing over the network. Logs a `selection` event: kind and size, never the text.
    private func selectionChanged(_ text: String) {
        guard text != badge.shownText, !badge.isEditing else { return }
        let decoded = SelectionDecode.decode(text, disabled: decodeRulesOff)
        let offer = decoded.flatMap { TranslateOffer.text(source: text, decoded: $0.copy, target: targetLang.rawValue) }
        UsageLog.shared.log("selection", [
            "app": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "",
            "len": UsageText.lengthBucket(text), "decoded": decoded != nil, "kind": decoded?.kind ?? "",
            "translatable": offer != nil || (decoded == nil && TranslateOffer.translatable(text, target: targetLang.rawValue)),
            "autoOpen": decoded?.autoOpen ?? false, "via": selectionWatcher.lastVia,
        ])
        guard let decoded else { warnCommand(text, selected: true); return }
        if decoded.autoOpen {   // JSON or an object: nothing to think about, show it formatted at once
            translatePanel.showDecoded(source: text, decoded, takeKeys: false)
            return
        }
        let onTranslate: (() -> Void)? = offer.map { prose in { [weak self] in Task { await self?.translate(prose) } } }
        badge.show(text: text, label: decoded.kind, selectedAt: selectionWatcher.selectedAt, onTranslate: onTranslate) { [weak self] in
            self?.translatePanel.showDecoded(source: text, decoded)
        }
    }

    /// A dangerous shell command, selected or just copied: the badge says so before it is pasted into a terminal.
    /// Checked on this Mac only (CommandRisk); the command is not logged.
    @discardableResult
    private func warnCommand(_ text: String, selected: Bool) -> Bool {
        guard !StepBack.on, let d = CommandCheck.warning(text) else { return false }
        guard text != badge.shownText else { return true }
        badge.show(text: text, label: d.kind, selectedAt: selected ? selectionWatcher.selectedAt : nil) { [weak self] in
            self?.translatePanel.showDecoded(source: text, d)
        }
        return true
    }

    // MARK: After ⌘C pressed twice (Clip/CopyOffer.swift, CopyKeys.swift)

    private let copyMemory = CopyMemory(defaults: .standard)
    private let copyKeys = CopyKeys()
    private var copySeen = 0, copyWait = 0
    /// Set by the app: whether copied files have somewhere to go, and what sends them.
    var canSend: () -> Bool = { false }
    var onSend: (([URL]) -> Void)?

    /// What was copied last, kept in memory only.
    private struct LastCopy {
        var types: [String], text: String?, app: String, ours: Bool
        /// A hash of all of it.
        var key: Int
        /// Its places in the pasteboard's count: the second press writes the same again, and some apps write twice for one.
        var counts: Set<Int>
        /// When it was last seen, on the clock of CopyKeys.
        var at: Double
    }
    private var lastCopy: LastCopy?
    /// Whether nothing else was copied since `count`. The same thing written again is not something else.
    private func still(_ count: Int) -> Bool {
        watcher.isStill(count) || lastCopy.map { $0.counts.contains(count) && $0.counts.contains(watcher.count) } ?? false
    }

    /// ⌘C in another Mac's window is that Mac's (Tools/StepBack.swift).
    func steppedBack() { listenForDouble() }
    private func listenForDouble() {
        copyKeys.onDouble = { [weak self] first in self?.copiedTwice(since: first) }
        copyMemory.on && !StepBack.on ? copyKeys.start() : copyKeys.stop()
    }

    /// Something was copied. By itself that shows nothing; the card waits for the second press.
    private func copied(_ types: [String], _ text: String?, _ count: Int) {
        let front = NSWorkspace.shared.frontmostApplication, app = front?.bundleIdentifier ?? "", now = ProcessInfo.processInfo.systemUptime
        var key = Hasher(); key.combine(text)
        if types.contains("public.file-url") { key.combine(watcher.files()) }
        let hash = key.finalize()
        if let last = lastCopy, last.key == hash, last.counts.contains(watcher.before) {
            lastCopy?.counts.insert(count); lastCopy?.at = now
            if now - last.at < CopyRules.sameAgain { return }
        } else {
            copySeen += 1
            lastCopy = LastCopy(types: types, text: text, app: app, ours: isOurs(front), key: hash, counts: [count], at: now)
            if badge.note != nil, !badge.isEditing { badge.hide() }   // it is about something that ⌘V no longer pastes
        }
        guard !copyMemory.on || copyMemory.offApps.contains(app) else { return }
        // Without the card: the warning before a dangerous command, and the buddy, a moment later in case the app writes once more.
        func since(_ state: CGEventSourceStateID) -> Double {
            [CGEventType.keyDown, .leftMouseUp, .rightMouseUp].map { CGEventSource.secondsSinceLastEventType(state, eventType: $0) }.min() ?? 0
        }
        let mine = copySeen, elsewhere = CopyRules.shownElsewhere(app: app, session: since(.combinedSessionState), hands: since(.hidSystemState))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, mine == self.copySeen, self.still(count), !self.badge.isEditing, let text else { return }
            if !types.contains("public.file-url"), self.warnCommand(text, selected: false) { return }
            if !elsewhere { self.onCopied?(text) }
        }
    }

    /// ⌘C was pressed twice, the first time at `first`. The app in front may still be writing: waits until something copied since
    /// then has lain there for a moment. Nothing copied (nothing was selected), nothing shown.
    func copiedTwice(since first: Double) {
        guard copyMemory.on else { return }
        twiceAt = ProcessInfo.processInfo.systemUptime
        if let tried, tried.at >= first { return showTried() }
        copyWait += 1
        settle(first, copyWait)
    }
    /// The start page's sentence, copied there. Dev Buddy's own copies show no card, so the page says it; before the second press or after it.
    private var tried: (text: String, at: Double)?, twiceAt = -10.0
    private func showTried() {
        guard let text = tried?.text else { return }
        tried = nil; copyWait += 1
        guard badge.note == nil || badge.shownText != text else { return }
        copySeen += 1
        showCopy(.translate, text, [], Self.copyNote(text, decoded: nil, [], target: targetLang.rawValue), nil, CopyFact(count: watcher.count), app: "")
    }
    private func settle(_ first: Double, _ turn: Int) {
        guard turn == copyWait else { return }
        watcher.poll()
        let now = ProcessInfo.processInfo.systemUptime
        if let c = lastCopy, c.at >= first - 0.05, now - c.at >= 0.1, c.counts.contains(watcher.count) { return look(c) }
        guard now - first < CopyDouble.window + 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in self?.settle(first, turn) }
    }

    /// Copied by Dev Buddy itself: it is in front, has the keyboard, or one of its windows was just clicked (a Copy button there).
    /// The pointer resting on the buddy or on the menu bar icon says nothing.
    private func isOurs(_ front: NSRunningApplication?) -> Bool {
        if front?.processIdentifier == getpid() || NSApp.isActive || NSApp.keyWindow != nil { return true }
        guard CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseUp) < 1.2 else { return false }
        let mouse = NSEvent.mouseLocation
        return NSApp.windows.contains { !badge.isIts($0) && $0.isVisible && !$0.ignoresMouseEvents && $0.alphaValue > 0 && NSMouseInRect(mouse, $0.frame, false) }
    }

    /// What the card says: the warning, or what was copied.
    private func look(_ c: LastCopy) {
        guard !copyMemory.offApps.contains(c.app), !badge.isEditing else { return }   // it asks when it is saved
        let files = c.types.contains("public.file-url") ? watcher.files() : [], text = c.text
        if let text, badge.note != nil, text == badge.shownText { return }   // said already
        if let text, files.isEmpty, warnCommand(text, selected: false) { return }
        guard !CopyRules.viewers.contains(c.app.lowercased()), CopyRules.mayOffer(types: c.types, app: c.app, ours: c.ours) else { return }
        let decoded = files.isEmpty ? text.flatMap { $0.utf8.count <= CopyRules.maxBytes ? SelectionDecode.decode($0, disabled: decodeRulesOff) : nil } : nil
        let picture = text == nil && files.isEmpty && c.types.contains { ["public.tiff", "public.png"].contains($0) } ? watcher.pictureSize() : nil
        present(text, files, picture, decoded, CopyFact(count: watcher.count, rich: PasteboardWatcher.isRich(c.types)), app: c.app)
    }

    /// What the card has to know about the copy besides the text.
    private struct CopyFact {
        /// Its place in the pasteboard's count: another number there means that something else was copied since.
        var count: Int
        var rich = false
        /// Too long to be edited on a card.
        var long = false
        /// It holds a secret, or did before it was corrected: the field opens hidden.
        var secret = false
        /// Blanks around a secret, in words.
        var blanks: String?
        /// It was corrected on the card.
        var edited = false
        var lostStyle = false
    }

    private func present(_ text: String?, _ files: [URL], _ picture: (Int, Int)?, _ decoded: Decoded?, _ fact: CopyFact, app: String) {
        // Looking for secrets in a long text takes a tenth of a second: not on the main thread.
        let mine = copySeen, sendable = canSend(), target = targetLang.rawValue
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var kind = CopyRules.offer(text: text, files: files.count, canSend: sendable, decoded: decoded, target: target) ?? .plain
            let found = files.isEmpty ? text.map { CopySecret.suspects($0, known: fact.secret) } ?? [] : []
            if fact.secret, kind != .mask, kind != .decode { kind = .plain }   // nothing of it is read out in a translation
            let note = !files.isEmpty ? BadgeNote(what: .files(files), head: files.prefix(3).map(\.lastPathComponent).joined(separator: ", ") + (files.count > 3 ? " +\(files.count - 3)" : ""))
                : text.map { Self.copyNote($0, decoded: decoded?.kind, found, target: target) }
                ?? BadgeNote(what: .picture, head: picture.map { "\($0.0) × \($0.1)" } ?? "")
            var fact = fact
            fact.long = (text?.utf8.count ?? 0) > CopyRules.maxBytes
            fact.secret = !found.isEmpty
            // Also in the reader's language or percent-encoded: a link is a link. Beside a secret nothing changes.
            if found.isEmpty, files.isEmpty, let text, NetCopy.read(text) != nil { kind = .net }
            fact.blanks = text.flatMap { CopySecret.blanks($0, found) }
            DispatchQueue.main.async { [fact, kind] in MainActor.assumeIsolated {
                guard let self, mine == self.copySeen, !note.head.isEmpty else { return }   // something newer was copied meanwhile
                self.showCopy(kind, text ?? "", files, note, decoded, fact, app: app)
            } }
        }
    }

    /// A copied text as the card shows it: what it is, then its beginning and its end; of a secret only the ends, and each on a line
    /// of its own when there is more around it.
    nonisolated static func copyNote(_ text: String, decoded: String?, _ found: [CopySecret.Suspect], target: String) -> BadgeNote {
        let what = CopyWhat.text(text, decoded: decoded, found: found, target: target) { code in
            TranslateLang.allCases.first { $0 != .auto && code.hasPrefix($0.rawValue) }?.name
        }
        var note = BadgeNote(what: what, head: "")
        if let first = found.first, found.count == 1, CopySecret.isAlone(first, in: text) {
            note.head = first.ends
            if first.cut { note.warn = L("Its end is missing", "Thiếu đoạn cuối") }
            return note
        }
        let flat = CopySecret.shown(text, found, limit: .max), link = CopyWhat.link(flat)
        note.head = link.strong.isEmpty ? CopyWhat.short(flat) : link.text
        note.strong = link.strong
        if !found.isEmpty, decoded != "JWT" {
            let some = found.prefix(found.count > 4 ? 3 : 4).map { Decoded.Row(label: $0.title, value: $0.form) }
            note.result = .rows(some + (found.count > 4 ? [Decoded.Row(label: L("+\(found.count - 3) more", "+\(found.count - 3) nữa"), value: "")] : []))
        }
        return note
    }

    private func showCopy(_ wanted: CopyKind, _ text: String, _ files: [URL], _ note: BadgeNote, _ decoded: Decoded?, _ fact: CopyFact, app: String) {
        guard !badge.isEditing else { return }
        // Said already by the panel that opened on it.
        if !text.isEmpty, let madePanel, madePanel.isShowing, madePanel.currentSource == text { return }
        let kind = wanted == .reverse && copyLangs.isEmpty ? .plain : wanted

        cardCount = fact.count; cardOriginal = nil
        let bare = note
        var note = note, parts: [BadgePart] = [], net: NetShown?, netAsk: NetAsk?
        if fact.edited { note.done = L("Changed: ⌘V pastes this", "Đã sửa: ⌘V dán bản này") + (fact.lostStyle ? L(", without formatting", ", không còn định dạng") : "") }
        if !text.isEmpty, files.isEmpty, !fact.long { note.edit = { [weak self] in
            guard let self else { return }
            var fact = fact
            fact.count = self.cardCount   // the original may have been put back since
            self.editCopy(kind, text, bare, decoded, fact, app: app)
        } }
        let press = Self.copyPart(kind) { [weak self] in
            switch kind {
            case .translate: self?.onDid?(.translate); self?.translateText(text)
            case .decode: self?.openDecoded(text)
            case .send: self?.onSend?(files)
            case .mask: self?.maskCopied(text, bare, fact.count)
            case .reverse, .net: break   // buttons of their own, below
            case .plain: break
            }
        }
        let from = TranslateLang.resolve(text, preference: sourceLang), to = targetLang
        // By itself only on this Mac. A cloud model gets a text when somebody presses, never because it was copied.
        let here = kind == .translate && from != to && engines.contains(.apple) && text.count <= Self.translateAtOnce
        switch kind {
        case .plain: break
        case .send, .mask: parts = [press]
        case .reverse: parts = languageParts(text, note)
        case .translate:
            if here { note.result = .loading(L("Translating…", "Đang dịch…")) } else { parts = [press] }
        case .decode:
            if let decoded {
                note.result = .rows(decoded.rows.map { .init(label: $0.label, value: CopySecret.shown($0.value)) })
                parts = [Self.expand { [weak self] in self?.openDecoded(text) }]
                note = withCopies(note, decoded.copy, of: text, parts)
            } else { parts = [press] }
        case .net:
            guard let copy = NetCopy.read(text) else { break }
            net = NetShown(text: text, note: note, copy: copy, decoded: decoded?.copy)
            net?.quad9 = quad9
            net?.facts = copy.ask.flatMap(netLookup.remembered)
            if let ask = copy.ask, net?.facts == nil, lookUp, netLookup.mayByItself(saving: ProcessInfo.processInfo.isLowPowerModeEnabled) { net?.waiting = true; netAsk = ask }
            if let net { (parts, note) = netCard(net) }
        }
        if let blanks = fact.blanks {
            note.warn = blanks
            parts.append(BadgePart(icon: BadgePart.symbol("scissors"), title: L("Remove it", "Bỏ đi"), about: L("Put it on the clipboard without the blanks around it", "Đưa vào clipboard mà không có khoảng trắng thừa"), outcome: "used", stays: true) { [weak self] in
                guard let self else { return }
                guard self.still(fact.count) else { return self.tooLate(note) }
                UsageLog.shared.log("copy.edit", ["app": app, "outcome": "trimmed"])
                self.replace(text, with: text.trimmingCharacters(in: .whitespacesAndNewlines), fact, app: app)
            })
        }
        badge.show(parts, note: note, about: text, stay: parts.isEmpty && !fact.secret || kind == .decode || (kind == .net && parts.isEmpty) ? note.stay : max(SelectionBadge.pressLifetime, note.result == .none ? 0 : note.stay),
                   menu: { [weak self] in app.isEmpty ? nil : self?.copyMenu(app) }) { outcome, ms in
            UsageLog.shared.log("copy.outcome", ["kind": kind.rawValue, "app": app, "outcome": outcome, "ms": ms])
        }
        UsageLog.shared.log("copy.shown", ["kind": kind.rawValue, "app": app])
        if here { translateInCard(text, note, from: from, to: to) }
        if let net, let netAsk { look(up: netAsk, net) }
    }

    // MARK: What an address or a link is (Clip/NetInfo.swift, NetLookup.swift)

    /// Made-up answers in Tests/Copy/try.
    lazy var netLookup: NetLookup = {
        let look = NetLookup()
        look.quad9 = { [weak self] in self?.quad9 ?? false }
        return look
    }()
    var netPage: @Sendable (String) async -> NetPage = { await NetPageCheck.open($0) }
    /// The card as it is now: the page and the lookup can be on their way together, and each adds to what the other brought.
    private var netNow: NetShown?
    /// Look up as soon as the card shows: the second ⌘C asked for it. Off: only on a press, since every lookup tells the DNS and a
    /// registry what somebody works with.
    private var lookUp: Bool {
        get { defaults.object(forKey: "copy.lookup") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "copy.lookup") }
    }
    /// Off until switched on (NetLookup.quad9).
    private var quad9: Bool {
        get { defaults.bool(forKey: "copy.quad9") }
        set { defaults.set(newValue, forKey: "copy.quad9"); netLookup.forget() }
    }
    struct NetShown {
        var text: String, note: BadgeNote, copy: NetCopy
        /// The link in readable letters, when it was percent-encoded.
        var decoded: String?
        var facts: NetFacts?, waiting = false, all = false, quad9 = false
        /// The page, once somebody pressed for it (NetPage.swift).
        var page: NetPage?, opening = false
        var side: BadgeNote.Side?, value: String?
    }

    private func look(up ask: NetAsk, _ shown: NetShown) {
        cardTurn += 1
        netChange(shown) { $0.waiting = true }
        let mine = copySeen, turn = cardTurn
        Task { [weak self] in
            guard let facts = await self?.netLookup.look(ask), let self else { return }
            self.netCame(shown, mine, turn) { $0.waiting = false; $0.facts = facts }
        }
    }
    private func open(_ site: NetSite, _ shown: NetShown) {
        netChange(shown) { $0.opening = true; $0.page = nil }
        let mine = copySeen, turn = cardTurn, page = netPage
        Task { [weak self] in
            let found = await page(site.host)
            self?.netCame(shown, mine, turn) { $0.opening = false; $0.page = found }
        }
    }
    /// An answer, if its card is still there.
    private func netCame(_ shown: NetShown, _ mine: Int, _ turn: Int, _ change: (inout NetShown) -> Void) {
        guard mine == copySeen, turn == cardTurn, badge.note != nil, badge.shownText == shown.text else { return }
        netChange(shown, change)
    }
    private func netChange(_ shown: NetShown, _ change: (inout NetShown) -> Void) {
        var now = netNow?.text == shown.text ? netNow! : shown
        // A value may have been copied meanwhile.
        now.side = badge.note?.copies?.taken; now.value = badge.note?.copies?.takenValue
        change(&now)
        netUpdate(now)
    }
    private func netUpdate(_ shown: NetShown) {
        let (parts, note) = netCard(shown)
        badge.update(parts, note: note)
    }
    private func netCard(_ shown: NetShown) -> ([BadgePart], BadgeNote) {
        netNow = shown
        var (parts, note) = Self.netCard(shown) { [weak self] press in
            guard let self else { return }
            switch press {
            case .ask(let ask): self.look(up: ask, shown)
            case .page(let site): self.open(site, shown)
            case .more: self.netChange(shown) { $0.all = true }
            case .open: self.badge.hide(); self.openDecoded(shown.text)
            }
        }
        let away = !still(cardCount)
        if away { note.done = nil }
        note.copies = .init(taken: shown.side, resultIsOn: away, takenValue: shown.value, takeValue: { [weak self] value in
            guard let self else { return }
            self.takeResult(value)
            self.netTaken(shown) { $0.side = nil; $0.value = value }
        }) { [weak self] _ in
            guard let self else { return }
            self.takeOriginal(shown.text)
            self.netTaken(shown) { $0.side = .original; $0.value = nil }
        }
        return (parts, note)
    }
    private func netTaken(_ shown: NetShown, _ change: (inout NetShown) -> Void) {
        netChange(shown, change)
    }

    enum NetPress { case ask(NetAsk), page(NetSite), more, open }
    /// The card for it, without anything that needs the clipboard (also for the pictures).
    static func netCard(_ s: NetShown, now: Date = Date(), press: @escaping (NetPress) -> Void) -> ([BadgePart], BadgeNote) {
        let card = NetCard.make(s.copy, s.facts, waiting: s.waiting, now: now)
        var note = s.note, parts: [BadgePart] = []
        note.facts = true
        note.steady = s.copy.ask != nil
        note.result = .rows(card.rows + (s.all ? card.more : []) + (s.decoded.map { [.init(label: L("Decoded", "Đã giải mã"), value: $0)] } ?? []))
        note.busy = s.waiting
        note.verdict = NetVerdict.of(s.copy, s.facts, page: s.page, now: now)
        if case .site(let site) = s.copy, site.place == .open || site.place == .rented, site.open == nil {
            if s.opening { note.below = .loading(L("Opening the home page…", "Đang mở trang chủ…")) }
            else if let page = s.page { note.below = .rows(page.rows(site, now: now)) }
            // Not for a site that is reported: it would learn who is looking.
            else if note.verdict?.level != .danger {
                parts.append(BadgePart(icon: BadgePart.symbol("globe"), title: L("Check the page", "Kiểm tra trang"),
                                       about: L("Open the home page of \(site.shown) once: its title, whether it runs, its certificate. The site sees your IP address", "Mở trang chủ của \(site.shown) một lần để xem tiêu đề, tình trạng và chứng chỉ. Trang đó sẽ thấy địa chỉ IP của bạn"),
                                       outcome: "used", stays: true) { press(.page(site)) })
                note.aside = L("Checking opens its home page, which then sees your IP", "Kiểm tra sẽ mở trang chủ, trang đó thấy IP của bạn")
            }
        }
        if !s.all, !card.more.isEmpty || s.waiting {
            parts.append(BadgePart(icon: BadgePart.symbol("chevron.down"), title: L("More", "Xem thêm"), about: L("Show the rest", "Hiện phần còn lại"), outcome: "used", stays: true) { press(.more) })
        }
        if let ask = s.copy.ask, !s.waiting, s.facts == nil || card.again {
            let of = switch ask { case .address(let a): a; case .domain(let d): NetNames.shown(d) }
            parts.append(BadgePart(icon: BadgePart.symbol(s.facts == nil ? CopyKind.net.symbol : "arrow.clockwise"), title: s.facts == nil ? CopyKind.net.title : L("Try again", "Thử lại"),
                                   about: s.quad9 ? L("Ask the DNS, the registry and Quad9 about \(of), and nothing else", "Hỏi DNS, sổ đăng ký và Quad9 về \(of), không gửi gì khác")
                                       : L("Ask the DNS and the registry about \(of), and nothing else", "Hỏi DNS và sổ đăng ký về \(of), không gửi gì khác"), outcome: "used", stays: true) { press(.ask(ask)) })
        }
        if s.decoded != nil {
            parts.append(BadgePart(icon: BadgePart.symbol(CopyKind.decode.symbol), title: CopyKind.decode.title, about: CopyKind.decode.about, outcome: "used", stays: true) { press(.open) })
        }
        return (parts, note)
    }

    /// A result takes the clipboard; the original is kept to come back with its fonts and links.
    private func takeResult(_ value: String) {
        if still(cardCount) { cardOriginal = watcher.snapshot() }
        store.push(value); watcher.write(value)
    }
    private func takeOriginal(_ text: String) {
        if !still(cardCount) {
            if let kept = cardOriginal { watcher.restore(kept) } else { watcher.write(text) }
            cardCount = watcher.count
        }
        store.push(text)
    }

    /// Puts a corrected text on the clipboard and shows it. The original stays right under it in the history, to go back to.
    private func replace(_ text: String, with new: String, _ fact: CopyFact, app: String) {
        store.push(text); store.push(new)
        watcher.write(new)   // not seen as a copy
        copySeen += 1
        onChange?()
        let decoded = new.utf8.count <= CopyRules.maxBytes ? SelectionDecode.decode(new, disabled: decodeRulesOff) : nil
        present(new, [], nil, decoded, CopyFact(count: watcher.count, secret: fact.secret, edited: true, lostStyle: fact.rich || (fact.edited && fact.lostStyle)), app: app)
    }

    /// Pressed on a card whose copy is gone from the clipboard (a private one took its place, which shows no card): nothing is written.
    private func tooLate(_ note: BadgeNote) {
        var note = note
        note.done = nil; note.edit = nil
        note.warn = L("Something else was copied meanwhile", "Vừa có thứ khác được chép")
        badge.show([], note: note, about: "", stay: SelectionBadge.pressLifetime, keepPlace: true) { _, _ in }
    }

    /// Corrects the copied text on the card, before it is pasted. The clipboard changes only when it is saved.
    private func editCopy(_ kind: CopyKind, _ text: String, _ note: BadgeNote, _ decoded: Decoded?, _ fact: CopyFact, app: String) {
        cardTurn += 1   // a translation on its way has no card to come to
        var count = fact.count, before: PasteboardWatcher.Snapshot?
        func log(_ how: String) { UsageLog.shared.log("copy.edit", ["app": app, "outcome": how]) }

        func cancel(_ how: String) {
            log(how)
            // ⌘X and ⌘C in the field used the clipboard: what was on it comes back.
            if let before, still(count) { watcher.restore(before); count = watcher.count }
            badge.endEdit("dismissed")
            guard still(count) else { return }
            var fact = fact
            fact.count = count
            showCopy(kind, text, [], note, decoded, fact, app: app)
        }
        func save(_ new: String, over: Bool = false) {
            if new.utf16.elementsEqual(text.utf16) { return cancel("same") }   // nothing is written: its formatting stays
            guard new.contains(where: { !$0.isWhitespace }) else { return badge.tell(L("Nothing to paste yet", "Chưa có chữ để dán"), buttons()) }
            guard over || still(count) else {
                return badge.tell(L("Something else was copied meanwhile", "Vừa có thứ khác được chép"), [
                    BadgePart(title: L("Use my text", "Dùng bản sửa"), look: .accent, about: L("Put the corrected text on the clipboard instead", "Đưa bản sửa vào clipboard thay cho thứ mới"), outcome: "used", stays: true) { [weak self] in
                        if let new = self?.badge.edited { save(new, over: true) }
                    },
                    BadgePart(title: L("Keep the new copy", "Giữ thứ mới"), about: L("Leave the clipboard as it is and close", "Để nguyên clipboard và đóng"), outcome: "dismissed", stays: true) { cancel("newer") },
                ])
            }
            log("saved")
            badge.endEdit("used")
            replace(text, with: new, fact, app: app)
        }
        func buttons() -> [BadgePart] {
            [BadgePart(icon: BadgePart.symbol("return"), title: L("Save", "Lưu"), look: .accent, about: L("Save: ⌘V pastes it", "Lưu: ⌘V dán bản này"), outcome: "used", stays: true) { [weak self] in
                if let new = self?.badge.edited { save(new) }
             },
             BadgePart(title: L("Cancel", "Huỷ"), about: L("Leave the clipboard as it was", "Để clipboard như cũ"), outcome: "dismissed", stays: true) { cancel("cancelled") }] + (fact.secret ? [eye()] : [])
        }
        func eye() -> BadgePart {
            let shut = badge.isHidden ?? true
            return BadgePart(icon: BadgePart.symbol(shut ? "eye" : "eye.slash"), title: shut ? L("Show", "Hiện") : L("Hide", "Ẩn"),
                             about: shut ? L("Show it to edit it", "Hiện ra để sửa") : L("Hide it again", "Che lại"), outcome: "used", stays: true) { [weak self] in
                self?.badge.hideText(!shut)
                self?.badge.tell(hint(), buttons(), quiet: true)
            }
        }
        func hint() -> String? {
            let lines = [fact.secret && badge.isHidden ?? true ? L("Hidden: press Show to edit it", "Đang che: bấm Hiện để sửa") : nil,
                         fact.rich ? L("Saving drops the formatting", "Lưu sẽ bỏ định dạng") : nil].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        badge.edit(text, hidden: fact.secret, hint: hint(), buttons(), usesClipboard: { [weak self] act in
            guard let self else { return act() }
            let mine = self.still(count)
            if mine, before == nil { before = self.watcher.snapshot() }
            act()
            if mine { count = self.watcher.count; self.watcher.resync() }
        }, save: { save($0) }, cancel: { cancel("cancelled") })
    }

    /// Apple's translation, on this Mac, under what was copied. `others`: the languages stay there to press.
    private func translateInCard(_ text: String, _ note: BadgeNote, from: TranslateLang, to: TranslateLang, others: Bool = false) {
        cardTurn += 1
        let mine = copySeen, turn = cardTurn
        var note = note
        note.result = .loading(L("Translating…", "Đang dịch…"))
        var languages = others ? languageParts(text, note, current: to) : []
        if badge.note?.result != note.result || others { badge.update(languages, note: note) }
        Task { [weak self] in
            guard let self else { return }
            let result = try? await self.appleTranslator.translate(text, from: from, to: to)
            guard mine == self.copySeen, turn == self.cardTurn, self.badge.note != nil, self.badge.shownText == text else { return }
            let open = { [weak self] in _ = self?.translateText(text) }
            if let result {
                self.tabCache[.apple] = (text, from.rawValue + ">" + to.rawValue, result, [])
                self.onDid?(.translate)
                note.result = .text(result)
                var actions = [self.listen(others ? result : text, others ? to : from), Self.expand(open)]
                for i in actions.indices { actions[i].line = 9 }   // under the languages
                let all = languages + actions
                self.badge.update(all, note: self.withCopies(note, result, of: text, all))
            } else {   // the language is not on this Mac yet: the panel says how to get it, once asked
                note.result = .none
                var more = others ? Self.expand(open) : Self.copyPart(.translate, act: open)
                more.line = 9
                languages = others ? self.languageParts(text, note) : []
                self.badge.update(languages + [more], note: note)
            }
        }
    }
    private var cardTurn = 0
    /// The text last sent into another language, and which: the panel goes that way too.
    private var reversed: (text: String, to: TranslateLang)?

    private func languageParts(_ text: String, _ note: BadgeNote, current: TranslateLang? = nil) -> [BadgePart] {
        Self.languageParts(copyLangs, current: current) { [weak self] to in
            guard let self else { return }
            self.reversed = (text, to)
            if self.engines.contains(.apple), text.count <= Self.translateAtOnce { self.translateInCard(text, note, from: self.targetLang, to: to, others: true) }
            else { self.badge.hide(); self.translateText(text) }
        }
    }
    /// A button for each language, five on a line.
    static func languageParts(_ langs: [TranslateLang], current: TranslateLang? = nil, act: @escaping (TranslateLang) -> Void) -> [BadgePart] {
        langs.enumerated().map { i, lang in
            BadgePart(icon: i == 0 ? BadgePart.symbol("translate") : nil, title: lang.shortName, look: lang == current ? .accent : .plain,
                      about: L("Translate to \(lang.name)", "Dịch sang \(lang.name)"), outcome: "used", stays: true, line: i / 5) { act(lang) }
        }
    }

    /// The languages with a button on the card, in the order they stand there.
    private static let copyLangOrder: [TranslateLang] = [.en, .zh, .ja, .ko, .fr, .de, .es, .th, .id, .ru]
    private var copyLangs: [TranslateLang] {
        get {
            let kept = defaults.stringArray(forKey: "copy.langs") ?? ["en", "zh", "ja", "ko", "fr"]
            return Self.copyLangOrder.filter { kept.contains($0.rawValue) && $0 != targetLang }
        }
        set { defaults.set(newValue.map(\.rawValue), forKey: "copy.langs") }
    }

    /// Longer ones wait for a press: nobody reads a page in a small card.
    private static let translateAtOnce = 1_500

    private func listen(_ text: String, _ from: TranslateLang) -> BadgePart {
        BadgePart(icon: BadgePart.symbol("speaker.wave.2"), title: L("Listen", "Nghe"), about: L("Read what you copied aloud", "Đọc to đoạn vừa chép"), outcome: "used", stays: true) {
            NowSpeaker.shared.toggle(String(text.prefix(600)), owner: "copy", language: from.speech)
        }
    }
    /// The card with its result, and a button to copy each of the two. Pressed, it stays: the other can be taken after it.
    private func withCopies(_ note: BadgeNote, _ result: String, of text: String, _ parts: [BadgePart], taken: BadgeNote.Side? = nil) -> BadgeNote {
        var shown = note
        let away = !still(cardCount)
        if away { shown.done = nil }   // ⌘V no longer pastes this one
        shown.copies = .init(taken: taken, value: result, resultIsOn: away) { [weak self] side in
            guard let self else { return }
            switch side {
            case .result: self.takeResult(result)
            case .original: self.takeOriginal(text)
            }
            self.badge.update(parts, note: self.withCopies(note, result, of: text, parts, taken: side))
        }
        return shown
    }
    /// The change count while the copied thing itself is on the clipboard, and all of it once a result has taken its place.
    private var cardCount = -1, cardOriginal: PasteboardWatcher.Snapshot?
    private static func expand(_ act: @escaping () -> Void) -> BadgePart {
        BadgePart(icon: BadgePart.symbol("arrow.up.left.and.arrow.down.right"), title: L("More", "Xem thêm"), about: L("Open it in the panel", "Mở trong bảng đầy đủ"), outcome: "used", act: act)
    }

    static func copyPart(_ kind: CopyKind, act: @escaping () -> Void) -> BadgePart {
        BadgePart(icon: BadgePart.symbol(kind.symbol), title: kind.title, about: kind.about, outcome: "used", act: act)
    }
    static func maskedParts(real: @escaping () -> Void) -> [BadgePart] {
        [BadgePart(icon: BadgePart.symbol("checkmark"), title: L("Masked", "Đã che"), look: .done, about: L("Masked: ⌘V pastes it hidden", "Đã che: ⌘V dán bản đã che"), outcome: ""),
         BadgePart(title: L("Use the real one", "Dùng bản thật"), about: L("Put the real value back on the clipboard", "Đưa giá trị thật trở lại clipboard"), outcome: "real", act: real)]
    }

    /// The masked text takes the clipboard, so a plain ⌘V pastes it. The history keeps the real one, first in ⌘⇧V.
    private func maskCopied(_ text: String, _ note: BadgeNote, _ count: Int) {
        var note = note
        note.result = .none; note.warn = nil
        guard still(count) else { return tooLate(note) }
        guard let masked = CopySecret.masked(text) else { return }
        watcher.write(masked)
        let after = watcher.count
        badge.show(Self.maskedParts { [weak self, note] in
            guard let self else { return }
            guard self.still(after) else { return self.tooLate(note) }
            self.watcher.write(text); UsageLog.shared.log("copy.real")
        }, note: note, about: text, stay: SelectionBadge.pressLifetime, keepPlace: true) { _, _ in }
    }

    /// On a right click: not in this app, or not at all.
    private func copyMenu(_ app: String) -> NSMenu {
        let m = NSMenu(), name = Self.appName(app)
        m.addItem(withTitle: L("Not in \(name)", "Không hiện trong \(name)"), action: #selector(copyOffHere(_:)), keyEquivalent: "").representedObject = app
        m.addItem(withTitle: L("Never on ⌘C C", "Không bao giờ hiện khi bấm ⌘C C"), action: #selector(copyOff), keyEquivalent: "")
        m.items.forEach { $0.target = self }
        return m
    }
    @objc private func copyOffHere(_ item: NSMenuItem) {
        guard let app = item.representedObject as? String else { return }
        copyMemory.set(app, on: false); badge.hide(); onChange?()
    }
    @objc private func copyOff() { copyMemory.on = false; listenForDouble(); badge.hide(); onChange?() }

    static func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    /// For Clip › Settings.
    private func copyState() -> [String: Any] {
        ["on": copyMemory.on, "lookup": lookUp, "quad9": quad9,
         "langs": targetLang == .en ? [] : Self.copyLangOrder.filter { $0 != targetLang }.map { ["id": $0.rawValue, "name": $0.shortName, "on": copyLangs.contains($0)] as [String: Any] },
         "apps": copyMemory.offApps.sorted().prefix(12).map { ["id": $0, "name": Self.appName($0)] }]
    }

    /// The page tool for a decoded kind. Kinds are labels (some bilingual): their stable prefixes decide.
    /// Nil for kinds with no page tool (TRON values: the panel offers explorer links instead).
    static func tool(for kind: String) -> String? {
        if kind.hasPrefix("Timestamp") || kind.hasPrefix("Mongo") { return "ts" }
        if kind.hasPrefix("JWT") { return "jwt" }
        if kind.hasPrefix("Base64") { return "b64" }
        if kind.hasPrefix("JSON") || kind.hasPrefix("Object") { return "json" }
        if kind.hasPrefix("Date") || kind.hasPrefix("Ngày giờ") { return "ts" }
        if kind == "URL encoding" || kind == "Mã hoá URL" { return "url" }
        return nil
    }

    private var translateGeneration = 0

    /// Translates `source` with every model that is on, into the chosen target language.
    /// A model already filled for this sentence and this pair is shown again.
    private func translate(_ source: String) async {
        translateGeneration += 1
        let generation = translateGeneration
        let back = source == reversed?.text && reversed?.to != targetLang ? reversed?.to : nil   // asked for from the card after a copy
        let from = back != nil ? targetLang : TranslateLang.resolve(source, preference: sourceLang), to = back ?? targetLang
        let pair = from.rawValue + ">" + to.rawValue
        let direction = "\(from.name) → \(to.name)"
        let entry = from == .en ? WordLookup.lookup(source) : nil
        if from == to {
            tabCache.removeAll()
            translatePanel.showSlots(source: source, slots: [], entry: entry, direction: direction, speech: from.speech,
                                      notice: L("This text is already \(to.name). Nothing to translate.", "Đoạn này đã là \(to.name). Không dịch lại."))
            return
        }
        let chosen = engines
        tabCache = tabCache.filter { $0.value.source == source && $0.value.pair == pair }
        var slots: [TranslateSlot] = chosen.map { engine in
            if let hit = tabCache[engine] {
                return TranslateSlot(engine: engine, text: hit.text, terms: hit.terms, error: nil, loading: false)
            }
            return TranslateSlot(engine: engine, text: nil, terms: [], error: nil, loading: true)
        }
        func paint() {
            guard generation == translateGeneration else { return }
            translatePanel.showSlots(source: source, slots: slots, entry: entry, direction: direction, speech: from.speech, notice: nil)
        }
        paint()
        let pending = slots.enumerated().filter(\.element.loading).map { (index: $0.offset, engine: $0.element.engine) }
        await withTaskGroup(of: (Int, TranslateEngine, String?, [HaikuAPI.Term], String?).self) { group in
            for item in pending {
                group.addTask {
                    let started = UsageClock.now()
                    do {
                        let reply = try await self.one(item.engine, source, from: from, to: to)
                        UsageLog.shared.log("translate.engine", ["engine": item.engine.rawValue, "ok": true, "ms": UsageClock.ms(since: started),
                                                                 "len": UsageText.lengthBucket(source)])
                        return (item.index, item.engine, reply.0, reply.1, nil)
                    } catch {
                        UsageLog.shared.log("translate.engine", ["engine": item.engine.rawValue, "ok": false, "ms": UsageClock.ms(since: started),
                                                                 "len": UsageText.lengthBucket(source)])
                        let message = (error as? TranslateError)?.message ?? "\(error)"
                        return (item.index, item.engine, nil, [], message)
                    }
                }
            }
            for await result in group {
                guard generation == translateGeneration else { continue }
                let (index, engine, text, terms, message) = result
                if let text {
                    tabCache[engine] = (source, pair, text, terms)
                    slots[index] = TranslateSlot(engine: engine, text: text, terms: terms, error: nil, loading: false)
                } else {
                    slots[index] = TranslateSlot(engine: engine, text: nil, terms: [], error: message, loading: false)
                }
                paint()
            }
        }
    }

    private func one(_ engine: TranslateEngine, _ source: String, from: TranslateLang, to: TranslateLang) async throws -> (String, [HaikuAPI.Term]) {
        switch engine {
        case .apple:
            return (try await appleTranslator.translate(source, from: from, to: to), [])
        case .haiku:
            let missing = L("No API key yet: Clip › Settings › Claude Haiku › Enter API key, or pick one from the Vault", "Chưa có API key: Kho › Cài đặt › Claude Haiku › Nhập API key, hoặc chọn một mục trong Két")
            let reply = try await haikuClient.translate(source, apiKey: { try await self.cloudKey(engine: .haiku, missing: missing) }, from: from, to: to)
            return (reply.translation, reply.terms)
        case .openrouter:
            let missing = L("No API key yet: Clip › Settings › OpenRouter › pick a key from the Vault", "Chưa có API key: Kho › Cài đặt › OpenRouter › chọn khóa trong Két")
            let reply = try await openRouterClient.translate(source, apiKey: { try await self.cloudKey(engine: .openrouter, missing: missing) }, from: from, to: to)
            return (reply.translation, reply.terms)
        }
    }

    /// Settings changed while the panel is open: refill it for the same sentence. Cached models are not requested again.
    private func refreshOpenTranslation() {
        guard let madePanel, madePanel.isShowing, !madePanel.currentSource.isEmpty else { return }
        let source = madePanel.currentSource
        Task { await translate(source) }
    }

    /// Turns one model on or off. The last model stays on.
    private func toggle(_ picked: TranslateEngine) {
        var next = engines
        let turningOn = !next.contains(picked)
        if turningOn {
            next.append(picked)
        } else {
            guard next.count > 1 else { return }
            next.removeAll { $0 == picked }
        }
        engines = next
        if turningOn, picked == .haiku, VaultKeyChoice.name(for: .haiku) == nil, KeyStore.sessionRead() == nil {
            enterAPIKey()
        }
        refreshOpenTranslation()
    }

    // MARK: Actions

    @objc private func togglePause() {
        watcher.isPaused.toggle()
        defaults.set(watcher.isPaused, forKey: Pref.paused)
    }
    @objc private func toggleAutoPaste() {
        autoPaste.toggle()
        if autoPaste && !Paster.hasPermission { PermissionCard.shared.want(.paste) }
    }
    @objc private func grantAccessibility() { PermissionCard.shared.grant(.accessibility) }
    @objc private func toggleClearOnLock() { clearOnLock.toggle() }

    /// A Vault item wins over a key typed into the Keychain. Both are kept after the first read.
    private func cloudKey(engine: TranslateEngine, missing: String) async throws -> String {
        if let name = VaultKeyChoice.name(for: engine) { return try await vaultValue(name) }
        if engine == .haiku, let typed = KeyStore.sessionRead(), !typed.isEmpty { return typed }
        throw TranslateError(message: missing)
    }

    private func vaultValue(_ name: String) async throws -> String {
        guard let onVaultValue else {
            throw TranslateError(message: L("The Vault isn't available.", "Két chưa sẵn sàng."))
        }
        let value: String? = await withCheckedContinuation { cont in
            onVaultValue(name) { cont.resume(returning: $0) }
        }
        guard let value, !value.isEmpty else {
            throw TranslateError(message: L("Couldn't read \(name) from the Vault. The item is gone, or the Keychain refused.", "Không đọc được \(name) từ Két. Mục không còn, hoặc Keychain từ chối."))
        }
        return value
    }

    @objc private func enterAPIKey() {
        let spec = FormSpec(kind: .apiKey)
        _ = FormSheet.ask(spec) { [self] d in
            let wrong = FormRules.wrong(d, spec)
            guard wrong.isEmpty, let key = d.value?.trimmingCharacters(in: .whitespacesAndNewlines) else { return .wrong(wrong) }
            guard KeyStore.save(key) else {
                return .wrong([.form: L("The Keychain didn't save it. Try again, or check Keychain Access.", "Keychain chưa lưu được. Thử lại, hoặc kiểm tra Keychain Access.")])
            }
            forgetCopied(key)
            return .done
        }
    }

    @objc private func deleteAPIKey() {
        KeyStore.delete()
        if engines.contains(.haiku), VaultKeyChoice.name(for: .haiku) == nil {
            var next = engines
            next.removeAll { $0 == .haiku }
            engines = next
        }
    }

    /// The pasteboard was written outside the watcher (the vault): treat it as seen, record nothing.
    func markPasteboardSeen() { watcher.resync() }

    /// A secret (API key, vault value) was most likely copied from a browser, so it sits in the stack and on
    /// the clipboard: remove it from both.
    func forgetCopied(_ copied: String) {
        let secret = copied.trimmingCharacters(in: .whitespacesAndNewlines)
        while let index = store.items.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == secret }) {
            store.remove(at: index)
        }
        forgetOldMasks()
        let pasteboard = NSPasteboard.general
        if pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) == secret {
            pasteboard.clearContents()
            watcher.resync()
        }
    }

    // MARK: Clear on lock / sleep / user switch

    private func observeLockAndSleep() {
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(sessionLocked(_:)), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(sessionLocked(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sessionLocked(_:)), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    }

    @objc private func sessionLocked(_ notification: Notification) {
        guard clearOnLock else { return }
        badge.hide()
        bezel.cancel()
        store.clear()
        forgetOldMasks()
    }
}

/// Page → app for the Clip tab: "state" → snapshot; {pick|copy|remove: text}, {clear|pause|autoPaste|clearOnLock|grant|enterKey|deleteKey: true},
/// {engine: "apple"|"haiku"|"openrouter"}, {vaultKey: name} → the new snapshot. The vault value itself never comes back.
final class ClipHistoryBridge: NSObject, WKScriptMessageHandlerWithReply {
    let clip: ClipController
    init(_ clip: ClipController) { self.clip = clip }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        MainActor.assumeIsolated {
            if let body = m.body as? [String: Any] { clip.handle(body) }
            replyHandler(clip.snapshot(), nil)
        }
    }
}
