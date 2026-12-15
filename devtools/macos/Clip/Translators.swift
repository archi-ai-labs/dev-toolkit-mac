import Foundation
import NaturalLanguage
import Security
import Translation

/// Source can be auto-detected. Target is always a real language. Names shown in the UI follow the app language;
/// `englishName` is what the model prompt uses, so a rebuild of the prompt does not depend on the UI language.
enum TranslateLang: String, CaseIterable {
    case auto, vi, en, ja, ko, zh, fr, de, es, th, id, ru

    var name: String {
        switch self {
        case .auto: return L("Detect", "Tự nhận")
        case .vi: return L("Vietnamese", "Tiếng Việt")
        case .en: return L("English", "Tiếng Anh")
        case .ja: return L("Japanese", "Tiếng Nhật")
        case .ko: return L("Korean", "Tiếng Hàn")
        case .zh: return L("Chinese", "Tiếng Trung")
        case .fr: return L("French", "Tiếng Pháp")
        case .de: return L("German", "Tiếng Đức")
        case .es: return L("Spanish", "Tiếng Tây Ban Nha")
        case .th: return L("Thai", "Tiếng Thái")
        case .id: return L("Indonesian", "Tiếng Indonesia")
        case .ru: return L("Russian", "Tiếng Nga")
        }
    }

    var englishName: String {
        switch self {
        case .auto: return "the source language"
        case .vi: return "Vietnamese"
        case .en: return "English"
        case .ja: return "Japanese"
        case .ko: return "Korean"
        case .zh: return "Chinese"
        case .fr: return "French"
        case .de: return "German"
        case .es: return "Spanish"
        case .th: return "Thai"
        case .id: return "Indonesian"
        case .ru: return "Russian"
        }
    }

    /// BCP-47 id for Apple Translation. Auto is resolved before this is used.
    var appleID: String {
        switch self {
        case .auto: return "en"
        case .zh: return "zh-Hans"
        default: return rawValue
        }
    }

    var speech: String {
        switch self {
        case .auto, .en: return "en-US"
        case .vi: return "vi-VN"
        case .ja: return "ja-JP"
        case .ko: return "ko-KR"
        case .zh: return "zh-CN"
        case .fr: return "fr-FR"
        case .de: return "de-DE"
        case .es: return "es-ES"
        case .th: return "th-TH"
        case .id: return "id-ID"
        case .ru: return "ru-RU"
        }
    }

    /// `preference` wins unless it is auto. A weak or unknown detection falls back to English.
    static func resolve(_ text: String, preference: TranslateLang) -> TranslateLang {
        if preference != .auto { return preference }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2_000)))
        let ranked = recognizer.languageHypotheses(withMaximum: 1)
        guard let (lang, confidence) = ranked.max(by: { $0.value < $1.value }), confidence >= 0.35,
              let mapped = from(nl: lang) else { return .en }
        return mapped
    }

    private static func from(nl: NLLanguage) -> TranslateLang? {
        switch nl {
        case .vietnamese: return .vi
        case .english: return .en
        case .japanese: return .ja
        case .korean: return .ko
        case .simplifiedChinese, .traditionalChinese: return .zh
        case .french: return .fr
        case .german: return .de
        case .spanish: return .es
        case .thai: return .th
        case .indonesian: return .id
        case .russian: return .ru
        default: return nil
        }
    }
}

enum TranslateEngine: String {
    case apple       // on-device, nothing leaves the Mac
    case haiku       // Claude Haiku: the selected text is sent to Anthropic
    case openrouter  // openrouter/free: the selected text is sent to OpenRouter

    var label: String {
        switch self {
        case .apple: return L("Apple · offline, stays on this Mac", "Apple · offline, không rời máy")
        case .haiku: return L("Claude Haiku · local port, then Anthropic", "Claude Haiku · cổng local, rồi Anthropic")
        case .openrouter: return L("OpenRouter free · local port, then OpenRouter", "OpenRouter free · cổng local, rồi OpenRouter")
        }
    }

    /// Short name on the chooser and on each result card.
    var chip: String {
        switch self {
        case .apple: return "Apple"
        case .haiku: return "Haiku"
        case .openrouter: return "OpenRouter"
        }
    }

    static let order: [TranslateEngine] = [.apple, .haiku, .openrouter]

    /// Segment index in the translate panel. Apple is first.
    var segment: Int {
        switch self {
        case .apple: return 0
        case .haiku: return 1
        case .openrouter: return 2
        }
    }

    static func from(segment: Int) -> TranslateEngine {
        switch segment {
        case 1: return .haiku
        case 2: return .openrouter
        default: return .apple
        }
    }
}

/// One model's result for the sentence on screen. `loading` means that card is still waiting.
struct TranslateSlot {
    var engine: TranslateEngine
    var text: String?
    var terms: [HaikuAPI.Term]
    var error: String?
    var loading: Bool
}

/// Which Vault item holds the API key for a cloud engine. The name only: the secret stays in the keychain.
enum VaultKeyChoice {
    static func name(for engine: TranslateEngine) -> String? {
        let stored = UserDefaults.standard.string(forKey: key(engine)) ?? ""
        return stored.isEmpty ? nil : stored
    }

    static func save(_ name: String?, for engine: TranslateEngine) {
        UserDefaults.standard.set(name ?? "", forKey: key(engine))
    }

    private static func key(_ engine: TranslateEngine) -> String { "clip.vaultKey." + engine.rawValue }
}

struct TranslateError: Error {
    let message: String
}

/// Apple Translation framework, on-device: nothing leaves the Mac. One session per language pair.
@MainActor
final class AppleTranslator {
    private var session: TranslationSession?
    private var sessionPair = ""

    func translate(_ text: String, from: TranslateLang, to: TranslateLang) async throws -> String {
        let source = Locale.Language(identifier: from.appleID)
        let target = Locale.Language(identifier: to.appleID)
        let status = await LanguageAvailability().status(from: source, to: target)
        guard status == .installed else {
            throw TranslateError(message: L("The \(from.englishName) → \(to.englishName) language pack isn't on this Mac. Download it in System Settings › General › Language & Region › Translation Languages.", "Chưa có gói dịch \(from.name) → \(to.name) trên máy. Tải trong Cài đặt hệ thống › Cài đặt chung › Ngôn ngữ & Vùng › Ngôn ngữ dịch."))
        }
        let pair = from.appleID + ">" + to.appleID
        if sessionPair != pair { session = nil; sessionPair = pair }
        let session = self.session ?? TranslationSession(installedSource: source, target: target)
        self.session = session
        do {
            return try await session.translate(text).targetText
        } catch {
            self.session = nil
            throw TranslateError(message: L("Apple couldn't translate: \(error.localizedDescription)", "Apple không dịch được: \(error.localizedDescription)"))
        }
    }
}

/// Sends the selected text (and only that) to the local AI port, which calls Anthropic.
/// Ephemeral session: no cache, no cookies. The clipboard history is never part of a request.
@MainActor
final class HaikuClient {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 130
        return URLSession(configuration: config)
    }()

    /// The translation, plus notes on hard terms when the model added any.
    /// The text goes to the local AI port; that port calls Anthropic with the key.
    func translate(_ text: String, apiKey: @escaping () async throws -> String, from: TranslateLang, to: TranslateLang) async throws -> (translation: String, terms: [HaikuAPI.Term]) {
        try await translateViaPort(session: session, provider: AiProxyAPI.claudeProvider, model: HaikuAPI.model, text: text, apiKey: apiKey,
                                    prompt: HaikuAPI.prompt(from: from.englishName, to: to.englishName))
    }
}

/// Sends the selected text (and only that) to the local AI port, which calls OpenRouter. Ephemeral session, same as Haiku.
@MainActor
final class OpenRouterClient {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 130
        return URLSession(configuration: config)
    }()

    func translate(_ text: String, apiKey: @escaping () async throws -> String, from: TranslateLang, to: TranslateLang) async throws -> (translation: String, terms: [HaikuAPI.Term]) {
        try await translateViaPort(session: session, provider: AiProxyAPI.openRouterProvider, model: OpenRouterAPI.model, text: text, apiKey: apiKey,
                                    prompt: HaikuAPI.prompt(from: from.englishName, to: to.englishName))
    }
}

/// One path for both cloud engines: chat with the local port, which keeps the vendor key in memory.
/// Only when the port answers 401 (no key, e.g. NOW restarted) is the key read and handed over, then the chat
/// is sent once more. So a rebuilt app does not touch the Keychain while NOW still holds the key.
/// A connection failure means NOW is not listening — the vendor has not been contacted yet.
private func translateViaPort(session: URLSession, provider: String, model: String, text: String, apiKey: () async throws -> String, prompt: String) async throws -> (translation: String, terms: [HaikuAPI.Term]) {
    guard text.count <= HaikuAPI.maxInputCharacters else {
        throw TranslateError(message: L("The text is too long (> \(HaikuAPI.maxInputCharacters) characters).", "Đoạn text quá dài (> \(HaikuAPI.maxInputCharacters) ký tự)."))
    }
    let base = NowClient.base
    do {
        let request = try AiProxyAPI.makeChatRequest(base: base, model: model, text: text, prompt: prompt)
        var (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            let keyRequest = try AiProxyAPI.makeKeyRequest(base: base, provider: provider, apiKey: try await apiKey())
            _ = try? await session.data(for: keyRequest)
            (data, response) = try await session.data(for: request)
        }
        switch AiProxyAPI.parse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data) {
        case .translated(let reply):
            switch HaikuAPI.decode(reply) {
            case .ready(let translation, let terms): return (translation, terms)
            case .unreadable:
                throw TranslateError(message: L("The model did not return the translation as JSON.", "Model không trả bản dịch đúng dạng JSON."))
            }
        case .failed(let message): throw TranslateError(message: message)
        }
    } catch let error as TranslateError {
        throw error
    } catch {
        guard AppControl.serverOn else {
            throw TranslateError(message: L("Cloud translation goes through the NOW server, which is off. Turn it on in Settings › General.", "Dịch qua mạng cần server NOW, mà server đang tắt. Bật ở Cài đặt › Chung."))
        }
        throw TranslateError(message: L("The local AI port isn't answering. NOW has to be running on this Mac.", "Cổng AI local không trả lời. NOW phải đang chạy trên máy này."))
    }
}

/// The Anthropic API key lives in the macOS Keychain, never in files or UserDefaults.
enum KeyStore {
    static let defaultAccount = "anthropic-api-key"

    private static func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.clipstack",  // same item the standalone ClipStack used
            kSecAttrAccount as String: account,
        ]
    }

    static func read(account: String = defaultAccount) -> String? {
        KeychainTrust.readSecret(base(account))
    }

    /// The last key read this run. Later translations do not touch the Keychain again.
    private static let gate = DispatchQueue(label: "local.devtools.keystore")
    private static var session: String?
    private static var sessionLoaded = false

    static func sessionRead(account: String = defaultAccount) -> String? {
        if account != defaultAccount { return nonempty(read(account: account)) }
        return gate.sync {
            if sessionLoaded { return session }
            sessionLoaded = true
            session = nonempty(read(account: account))
            return session
        }
    }

    static func remember(_ key: String) {
        gate.sync {
            session = key
            sessionLoaded = true
            present = true
        }
    }

    private static func nonempty(_ key: String?) -> String? {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    static func save(_ key: String, account: String = defaultAccount) -> Bool {
        delete(account: account)
        var item = base(account)
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrLabel as String] = "Dev Tools · \(account)"   // the name Keychain Access and macOS prompts show
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        if let access = KeychainTrust.access() { item[kSecAttrAccess as String] = access }
        let ok = SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        if ok { KeychainTrust.sealed(base(account), key) }
        if ok, account == defaultAccount { remember(key) }
        return ok
    }

    static func delete(account: String = defaultAccount) {
        SecItemDelete(base(account) as CFDictionary)
        KeychainTrust.forget(base(account))
        if account == defaultAccount {
            gate.sync {
                present = false
                session = nil
                sessionLoaded = true
            }
        }
    }

    /// Existence check without decrypting the secret.
    static func hasKey(account: String = defaultAccount) -> Bool {
        SecItemCopyMatching(base(account) as CFDictionary, nil) == errSecSuccess
    }

    /// Last answer from `hasKey`, filled off the main thread. The panel reads this.
    private(set) static var present = false

    /// Presence only, nothing decrypted: a launch right after a rebuild must not bring up the Keychain dialog.
    static func preloadPresence(done: @escaping @MainActor () -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let value = hasKey()
            DispatchQueue.main.async {
                present = value
                done()
            }
        }
    }
}
