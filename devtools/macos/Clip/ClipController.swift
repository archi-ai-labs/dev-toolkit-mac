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
    private lazy var grabber = SelectionGrabber(watcher: watcher)
    private let appleTranslator = AppleTranslator()
    private let haikuClient = PortClient(provider: AiProxyAPI.claudeProvider, model: HaikuAPI.model)
    private let openRouterClient = PortClient(provider: AiProxyAPI.openRouterProvider, model: OpenRouterAPI.model)
    /// One result per model for this sentence and this language pair. Switching back does not translate again.
    private var tabCache: [TranslateEngine: (source: String, pair: String, text: String, terms: [HaikuAPI.Term])] = [:]
    private let translatePanel = TranslatePanel()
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

        watcher.onText = { [weak self] text in self?.store.push(text); self?.secrets.prepare(text); self?.forgetOldMasks(); self?.onChange?(); self?.onCopied?(text); self?.warnCommand(text, selected: false) }
        watcher.isPaused = defaults.bool(forKey: Pref.paused)
        watcher.start()

        bindClipHotkeys()
        translatePanel.onCopy = { [weak self] translation in
            self?.store.push(translation)
            self?.watcher.write(translation)
        }
        // The panel's model row is the same set as Settings. Turning one on translates it; a cached one is shown again.
        translatePanel.onEngines = { [weak self] chosen, source in
            guard let self else { return }
            let turningOnHaiku = chosen.contains(.haiku) && !self.engines.contains(.haiku)
            self.engines = chosen
            if turningOnHaiku, VaultKeyChoice.name(for: .haiku) == nil, KeyStore.sessionRead() == nil {
                self.enterAPIKey()
            }
            Task { await self.translate(source) }
        }
        translatePanel.canOpen = { Self.tool(for: $0.kind) != nil }
        translatePanel.onOpen = { [weak self] decoded, source in
            guard let tool = Self.tool(for: decoded.kind) else { return }
            self?.onOpenTool?(tool, source)
        }
        observeLockAndSleep()
        selectionWatcher.onActivity = { [weak self] in self?.badge.hide() }
        selectionWatcher.onMouseDown = { [weak self] in self?.translatePanel.closeIfPassive() }
        selectionWatcher.onSelection = { [weak self] text in self?.selectionChanged(text) }
        selectionWatcher.readByCopy = { [weak self] in
            guard let self, !self.isTranslating else { return nil }
            return try? await self.grabber.grab()
        }
        applyAutoDecode()
        VaultStore.preloadCatalog()
        KeyStore.preloadPresence { [weak self] in self?.onChange?() }
        // No Vault preload here: the AI port usually still holds the key, and a read after a rebuild
        // can bring up the Keychain dialog. The key is read only when the port answers 401.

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
        translateHotKey = HotKey(id: 2, keyCode: translate.keyCode, modifiers: translate.carbonMods) { [weak self] in
            self?.onShortcut?(); self?.translatePressed()
        }
        let speak = HotkeyPrefs.binding(HotkeyPrefs.speak)
        speakHotKey = nil
        speakHotKey = HotKey(id: 3, keyCode: speak.keyCode, modifiers: speak.carbonMods) { [weak self] in
            self?.speakPressed()
        }
        bezel.setHold(modifiers: clip.nsMods, symbol: clip.symbol)
    }

    /// Install `next` for `id` (`clip`, `translate` or `speak`). If macOS rejects it, the previous chords are put back.
    func tryRebind(_ id: String, to next: HotkeyBinding) -> Bool {
        let ours = [HotkeyPrefs.clip, HotkeyPrefs.translate, HotkeyPrefs.speak]
        let previous = ours.map { ($0, HotkeyPrefs.binding($0)) }
        HotkeyPrefs.save(id, next)
        bindClipHotkeys()
        let ok = id == HotkeyPrefs.clip ? hotKey != nil : id == HotkeyPrefs.translate ? translateHotKey != nil : speakHotKey != nil
        if !ok {
            for (other, binding) in previous { HotkeyPrefs.save(other, binding) }
            bindClipHotkeys()
            return false
        }
        onChange?()
        return true
    }

    func stop() { store.clear() }

    // MARK: Clip tab of the popover

    /// Called whenever the history or a switch changes, so an open Clip tab can repaint.
    var onChange: (() -> Void)?
    /// A text went into the history (not while paused): the buddy may point at what it is. Called on the main thread.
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
            "hotKeyMissing": hotKey == nil, "translateHotKeyMissing": translateHotKey == nil,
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
            "translateShortcut": HotkeyPrefs.binding(HotkeyPrefs.translate).label,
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
        guard text != badge.shownText else { return }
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
    private func warnCommand(_ text: String, selected: Bool) {
        guard text != badge.shownText, let d = CommandCheck.warning(text) else { return }
        badge.show(text: text, label: d.kind, selectedAt: selected ? selectionWatcher.selectedAt : nil) { [weak self] in
            self?.translatePanel.showDecoded(source: text, d)
        }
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
        let from = TranslateLang.resolve(source, preference: sourceLang)
        let to = targetLang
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
        guard translatePanel.isShowing, !translatePanel.currentSource.isEmpty else { return }
        let source = translatePanel.currentSource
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
    @objc private func grantAccessibility() { Permissions.request(.accessibility) }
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
