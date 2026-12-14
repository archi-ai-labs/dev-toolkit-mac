import Foundation
import NaturalLanguage

/// Whether a selection that decoded is also worth offering "Translate" for, and which text to translate.
/// Decided on this Mac only (NaturalLanguage): nothing is sent anywhere until the user presses Translate.
enum TranslateOffer {
    static let minWords = 2
    static let minConfidence = 0.5
    static let maxCharacters = 2_000

    /// The text to translate, or nil when neither the decoded value nor the selection reads as prose in another
    /// language. The decoded value comes first: Base64 or a URL-encoded string that decodes to a sentence is
    /// worth translating, its encoded form is not.
    static func text(source: String, decoded: String?, target: String) -> String? {
        for candidate in [decoded, source].compactMap({ $0 }) where translatable(candidate, target: target) {
            return candidate
        }
        return nil
    }

    /// At least two words of letters, one language recognised with confidence, and not already `target`
    /// (a TranslateLang raw value such as "vi" or "en").
    static func translatable(_ text: String, target: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= maxCharacters else { return false }
        let words = s.split(whereSeparator: { $0.isWhitespace }).filter { word in
            word.count >= 2 && word.filter(\.isLetter).count * 2 >= word.count && !word.contains(where: { "/\\_=<>{}[]$@#".contains($0) })
        }
        // Chinese, Japanese and Thai do not put spaces between words: count letters instead.
        let unspaced = s.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) || (0x0E00...0x0E7F).contains($0.value) }
        guard words.count >= minWords || (unspaced && s.filter(\.isLetter).count >= 4) else { return false }
        guard let language = dominant(s) else { return false }
        return !language.hasPrefix(target)
    }

    /// The recognised language code ("en", "vi", "zh-Hans"…), or nil when the guess is weak.
    static func dominant(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(maxCharacters)))
        guard let (lang, confidence) = recognizer.languageHypotheses(withMaximum: 1).max(by: { $0.value < $1.value }),
              confidence >= minConfidence else { return nil }
        return lang.rawValue
    }
}
