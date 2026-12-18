import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Reading this app's login-keychain items without the "enter the login keychain password" dialog.
///
/// The keychain remembers the exact build (its cdhash) that made an item, because this app has no Team ID. After every
/// update macOS therefore asks for the password again, once per item, and offers no Touch ID. So each key also has a
/// sealed copy that only this Mac's Secure Enclave opens, after Touch ID or the Mac password:
///   1. the keychain item, when it opens silently (made or allowed by this build);
///   2. the sealed copy, with one Touch ID for all keys read together;
///   3. the keychain's own dialog: only a key that has no sealed copy yet, so once per key.
/// An item made by an older build is only ever read. Changing or deleting it would bring up the same dialog. The
/// keychain item stays the original: it moves to a new Mac, the sealed copy does not.
enum KeychainTrust {
    static func access() -> SecAccess? {
        var app: SecTrustedApplication?
        guard SecTrustedApplicationCreateFromPath(nil, &app) == errSecSuccess, let app else { return nil }
        var access: SecAccess?
        guard SecAccessCreate("Dev Tools" as CFString, [app] as CFArray, &access) == errSecSuccess else { return nil }
        return access
    }

    /// `quiet`: only what opens without Touch ID or a dialog (step 1); for reads nobody clicked for, such as at launch.
    static func readSecret(_ item: [String: Any], quiet: Bool = false) -> String? {
        let silent = copy(item, asking: false)
        if silent.status == errSecItemNotFound { return nil }
        if silent.status == errSecSuccess {
            if let value = silent.value, !SealedKeys.has(id(item), stamp: stamp(item)) { SealedKeys.seal(id(item), value, stamp: stamp(item)) }
            return silent.value
        }
        if quiet { return nil }
        switch SealedKeys.open(id(item), stamp: stamp(item)) {
        case .value(let value): return value
        case .refused: return nil   // said no to Touch ID: do not follow up with a password dialog
        case .none: break
        }
        guard let value = copy(item, asking: true).value else { return nil }
        SealedKeys.seal(id(item), value, stamp: stamp(item))
        return value
    }

    /// The app just stored this value itself.
    static func sealed(_ item: [String: Any], _ value: String) { SealedKeys.seal(id(item), value, stamp: stamp(item)) }

    static func forget(_ item: [String: Any]) { SealedKeys.forget(id(item)) }

    /// The note or kind changed, not the value: the sealed copy still holds.
    static func keepingSeal(_ item: [String: Any], _ change: () -> OSStatus) -> OSStatus {
        let fresh = SealedKeys.has(id(item), stamp: stamp(item)), status = change()
        if fresh, status == errSecSuccess { SealedKeys.restamp(id(item), stamp(item)) }
        return status
    }

    private static let lock = NSLock()
    private static func id(_ item: [String: Any]) -> String {
        "\(item[kSecAttrService as String] ?? "")|\(item[kSecAttrAccount as String] ?? "")"
    }
    /// When the item last changed. A sealed copy from another time is ignored: someone edited the item elsewhere.
    private static func stamp(_ item: [String: Any]) -> Int {
        var q = item
        q[kSecReturnAttributes as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess,
              let date = (found as? [String: Any])?[kSecAttrModificationDate as String] as? Date else { return 0 }
        return Int(date.timeIntervalSince1970)
    }

    private static func copy(_ item: [String: Any], asking: Bool) -> (value: String?, status: OSStatus) {
        var q = item
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status: OSStatus = lock.withLock {
            // The login keychain ignores kSecUseAuthenticationUISkip; this switch is the one it follows.
            SecKeychainSetUserInteractionAllowed(asking)
            defer { SecKeychainSetUserInteractionAllowed(true) }
            return SecItemCopyMatching(q as CFDictionary, &result)
        }
        guard status == errSecSuccess, let data = result as? Data else { return (nil, status == errSecSuccess ? errSecDecode : status) }
        return (String(data: data, encoding: .utf8), status)
    }
}

/// Copies of the keys, each encrypted to a key inside this Mac's Secure Enclave that works only after Touch ID or the
/// Mac password. The file alone is useless, also to other apps and on another Mac.
enum SealedKeys {
    enum Opened { case value(String), refused, none }
    private struct Record: Codable { var sender: Data, box: Data, stamp: Int }
    private struct Book: Codable { var key: Data, items: [String: Record] }

    /// Tests only: another file, and a key that does not wait for a finger.
    nonisolated(unsafe) static var fileURL = PublicVault.fileURL.deletingLastPathComponent().appendingPathComponent("sealed-keys.json")
    nonisolated(unsafe) static var asksPerson = true

    private static let lock = NSRecursiveLock()
    nonisolated(unsafe) private static var allowed: (context: LAContext, at: Date)?
    nonisolated(unsafe) private static var refusedAt = Date.distantPast
    /// Keys read together (a launch after an update) need one answer, not one each.
    private static let sameAnswer: TimeInterval = 10

    static func has(_ id: String, stamp: Int) -> Bool { lock.withLock { load()?.items[id]?.stamp == stamp } }

    static func seal(_ id: String, _ value: String, stamp: Int) {
        guard SecureEnclave.isAvailable, stamp > 0 else { return }
        lock.withLock {
            do {
                var book = load() ?? Book(key: Data(), items: [:])
                var key = try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: book.key)
                if key == nil {   // the first one, or a file that came from another Mac
                    guard let rule = rule() else { return }
                    let made = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: rule)
                    book = Book(key: made.dataRepresentation, items: [:])
                    key = made
                }
                guard let key else { return }
                let sender = P256.KeyAgreement.PrivateKey()
                let secret = try sender.sharedSecretFromKeyAgreement(with: key.publicKey)
                guard let box = try AES.GCM.seal(Data(value.utf8), using: symmetric(secret, id), authenticating: Data(id.utf8)).combined else { return }
                book.items[id] = Record(sender: sender.publicKey.rawRepresentation, box: box, stamp: stamp)
                try save(book)
            } catch { NSLog("sealed keys: %@", "\(error)") }   // never the value
        }
    }

    static func open(_ id: String, stamp: Int) -> Opened {
        lock.withLock {
            guard let book = load(), let record = book.items[id], record.stamp == stamp else { return .none }
            if Date().timeIntervalSince(refusedAt) < sameAnswer { return .refused }
            let context: LAContext
            if let allowed, Date().timeIntervalSince(allowed.at) < sameAnswer { context = allowed.context } else {
                context = LAContext()
                context.localizedCancelTitle = L("Cancel", "Huỷ")
                context.localizedReason = reason
                if asksPerson {
                    guard let rule = rule() else { return .none }
                    let done = DispatchSemaphore(value: 0)
                    nonisolated(unsafe) var answer = false, problem: Error?
                    context.evaluateAccessControl(rule, operation: .useKeyKeyExchange, localizedReason: reason) { answer = $0; problem = $1; done.signal() }
                    done.wait()
                    if !answer {
                        let code = (problem as? LAError)?.code
                        if code == .passcodeNotSet || code == .notInteractive { return .none }
                        refusedAt = Date()
                        return .refused
                    }
                }
                allowed = (context, Date())
            }
            do {
                let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: book.key, authenticationContext: context)
                let secret = try key.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(rawRepresentation: record.sender))
                let data = try AES.GCM.open(AES.GCM.SealedBox(combined: record.box), using: symmetric(secret, id), authenticating: Data(id.utf8))
                return String(data: data, encoding: .utf8).map(Opened.value) ?? .none
            } catch {
                NSLog("sealed keys: %@", "\(error)")
                return .none
            }
        }
    }

    /// The Vault just asked for Touch ID itself: reading the key right after must not ask a second time.
    static func justAllowed(_ context: LAContext) { lock.withLock { allowed = (context, Date()) } }

    static func restamp(_ id: String, _ stamp: Int) {
        lock.withLock { if var book = load(), book.items[id] != nil { book.items[id]?.stamp = stamp; try? save(book) } }
    }
    static func forget(_ id: String) {
        lock.withLock { if var book = load(), book.items.removeValue(forKey: id) != nil { try? save(book) } }
    }

    private static var reason: String { L("use the API keys you saved", "dùng các khoá API bạn đã lưu") }
    private static func rule() -> SecAccessControl? {
        SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, asksPerson ? [.privateKeyUsage, .userPresence] : [.privateKeyUsage], nil)
    }
    private static func symmetric(_ secret: SharedSecret, _ id: String) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("Dev Tools sealed key".utf8), sharedInfo: Data(id.utf8), outputByteCount: 32)
    }
    private static func load() -> Book? { (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(Book.self, from: $0) } }
    private static func save(_ book: Book) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(book).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
