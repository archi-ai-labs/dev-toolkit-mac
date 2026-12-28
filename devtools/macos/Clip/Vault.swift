import AppKit
import LocalAuthentication
import Security
import WebKit

/// Long-lived secrets in the login keychain, named like environment variables (GITHUB_TOKEN).
///
/// Why the login keychain and an app-side gate, not a keychain item with `.userPresence`:
/// access-controlled items live in the data-protection keychain, which needs a keychain-access-groups
/// entitlement backed by an Apple team ID. This app is signed with a local certificate, and there
/// `SecItemAdd` fails with -34018 (errSecMissingEntitlement). So the items are protected like any other
/// login-keychain password (encrypted at rest, other apps get a keychain prompt), and this app asks for
/// Touch ID or the Mac password itself before it copies, replaces or deletes one.
/// A key already chosen for translation is the exception: it is read and copied with no further prompt.
enum VaultStore {
    static let service = "local.devtools.vault"

    struct Entry {
        var name: String
        var note: String
        var kinds: [VaultKind]
        var modified: Date?
    }

    private static func base(_ name: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service]
        if let name { q[kSecAttrAccount as String] = name }
        return q
    }

    /// Names and notes only: the values stay encrypted, so this needs no unlock.
    static func list() -> [Entry] {
        var q = base()
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let rows = result as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let name = row[kSecAttrAccount as String] as? String else { return nil }
            return Entry(name: name, note: row[kSecAttrComment as String] as? String ?? "",
                         kinds: VaultKind.of(stored: row[kSecAttrDescription as String] as? String, name: name),
                         modified: row[kSecAttrModificationDate as String] as? Date)
        }.sorted { $0.name < $1.name }
    }

    static func exists(_ name: String) -> Bool {
        SecItemCopyMatching(base(name) as CFDictionary, nil) == errSecSuccess
    }

    static func read(_ name: String, quiet: Bool = false) -> String? {
        KeychainTrust.readSecret(base(name), quiet: quiet)
    }

    /// Adds the entry, or replaces its value, note and kind when it exists.
    /// value nil: keep the stored value, change only the note and kind (an existing entry only).
    static func save(_ name: String, value: String?, note: String, kinds: Set<VaultKind>) -> OSStatus {
        var attrs: [String: Any] = [kSecAttrComment as String: note,
                                    kSecAttrDescription as String: VaultKind.encode(kinds),
                                    kSecAttrLabel as String: "Dev Tools · \(name)"]
        if let value { attrs[kSecValueData as String] = Data(value.utf8) }
        if exists(name) {
            if let value {
                let status = SecItemUpdate(base(name) as CFDictionary, attrs as CFDictionary)
                if status == errSecSuccess { KeychainTrust.sealed(base(name), value) }
                return status
            }
            return KeychainTrust.keepingSeal(base(name)) { SecItemUpdate(base(name) as CFDictionary, attrs as CFDictionary) }
        }
        guard let value else { return errSecItemNotFound }
        var item = base(name).merging(attrs) { $1 }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        if let access = KeychainTrust.access() { item[kSecAttrAccess as String] = access }
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecSuccess { KeychainTrust.sealed(base(name), value) }
        return status
    }

    @discardableResult
    static func delete(_ name: String) -> Bool {
        guard SecItemDelete(base(name) as CFDictionary) == errSecSuccess else { return false }
        KeychainTrust.forget(base(name))
        return true
    }

    // MARK: Catalog kept in memory

    /// The last list. The panel reads this and does not call the Keychain on a click.
    private static var catalog: [Entry] = []
    private static var catalogToken = 0
    private static let catalogQueue = DispatchQueue(label: "local.devtools.vault.catalog", qos: .userInitiated)
    /// Fired on the main thread after a background reload actually changed the list.
    static var onCatalog: (@MainActor () -> Void)?

    static func catalogSnapshot() -> [Entry] { catalog }

    /// One background read at launch, and again after a save or delete, so a click never waits.
    static func preloadCatalog() { scheduleCatalogReload() }

    static func catalogUpsert(name: String, note: String, kinds: Set<VaultKind>) {
        let ordered = VaultKind.allCases.filter { kinds.contains($0) }
        let entry = Entry(name: name, note: note,
                          kinds: ordered.isEmpty ? [VaultKind.guess(name)] : ordered,
                          modified: Date())
        if let i = catalog.firstIndex(where: { $0.name == name }) { catalog[i] = entry }
        else { catalog.append(entry); catalog.sort { $0.name < $1.name } }
        scheduleCatalogReload()
    }

    static func catalogRemove(name: String) {
        catalog.removeAll { $0.name == name }
        scheduleCatalogReload()
    }

    private static func scheduleCatalogReload() {
        catalogToken += 1
        let token = catalogToken
        catalogQueue.async {
            let fresh = list()
            DispatchQueue.main.async {
                guard token == catalogToken else { return }
                let same = fresh.count == catalog.count && zip(fresh, catalog).allSatisfy {
                    $0.name == $1.name && $0.note == $1.note && $0.kinds == $1.kinds
                }
                catalog = fresh
                if !same { onCatalog?() }
            }
        }
    }
}

/// Chosen translation keys, already read. Process memory only, so a later translate or copy does not touch the Keychain.
enum VaultMemory {
    private static let gate = DispatchQueue(label: "local.devtools.vault.memory")
    private static var secrets: [String: String] = [:]
    private static var waiters: [String: [@MainActor (String?) -> Void]] = [:]

    /// Without Touch ID or a dialog: the cached value, or the item when it opens silently. nil otherwise.
    static func quietSecret(_ name: String, done: @escaping @MainActor (String?) -> Void) {
        if let hit = gate.sync(execute: { secrets[name] }) { DispatchQueue.main.async { done(hit) }; return }
        DispatchQueue.global(qos: .userInitiated).async {
            let value = VaultStore.read(name, quiet: true).flatMap { $0.isEmpty ? nil : $0 }
            if let value { gate.sync { secrets[name] = value } }
            DispatchQueue.main.async { done(value) }
        }
    }

    /// Always calls `done` on a later turn of the main queue, never inside the caller's stack.
    /// One name is read once, even if several callers ask together.
    static func secret(_ name: String, done: @escaping @MainActor (String?) -> Void) {
        let start = gate.sync { () -> Bool in
            if let hit = secrets[name] {
                DispatchQueue.main.async { done(hit) }
                return false
            }
            waiters[name, default: []].append(done)
            return waiters[name]?.count == 1
        }
        guard start else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let value = VaultStore.read(name)
            let deliver = (value?.isEmpty == false) ? value : nil
            let callbacks: [@MainActor (String?) -> Void] = gate.sync {
                if let deliver { secrets[name] = deliver }
                return waiters.removeValue(forKey: name) ?? []
            }
            DispatchQueue.main.async { callbacks.forEach { $0(deliver) } }
        }
    }

    static func preload(_ name: String) { secret(name) { _ in } }
    static func keep(_ name: String, _ value: String) { gate.sync { secrets[name] = value } }
    static func drop(_ name: String) { gate.sync { _ = secrets.removeValue(forKey: name) } }
}

/// Names starred for the clipboard bezel. A flag only: the secret stays in the keychain.
enum VaultFavorites {
    private static let key = "clip.vaultFavorites"

    static func names() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    @discardableResult
    static func toggle(_ name: String) -> Bool {
        var all = names()
        let on: Bool
        if all.contains(name) { all.remove(name); on = false } else { all.insert(name); on = true }
        UserDefaults.standard.set(all.sorted(), forKey: key)
        return on
    }

    static func forget(_ name: String) {
        var all = names()
        guard all.remove(name) != nil else { return }
        UserDefaults.standard.set(all.sorted(), forKey: key)
    }
}

/// The vault tab's actions. Values never reach the web page: it gets names, notes and dates only.
/// Values are typed into native dialogs and leave the vault only onto the pasteboard, marked concealed.
@MainActor
final class VaultController {
    /// A copied value is wiped from the clipboard after this long, unless something else was copied since.
    static let clearAfter: TimeInterval = 45

    private let clip: ClipController
    /// The list changed: the page reloads it.
    var onChange: () -> Void = {}
    /// One-line result for the page's toast.
    var onNotice: (String) -> Void = { _ in }
    /// An item of the clipboard history was saved under this name: the page says so, with a way to see it.
    var onKept: (String) -> Void = { _ in }

    init(clip: ClipController) { self.clip = clip }

    /// Chosen in Clipboard settings for Haiku or OpenRouter. That choice is the unlock.
    private func chosenForTranslation(_ name: String) -> Bool {
        VaultKeyChoice.name(for: .haiku) == name || VaultKeyChoice.name(for: .openrouter) == name
    }

    func entries() -> [[String: Any]] {
        VaultStore.catalogSnapshot().map { e in
            ["name": e.name, "note": e.note, "kinds": e.kinds.map(\.rawValue),
             "star": VaultFavorites.names().contains(e.name),
             "modified": (e.modified?.timeIntervalSince1970 ?? 0) * 1000]
        } + PublicVault.all().map { e in
            // Public side: the value itself reaches the page, which shows it.
            ["name": e.name, "note": e.note, "kinds": ["public"], "pub": true, "value": e.value,
             "star": VaultFavorites.names().contains(e.name), "modified": e.modified * 1000]
        }
    }

    func handle(_ body: [String: Any]) {
        if let name = body["copy"] as? String { copy(name, paste: false, source: "page") }
        else if let name = body["star"] as? String { VaultFavorites.toggle(name); onChange() }
        else if body["add"] as? String == "public", let text = body["value"] as? String { add(isPublic: true, kept: text) }
        else if body["add"] != nil { add(isPublic: body["add"] as? String == "public") }
        else if let name = body["edit"] as? String { PublicVault.find(name) != nil ? editPublic(name) : edit(name) }
        else if let name = body["remove"] as? String { PublicVault.find(name) != nil ? removePublic(name) : remove(name) }
    }

    // MARK: Unlock

    /// Touch ID, or the Mac password when Touch ID is unavailable or declined. Asked for every action:
    /// nothing stays unlocked in between.
    private func unlock(_ reason: String, then action: @escaping @MainActor () -> Void) {
        let context = LAContext()
        context.localizedCancelTitle = L("Cancel", "Huỷ")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return alert(L("Can't authenticate", "Không xác thực được"), L("This Mac has no login password or Touch ID set, so the Vault can't open.", "Máy chưa đặt mật khẩu đăng nhập hay Touch ID, nên Két không mở được."))
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, err in
            Task { @MainActor in
                if ok { SealedKeys.justAllowed(context); action(); return }
                let code = (err as? LAError)?.code
                if code == .userCancel || code == .systemCancel || code == .appCancel { return }
                self.onNotice(L("Couldn't open the Vault: authentication failed.", "Chưa mở được Két: xác thực không thành công."))
            }
        }
    }

    // MARK: Copy a value

    private func known(_ name: String) -> Bool {
        VaultStore.catalogSnapshot().contains { $0.name == name }
    }

    /// Touch ID (unless the name was chosen for translation), then onto the clipboard, marked concealed.
    /// From the page it only copies: you paste it yourself (⌘V) where it belongs. From the ⌘⇧V bezel, `paste` types it
    /// into the app that was frontmost (the bezel never became the active app).
    func copy(_ name: String, paste: Bool, source: String) {
        if let entry = PublicVault.find(name) { return copyPublic(entry, paste: paste, source: source) }
        guard known(name) else { onChange(); return onNotice(L("\(name) is no longer in the Vault.", "\(name) không còn trong Két.")) }
        let started = UsageClock.now()
        if chosenForTranslation(name) { deliver(name, paste: paste, usage: (source, false, started)); return }
        unlock(L("use \(name) from the Vault", "dùng \(name) trong Két")) { [self] in deliver(name, paste: paste, usage: (source, true, started)) }
    }

    /// Reads the key already chosen for translation. No Touch ID: choosing it was the confirmation.
    /// Nothing is copied to the clipboard or the page.
    func readForApp(_ name: String, done: @escaping @MainActor (String?) -> Void) {
        VaultMemory.secret(name, done: done)
    }

    /// `usage`: where it was asked from, whether it needed an unlock, and when (UsageClock) — logged as
    /// `vault.use` once the value is on the clipboard. The name is never logged.
    private func deliver(_ name: String, paste: Bool, usage: (source: String, unlock: Bool, started: UInt64)) {
        VaultMemory.secret(name) { [weak self] value in
            guard let self else { return }
            UsageLog.shared.log("vault.use", ["source": usage.source, "paste": paste, "unlock": usage.unlock,
                                              "ok": value != nil, "ms": UsageClock.ms(since: usage.started)])
            guard let value else {
                self.alert(L("Couldn't read \(name)", "Không đọc được \(name)"), L("Keychain refused. Open Keychain Access and search for \"\(VaultStore.service)\".", "Keychain từ chối. Mở Keychain Access, tìm \"\(VaultStore.service)\"."))
                return
            }
            let count = self.writeConcealed(value)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.clearAfter) { [weak self] in self?.clearIfUnchanged(count) }
            if paste { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Paster.sendCommandV() } }
            else if usage.source == "bezel" { Self.sayWhyNotPasted() }
            self.onNotice(L("Copied \(name). The clipboard clears itself in \(Int(Self.clearAfter)) s.", "Đã chép \(name). Clipboard tự xoá sau \(Int(Self.clearAfter)) giây."))
        }
    }

    /// Chosen in the ⌘⇧V box, where a clip would have been pasted: the value is on the clipboard, and the card says so.
    private static func sayWhyNotPasted() {
        guard UserDefaults.standard.bool(forKey: "clip.autoPaste"), !Paster.hasPermission else { return }
        PermissionCard.shared.couldNotPaste(.vaultPaste)
    }

    /// A public value: no unlock and no timed clear. Marked seen so it doesn't land in the Kho history.
    private func copyPublic(_ entry: PublicEntry, paste: Bool, source: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(entry.value, forType: .string)
        clip.markPasteboardSeen()
        UsageLog.shared.log("vault.use", ["source": source, "paste": paste, "unlock": false, "ok": true, "public": true, "ms": 0])
        if paste { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Paster.sendCommandV() } }
        else if source == "bezel" { Self.sayWhyNotPasted() }
        onNotice(L("Copied \(entry.name).", "Đã chép \(entry.name)."))
    }

    /// Saves to the public side, after the questions that keep secrets out of the open.
    private func storePublic(_ name: String, _ value: String, _ note: String, replacing: Bool, kept: Bool = false) -> FormVerdict {
        if !replacing, PublicVault.find(name) != nil,
           !confirm(L("\(name) is already in the Vault", "\(name) đã có trong Két"), L("Saving replaces the old value.", "Lưu sẽ thay giá trị cũ."), button: L("Replace value", "Thay giá trị")) {
            return .stay
        }
        if PublicVault.looksSecret(name: name, value: value),
           !confirm(L("This looks like a secret", "Giá trị này trông như bí mật"), L("Public items are stored unencrypted and shown on the page. Keep secrets on the secret side, which uses the Keychain.", "Mục công khai được lưu không mã hoá và hiện trên trang. Bí mật nên để ở phần bí mật, cất trong Keychain."), button: L("Save as public", "Vẫn lưu công khai")) {
            return .stay
        }
        guard PublicVault.upsert(PublicEntry(name: name, value: value, note: note, modified: Date().timeIntervalSince1970)) else {
            return .wrong([.form: L("Couldn't write \(PublicVault.fileURL.path).", "Không ghi được file \(PublicVault.fileURL.path).")])
        }
        // Saved from the history: nothing secret to forget, so it stays there and on the clipboard.
        if !kept { clip.forgetCopied(value) }
        onChange()
        kept ? onKept(name) : onNotice(L("Saved \(name).", "Đã lưu \(name)."))
        return .done
    }

    private func editPublic(_ name: String) {
        guard let entry = PublicVault.find(name) else { onChange(); return }
        _ = FormSheet.ask(FormSpec(kind: .open, editing: name), FormDraft(note: entry.note, typed: entry.value)) { [self] d in
            guard let value = d.value else { return .stay }
            return storePublic(name, value, d.cleanNote, replacing: true)
        }
    }

    private func removePublic(_ name: String) {
        guard confirm(L("Delete \(name) from the Vault?", "Xoá \(name) khỏi Két?"), L("It is a public item, so no unlock is asked. It can't be recovered.", "Đây là mục công khai nên không hỏi mở khoá. Xoá rồi không lấy lại được."), button: L("Delete", "Xoá"), destructive: true) else { return }
        PublicVault.remove(name)
        VaultFavorites.forget(name)
        onChange()
        onNotice(L("Deleted \(name).", "Đã xoá \(name)."))
    }

    /// Plain text plus the nspasteboard.org markers: the Kho history and other clipboard managers skip it.
    private func writeConcealed(_ value: String) -> Int {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        clip.markPasteboardSeen()
        return pb.changeCount
    }

    private func clearIfUnchanged(_ count: Int) {
        let pb = NSPasteboard.general
        guard pb.changeCount == count else { return }   // something else was copied since: leave it
        pb.clearContents()
        clip.markPasteboardSeen()
    }

    // MARK: Add, replace, delete

    /// `kept`: the text of a clipboard history item, for the public side.
    private func add(isPublic: Bool = false, kept: String? = nil) {
        // Secret and Public are separate types: the tab the form was opened from decides which, and an entry stays on its side.
        let spec = FormSpec(kind: isPublic ? .open : .secret)
        var replace = false
        let filled = FormSheet.ask(spec, kept.map(FormDraft.kept) ?? FormDraft()) { [self] d in
            let secrets = Set(VaultStore.catalogSnapshot().map(\.name)), open = Set(PublicVault.all().map(\.name))
            let wrong = FormRules.wrong(d, spec, secrets: secrets, open: open)
            guard wrong.isEmpty, let value = d.value else { return .wrong(wrong) }
            let name = VaultName.normalize(d.name)
            if isPublic { return storePublic(name, value, d.cleanNote, replacing: false, kept: kept != nil) }
            replace = known(name)
            if replace {
                return confirm(L("\(name) is already in the Vault", "\(name) đã có trong Két"), L("Saving replaces the old value, and the old value is lost for good.", "Lưu sẽ thay giá trị cũ, và giá trị cũ mất hẳn."), button: L("Replace value", "Thay giá trị")) ? .done : .stay
            }
            return store(name, value, d.cleanNote, kinds(d, name)).map { .wrong([.form: $0]) } ?? .done
        }
        guard replace, let filled, let value = filled.value else { return }
        let name = VaultName.normalize(filled.name)
        unlock(L("replace the value of \(name) in the Vault", "thay giá trị \(name) trong Két")) { [self] in storeOrSay(name, value, filled.cleanNote, kinds(filled, name)) }
    }

    private func kinds(_ d: FormDraft, _ name: String) -> Set<VaultKind> { d.kinds.isEmpty ? [VaultKind.guess(name)] : d.kinds }

    private func edit(_ name: String) {
        guard known(name) else { onChange(); return onNotice(L("\(name) is no longer in the Vault.", "\(name) không còn trong Két.")) }
        let entry = VaultStore.catalogSnapshot().first { $0.name == name }
        let now = FormDraft(note: entry?.note ?? "", kinds: Set(entry?.kinds ?? [VaultKind.guess(name)]))
        guard let d = FormSheet.ask(FormSpec(kind: .secret, editing: name), now, check: { _ in .done }) else { return }
        // No value: the stored one stays, only the note and kind change.
        unlock(L("edit \(name) in the Vault", "sửa \(name) trong Két")) { [self] in storeOrSay(name, d.value, d.cleanNote, kinds(d, name)) }
    }

    private func remove(_ name: String) {
        guard confirm(L("Delete \(name) from the Vault?", "Xoá \(name) khỏi Két?"), L("The value is deleted from the Keychain for good and can't be recovered.", "Giá trị bị xoá hẳn khỏi Keychain, không lấy lại được."), button: L("Delete", "Xoá"), destructive: true) else { return }
        unlock(L("delete \(name) from the Vault", "xoá \(name) khỏi Két")) { [self] in
            VaultStore.delete(name)
            VaultStore.catalogRemove(name: name)
            VaultMemory.drop(name)
            VaultFavorites.forget(name)
            onChange()
            onNotice(L("Deleted \(name).", "Đã xoá \(name)."))
        }
    }

    /// Saves to the Keychain; what went wrong, or nil.
    private func store(_ name: String, _ value: String?, _ note: String, _ kinds: Set<VaultKind>) -> String? {
        let status = VaultStore.save(name, value: value, note: note, kinds: kinds)
        guard status == errSecSuccess else {
            return L("The Keychain didn't save it (error \(status)). Try again, or open Keychain Access to check.", "Keychain chưa lưu được (mã lỗi \(status)). Thử lại, hoặc mở Keychain Access để kiểm tra.")
        }
        VaultStore.catalogUpsert(name: name, note: note, kinds: kinds)
        if let value {
            VaultMemory.keep(name, value)
            clip.forgetCopied(value)   // the value was most likely copied from somewhere: drop it from the history
        }
        onChange()
        onNotice(L("Saved \(name).", "Đã lưu \(name)."))
        return nil
    }

    /// After an unlock the form is gone, so a failure is said in an alert.
    private func storeOrSay(_ name: String, _ value: String?, _ note: String, _ kinds: Set<VaultKind>) {
        if let problem = store(name, value, note, kinds) { alert(L("Couldn't save \(name)", "Chưa lưu được \(name)"), problem) }
    }

    // MARK: Questions

    private func confirm(_ title: String, _ message: String, button: String, destructive: Bool = false) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.alertStyle = destructive ? .critical : .warning
        a.addButton(withTitle: button).hasDestructiveAction = destructive
        a.addButton(withTitle: L("Cancel", "Huỷ"))
        return a.runModal() == .alertFirstButtonReturn
    }

    private func alert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.runModal()
    }
}

/// Page → app for the Két tab: "list" → entries; {copy|edit|remove: name}, {add: true},
/// {add: "public", value: text of a history item} → entries now,
/// the action finishes later (dialogs, unlock) and the page is told through onChange / onNotice.
final class VaultBridge: NSObject, WKScriptMessageHandlerWithReply {
    let vault: VaultController
    init(_ vault: VaultController) { self.vault = vault }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        MainActor.assumeIsolated {
            let entries = vault.entries()
            replyHandler(entries, nil)   // reply first: the dialogs below run a modal loop
            if let body = m.body as? [String: Any] {
                DispatchQueue.main.async { self.vault.handle(body) }
            }
        }
    }
}
