import AppKit
import LocalAuthentication
import Security
import WebKit

/// Login-keychain items otherwise ask on every read. "Always Allow" stores this build's cdhash,
/// and this app has no Team ID, so the next launch asks again. Trust the bundle id and the
/// signing certificate instead: those stay the same when the app is rebuilt.
enum KeychainTrust {
    static func access() -> SecAccess? {
        var app: SecTrustedApplication?
        guard SecTrustedApplicationCreateFromPath(nil, &app) == errSecSuccess, let app else { return nil }
        var access: SecAccess?
        guard SecAccessCreate("Dev Tools" as CFString, [app] as CFArray, &access) == errSecSuccess else { return nil }
        return access
    }

    /// One read. An item saved before this trust was in place may show the keychain dialog once;
    /// the ACL is then rewritten, and later reads (including after a rebuild) do not ask.
    static func readSecret(_ query: [String: Any]) -> String? {
        let first = copy(query, claim: false)
        if first.status == errSecSuccess || first.status == errSecItemNotFound { return first.value }
        return copy(query, claim: true).value
    }

    private static func copy(_ query: [String: Any], claim: Bool) -> (value: String?, status: OSStatus) {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        if claim { q[kSecReturnRef as String] = true }
        else { q[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUISkip }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        guard status == errSecSuccess, let result else { return (nil, status) }
        if let data = result as? Data {
            return (String(data: data, encoding: .utf8), errSecSuccess)
        }
        guard let dict = result as? [String: Any],
              let data = dict[kSecValueData as String] as? Data else { return (nil, errSecDecode) }
        if claim, let ref = dict[kSecValueRef as String] { claimItem(ref) }
        return (String(data: data, encoding: .utf8), errSecSuccess)
    }

    private static func claimItem(_ ref: Any) {
        guard let access = access(), CFGetTypeID(ref as CFTypeRef) == SecKeychainItemGetTypeID() else { return }
        SecKeychainItemSetAccess(ref as! SecKeychainItem, access)
    }
}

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

    static func read(_ name: String) -> String? {
        KeychainTrust.readSecret(base(name))
    }

    /// Adds the entry, or replaces its value, note and kind when it exists.
    /// value nil: keep the stored value, change only the note and kind (an existing entry only).
    static func save(_ name: String, value: String?, note: String, kinds: Set<VaultKind>) -> OSStatus {
        var attrs: [String: Any] = [kSecAttrComment as String: note,
                                    kSecAttrDescription as String: VaultKind.encode(kinds),
                                    kSecAttrLabel as String: "Dev Tools · \(name)"]
        if let value { attrs[kSecValueData as String] = Data(value.utf8) }
        if exists(name) {
            return SecItemUpdate(base(name) as CFDictionary, attrs as CFDictionary)
        }
        guard value != nil else { return errSecItemNotFound }
        var item = base(name).merging(attrs) { $1 }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        if let access = KeychainTrust.access() { item[kSecAttrAccess as String] = access }
        return SecItemAdd(item as CFDictionary, nil)
    }

    @discardableResult
    static func delete(_ name: String) -> Bool {
        SecItemDelete(base(name) as CFDictionary) == errSecSuccess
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
        }
    }

    func handle(_ body: [String: Any]) {
        if let name = body["copy"] as? String { copy(name) }
        else if let name = body["star"] as? String { VaultFavorites.toggle(name); onChange() }
        else if body["add"] != nil { add() }
        else if let name = body["edit"] as? String { edit(name) }
        else if let name = body["remove"] as? String { remove(name) }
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
                if ok { action(); return }
                let code = (err as? LAError)?.code
                if code == .userCancel || code == .systemCancel || code == .appCancel { return }
                self.onNotice(L("Couldn't open the Vault: authentication failed.", "Chưa mở được Két: xác thực không thành công."))
            }
        }
    }

    // MARK: Copy a value

    /// Only ever copies: you paste it yourself (⌘V) where it belongs.
    private func known(_ name: String) -> Bool {
        VaultStore.catalogSnapshot().contains { $0.name == name }
    }

    private func copy(_ name: String) {
        guard known(name) else { onChange(); return onNotice(L("\(name) is no longer in the Vault.", "\(name) không còn trong Két.")) }
        let started = UsageClock.now()
        if chosenForTranslation(name) { deliver(name, paste: false, usage: ("page", false, started)); return }
        unlock(L("use \(name) from the Vault", "dùng \(name) trong Két")) { [self] in deliver(name, paste: false, usage: ("page", true, started)) }
    }

    /// Reads the key already chosen for translation. No Touch ID: choosing it was the confirmation.
    /// Nothing is copied to the clipboard or the page.
    func readForApp(_ name: String, done: @escaping @MainActor (String?) -> Void) {
        VaultMemory.secret(name, done: done)
    }

    /// A name clicked in the ⌘⇧V bezel. Same unlock and concealed clipboard as Copy.
    /// `paste` types it into the app that was frontmost (the bezel never became the active app).
    func copyFromBezel(_ name: String, paste: Bool) {
        guard known(name) else { onChange(); return onNotice(L("\(name) is no longer in the Vault.", "\(name) không còn trong Két.")) }
        let started = UsageClock.now()
        if chosenForTranslation(name) { deliver(name, paste: paste, usage: ("bezel", false, started)); return }
        unlock(L("use \(name) from the Vault", "dùng \(name) trong Két")) { [self] in deliver(name, paste: paste, usage: ("bezel", true, started)) }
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
            self.onNotice(L("Copied \(name). The clipboard clears itself in \(Int(Self.clearAfter)) s.", "Đã chép \(name). Clipboard tự xoá sau \(Int(Self.clearAfter)) giây."))
        }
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

    private func add() {
        var form = Form()
        while let filled = ask(form, editing: nil) {
            form = filled
            let name = VaultName.normalize(form.name)
            if let problem = VaultName.problem(name) { alert(L("Invalid name", "Tên chưa hợp lệ"), problem); continue }
            guard let value = form.value else { continue }
            let kinds = form.kinds.isEmpty ? [VaultKind.guess(name)] : form.kinds
            if known(name) {
                guard confirm(L("\(name) is already in the Vault", "\(name) đã có trong Két"), L("Saving replaces the old value, and the old value is lost for good.", "Lưu sẽ thay giá trị cũ, và giá trị cũ mất hẳn."), button: L("Replace value", "Thay giá trị")) else { continue }
                return unlock(L("replace the value of \(name) in the Vault", "thay giá trị \(name) trong Két")) { [self] in store(name, value, form.note, kinds) }
            }
            return store(name, value, form.note, kinds)
        }
    }

    private func edit(_ name: String) {
        guard known(name) else { onChange(); return onNotice(L("\(name) is no longer in the Vault.", "\(name) không còn trong Két.")) }
        let entry = VaultStore.catalogSnapshot().first { $0.name == name }
        var form = Form(name: name, note: entry?.note ?? "", kinds: Set(entry?.kinds ?? [VaultKind.guess(name)]))
        while let filled = ask(form, editing: name) {
            form = filled
            guard form.value != nil || form.keepValue else { continue }
            let kinds = form.kinds.isEmpty ? [VaultKind.guess(name)] : form.kinds
            return unlock(L("edit \(name) in the Vault", "sửa \(name) trong Két")) { [self] in store(name, form.value, form.note, kinds) }
        }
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

    private func store(_ name: String, _ value: String?, _ note: String, _ kinds: Set<VaultKind>) {
        let status = VaultStore.save(name, value: value, note: note, kinds: kinds)
        guard status == errSecSuccess else {
            return alert(L("Couldn't save to the Keychain", "Không lưu được vào Keychain"), L("Error code \(status). Try again, or open Keychain Access to check.", "Mã lỗi \(status). Thử lại, hoặc mở Keychain Access để kiểm tra."))
        }
        VaultStore.catalogUpsert(name: name, note: note, kinds: kinds)
        if let value {
            VaultMemory.keep(name, value)
            clip.forgetCopied(value)   // the value was most likely copied from somewhere: drop it from the history
        }
        onChange()
        onNotice(L("Saved \(name).", "Đã lưu \(name)."))
    }

    // MARK: Dialogs

    struct Form {
        var name = ""
        var note = ""
        /// Empty: guess from the name when saving.
        var kinds: Set<VaultKind> = []
        /// nil: nothing usable was given.
        var value: String?
        /// Editing with the value left empty: keep the stored one, change only the note and kind.
        var keepValue = false
    }

    /// The add/replace dialog. Keeps what was typed when it comes back after an error.
    /// "Dùng clipboard" takes the value from the clipboard: secure fields drop line breaks, keys and
    /// certificates do not.
    private func ask(_ form: Form, editing: String?) -> Form? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = editing.map { L("Edit \($0)", "Sửa \($0)") } ?? L("Add to the Vault", "Thêm vào Két")
        alert.informativeText = L("The value is stored in the macOS Keychain. Editing or deleting asks for Touch ID or the Mac password. A key chosen for translation is used and copied without asking again.", "Giá trị được cất trong Keychain của macOS. Sửa hay xoá thì hỏi Touch ID hoặc mật khẩu máy. Khóa đã chọn để dịch thì dùng và chép không cần hỏi lại.")

        let nameField = NSTextField(string: editing ?? form.name)
        nameField.placeholderString = L("e.g. GITHUB_TOKEN", "VD: GITHUB_TOKEN")
        nameField.isEnabled = editing == nil
        let valueField = NSSecureTextField(string: form.value ?? "")   // kept when the dialog comes back after an error
        valueField.placeholderString = editing == nil ? L("Paste the value, or click Use clipboard", "Dán giá trị, hoặc bấm Dùng clipboard") : L("Leave empty to keep the old value", "Để trống: giữ giá trị cũ")
        // Kinds: one checkbox each, several allowed. None ticked when saving → guessed from the name (GITHUB_TOKEN → Token).
        let boxes = VaultKind.allCases.map { kind -> NSButton in
            let b = NSButton(checkboxWithTitle: kind.label, target: nil, action: nil)
            b.state = form.kinds.contains(kind) ? .on : .off
            b.toolTip = kind.menuTitle
            return b
        }
        let kindGrid = NSGridView(views: [Array(boxes[0..<3]), Array(boxes[3..<6])])
        kindGrid.columnSpacing = 14
        kindGrid.rowSpacing = 4
        let noteField = NSTextField(string: form.note)
        noteField.placeholderString = L("Optional. e.g. repo read token, expires 03/2027", "Không bắt buộc. VD: token đọc repo, hết hạn 03/2027")
        for f in [nameField, valueField, noteField] as [NSView] { f.translatesAutoresizingMaskIntoConstraints = false }

        let stack = NSStackView(views: [label(L("Name", "Tên")), nameField, label(L("Type (pick several; leave empty to guess from the name)", "Loại (chọn được nhiều, bỏ trống thì tự nhận theo tên)")), kindGrid, label(L("Value", "Giá trị")), valueField, label(L("Note", "Ghi chú")), noteField])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.setCustomSpacing(10, after: nameField)
        stack.setCustomSpacing(10, after: kindGrid)
        stack.setCustomSpacing(10, after: valueField)
        stack.frame = NSRect(x: 0, y: 0, width: 340, height: 226)
        for f in [nameField, valueField, noteField] { f.widthAnchor.constraint(equalToConstant: 340).isActive = true }
        alert.accessoryView = stack
        alert.addButton(withTitle: L("Save", "Lưu"))
        alert.addButton(withTitle: L("Cancel", "Huỷ"))
        alert.addButton(withTitle: L("Use clipboard", "Dùng clipboard"))
        alert.window.initialFirstResponder = editing == nil ? nameField : valueField

        let response = alert.runModal()
        guard response != .alertSecondButtonReturn else { return nil }
        var out = Form(name: nameField.stringValue, note: noteField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                       kinds: Set(zip(VaultKind.allCases, boxes).filter { $0.1.state == .on }.map(\.0)))
        if response == .alertThirdButtonReturn {
            let text = NSPasteboard.general.string(forType: .string) ?? ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.alert(L("The clipboard is empty", "Clipboard đang trống"), L("Copy the value first (⌘C), then click Use clipboard.", "Chép giá trị trước (⌘C), rồi bấm Dùng clipboard."))
                return out
            }
            out.value = text.trimmingCharacters(in: .newlines)
        } else {
            let text = valueField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty && editing != nil { out.keepValue = true; return out }
            if text.isEmpty { self.alert(L("No value yet", "Chưa có giá trị"), L("Paste the value into the Value field, or click Use clipboard.", "Dán giá trị vào ô Giá trị, hoặc bấm Dùng clipboard.")); return out }
            out.value = text
        }
        return out
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        return l
    }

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

/// Page → app for the Két tab: "list" → entries; {copy|edit|remove: name}, {add: true} → entries now,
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
