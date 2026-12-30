import CryptoKit
import Foundation
import Security
import Synchronization

// The passwords of servers. Each is an item of its own in the login keychain, and nowhere else: not in terminal.json, the history, a log,
// a command line or the environment.
//
// What is in an item is sealed once more, with a key in this Mac's Secure Enclave that works only while the Mac is unlocked: an item
// in a backup or on another Mac is of no use. (The keychain's own "this device only" needs an Apple team ID, which this app has not.)
// The place it is for is sealed in with it: whoever rewrites terminal.json does not get it sent anywhere else.
//
// The keychain knows this app by the exact build. After an update it does not let the new one read what the old one kept, and would ask for
// the Mac's password for every single item. It is never let to: `second` has a copy that opens with one Touch ID or the Mac's password, and
// everything is kept anew by the new build then. Without that copy the server's question goes to the person, as if nothing were kept.

enum TermSafe {
    /// One for each app: a trial copy has its own.
    nonisolated(unsafe) static var service = (Bundle.main.bundleIdentifier ?? "local.devtools.unnamed") + ".terminal"
    /// Tests only: a keychain file of their own.
    nonisolated(unsafe) static var file: SecKeychain?
    struct Second { var seal: (_ id: String, _ value: String, _ stamp: Int) -> Void, open: (_ id: String, _ stamp: Int) -> String?, forget: (_ id: String) -> Void }
    nonisolated(unsafe) static var second: Second?
    /// Reading may wait for a finger: never on the main thread.
    static let queue = DispatchQueue(label: "term.safe", qos: .userInitiated)

    /// `elsewhere`: it is for another place than this one.
    enum Found: Equatable { case value([UInt8]), none, elsewhere, locked }

    // MARK: Items

    private struct Item { var account: String, number: Int, stamp: Int }
    private static let gone = Data("gone".utf8)
    private static func base(_ account: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let account { q[kSecAttrAccount as String] = account }
        if let file { q[kSecMatchSearchList as String] = [file] }
        return q
    }
    /// An item another build made cannot be removed by this one, so what is kept next gets a number; the highest one counts.
    private static func items(_ id: String? = nil, blank: Bool = false) -> [Item] {
        var q = base(), found: CFTypeRef?
        q[kSecReturnAttributes as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitAll
        guard KeychainQuiet.run({ SecItemCopyMatching(q as CFDictionary, &found) }) == errSecSuccess, let rows = found as? [[String: Any]] else { return [] }
        return rows.compactMap { r in
            guard let a = r[kSecAttrAccount as String] as? String, blank || r[kSecAttrGeneric as String] as? Data != gone else { return nil }
            let (name, n) = split(a)
            guard id == nil || name == id else { return nil }
            return Item(account: a, number: n, stamp: Int((r[kSecAttrModificationDate as String] as? Date)?.timeIntervalSince1970 ?? 0))
        }.sorted { $0.number > $1.number }
    }
    private static func split(_ account: String) -> (id: String, number: Int) {
        guard let i = account.lastIndex(of: " "), let n = Int(account[account.index(after: i)...]) else { return (account, 1) }
        return (String(account[..<i]), n)
    }

    /// There is a password for it. Needs no unlocking.
    static func has(_ id: String) -> Bool { !items(id).isEmpty }

    static func kept() -> Set<String> { Set(items().map { split($0.account).id }) }

    /// Keeps it in place of the one before. False: the keychain is locked or refused, and the old one is as it was.
    static func keep(_ id: String, _ password: [UInt8], place: String, said: String? = nil) -> Bool {
        var plain = Data(place.utf8 + [0] + (said ?? "").utf8 + [0] + password)
        defer { plain.resetBytes(in: 0..<plain.count) }
        guard let sealed = seal(plain, id), let account = put(id, sealed) else { return false }
        if let second, let i = items(id).first(where: { $0.account == account }) { second.seal(account, plain.base64EncodedString(), i.stamp) }
        fresh(id)
        return true
    }
    private static func put(_ id: String, _ sealed: Data) -> String? {
        let old = items(id, blank: true), n = (old.first?.number ?? 0) + 1, account = n == 1 ? id : "\(id) \(n)"
        var q = base(account)
        q[kSecMatchSearchList as String] = nil
        if let file { q[kSecUseKeychain as String] = file }
        q[kSecValueData as String] = sealed
        q[kSecAttrLabel as String] = "Dev Buddy · Terminal"
        q[kSecAttrSynchronizable as String] = false
        guard KeychainQuiet.run({ SecItemAdd(q as CFDictionary, nil) }) == errSecSuccess else { return nil }
        old.forEach(drop)
        return account
    }
    /// Another build's item stays as an empty shell: its contents can be written over, and are.
    private static func drop(_ i: Item) {
        second?.forget(i.account)
        KeychainQuiet.run {
            guard SecItemDelete(base(i.account) as CFDictionary) != errSecSuccess else { return }
            _ = SecItemUpdate(base(i.account) as CFDictionary, [kSecValueData as String: Data(), kSecAttrGeneric as String: gone] as CFDictionary)
        }
    }

    /// The password, if it is for this place. `said`: where ssh itself says it is signing in; `same`: that is what the form has.
    static func read(_ id: String, place: String, said: String, same: Bool) -> Found {
        guard let i = items(id).first else { return .none }
        var raw: Data?
        switch data(i.account) {
        case .some(let d): raw = unseal(d, id)
        case nil:
            guard isOpen else { return .locked }
            if let old = second?.open(i.account, i.stamp), let d = Data(base64Encoded: old) { raw = d; takeOver(id, d) }
        }
        guard var plain = raw else { return .locked }
        defer { plain.resetBytes(in: 0..<plain.count) }
        let parts = plain.split(separator: 0, maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return .locked }
        let forSaid = String(decoding: parts[1], as: UTF8.self)
        guard String(decoding: parts[0], as: UTF8.self) == place, forSaid.isEmpty ? same : forSaid == said else { return .elsewhere }
        return .value(Array(parts[2]))
    }
    private static func data(_ account: String) -> Data? {
        var q = base(account), found: CFTypeRef?
        q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        return KeychainQuiet.run { SecItemCopyMatching(q as CFDictionary, &found) } == errSecSuccess ? found as? Data : nil
    }
    private static var isOpen: Bool { var s = SecKeychainStatus(); return SecKeychainGetStatus(file, &s) == errSecSuccess && s & 1 != 0 }
    /// The person has just let this build in: everything the last one kept is kept anew, so that they are not asked again.
    private static func takeOver(_ id: String, _ plain: Data) {
        func anew(_ id: String, _ d: Data) {
            guard let sealed = seal(d, id), let account = put(id, sealed), let i = items(id).first(where: { $0.account == account }) else { return }
            second?.seal(account, d.base64EncodedString(), i.stamp)
        }
        anew(id, plain)
        for i in items() where split(i.account).id != id && data(i.account) == nil {
            if let old = second?.open(i.account, i.stamp), var d = Data(base64Encoded: old) { anew(split(i.account).id, d); d.resetBytes(in: 0..<d.count) }
        }
    }

    /// Removes it. The answer is what it takes to put it back, still sealed; nil: there is no way back.
    struct Gone { fileprivate var id: String, sealed: Data }
    @discardableResult
    static func remove(_ id: String) -> Gone? {
        let all = items(id), sealed = all.first.flatMap { data($0.account) }
        all.forEach(drop)
        fresh(id)
        return sealed.map { Gone(id: id, sealed: $0) }
    }
    static func restore(_ g: Gone) -> Bool {
        guard let account = put(g.id, g.sealed) else { return false }
        if let second, var plain = unseal(g.sealed, g.id), let i = items(g.id).first(where: { $0.account == account }) { second.seal(account, plain.base64EncodedString(), i.stamp); plain.resetBytes(in: 0..<plain.count) }
        return true
    }

    // MARK: What the server did not take

    /// It is not sent again until it is changed, or the app is opened anew: some servers shut out who is wrong too often.
    private static let wrong = Mutex(Set<String>())
    static func refuse(_ id: String) { wrong.withLock { _ = $0.insert(id) } }
    static func isRefused(_ id: String) -> Bool { wrong.withLock { $0.contains(id) } }
    private static func fresh(_ id: String) { wrong.withLock { _ = $0.remove(id) } }

    // MARK: The seal

    private struct Box: Codable { var key: Data?, sender: Data?, box: Data }
    /// Tests only: as on a Mac without a Secure Enclave, where the keychain alone has to do.
    nonisolated(unsafe) static var hasEnclave = SecureEnclave.isAvailable
    private static func seal(_ plain: Data, _ id: String) -> Data? {
        guard hasEnclave else { return try? JSONEncoder().encode(Box(key: nil, sender: nil, box: plain)) }
        guard let rule = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .privateKeyUsage, nil) else { return nil }
        do {
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: rule), sender = P256.KeyAgreement.PrivateKey()
            let secret = symmetric(try sender.sharedSecretFromKeyAgreement(with: key.publicKey), id)
            guard let box = try AES.GCM.seal(plain, using: secret, authenticating: Data(id.utf8)).combined else { return nil }
            return try JSONEncoder().encode(Box(key: key.dataRepresentation, sender: sender.publicKey.rawRepresentation, box: box))
        } catch { return nil }
    }
    private static func unseal(_ data: Data, _ id: String) -> Data? {
        guard let b = try? JSONDecoder().decode(Box.self, from: data) else { return nil }
        guard let key = b.key, let sender = b.sender else { return hasEnclave ? nil : b.box }
        do {
            let own = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: key)
            let secret = symmetric(try own.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(rawRepresentation: sender)), id)
            return try AES.GCM.open(AES.GCM.SealedBox(combined: b.box), using: secret, authenticating: Data(id.utf8))
        } catch { return nil }
    }
    private static func symmetric(_ s: SharedSecret, _ id: String) -> SymmetricKey {
        s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("Dev Buddy terminal".utf8), sharedInfo: Data(id.utf8), outputByteCount: 32)
    }
}
