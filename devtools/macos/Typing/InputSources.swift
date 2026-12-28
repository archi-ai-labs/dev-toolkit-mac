import Carbon.HIToolbox
import Foundation

/// macOS's keyboard sources (Text Input Services). Main thread only. Needs no permission.
///
/// Selecting an input method from the background was measured on macOS 27.3.1 with Apple's Simple Telex, in a window that had just
/// opened: it takes hold within about 0.1 to 0.3 seconds, without the temporary window other tools open to force it.
@MainActor
enum InputSources {
    static func all() -> [KeySource] { list([kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!]).compactMap(read) }

    static func current() -> String { TISCopyCurrentKeyboardInputSource().map { string($0.takeRetainedValue(), kTISPropertyInputSourceID) } ?? "" }

    @discardableResult
    static func select(_ id: String) -> Bool {
        guard let source = list([kTISPropertyInputSourceID: id]).first else { return false }
        return TISSelectInputSource(source) == noErr
    }

    /// A password field has the keyboard, or an app keeps it secure.
    static var secure: Bool { IsSecureEventInputEnabled() }

    /// "Automatically switch to a document's input source" in the Keyboard settings: macOS then changes sources itself.
    static var perDocument: Bool {
        let all = CFPreferencesCopyAppValue("AppleGlobalTextInputProperties" as CFString, "com.apple.HIToolbox" as CFString) as? [String: Any]
        return (all?["TextInputGlobalPropertyPerContextInput"] as? Int ?? 0) != 0
    }

    static let changed = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)

    private static func list(_ filter: [CFString: Any]) -> [TISInputSource] {
        TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func value(_ s: TISInputSource, _ key: CFString) -> AnyObject? {
        TISGetInputSourceProperty(s, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
    }
    private static func string(_ s: TISInputSource, _ key: CFString) -> String { value(s, key) as? String ?? "" }

    /// Nil for what can't be selected itself, such as the Vietnamese input method as a whole beside its Simple Telex.
    private static func read(_ s: TISInputSource) -> KeySource? {
        guard value(s, kTISPropertyInputSourceIsSelectCapable) as? Bool == true else { return nil }
        let langs = value(s, kTISPropertyInputSourceLanguages) as? [String] ?? []
        let layout = string(s, kTISPropertyInputSourceType) == kTISTypeKeyboardLayout as String
        return KeySource(id: string(s, kTISPropertyInputSourceID), name: string(s, kTISPropertyLocalizedName), lang: langs.first ?? "",
                         plain: layout && value(s, kTISPropertyInputSourceIsASCIICapable) as? Bool == true)
    }
}
