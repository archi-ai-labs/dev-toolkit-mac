import AppKit
import Carbon.HIToolbox
import Foundation

/// One global shortcut. `mods` is a Carbon modifier mask (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
/// `code` is the KeyboardEvent.code the page matches for the command bar. `symbol` is the modifier glyphs
/// the clipboard bezel shows while the key is held.
struct HotkeyBinding: Equatable {
    var keyCode: UInt32
    var carbonMods: UInt32
    var code: String
    var label: String
    var symbol: String

    var nsMods: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbonMods & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbonMods & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if carbonMods & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbonMods & UInt32(controlKey) != 0 { flags.insert(.control) }
        return flags
    }

    func json() -> [String: Any] {
        ["keyCode": keyCode, "mods": carbonMods, "code": code, "label": label, "symbol": symbol]
    }
}

/// The shortcuts the panel can edit. Missing keys fall back to the defaults, so a reset is a deletion.
enum HotkeyPrefs {
    static let storageKey = "dt.hotkeys"
    static let open = "open"
    static let clip = "clip"
    static let translate = "translate"
    static let palette = "palette"
    static let speak = "speak"
    /// Sends the files selected in Finder to another Dev Buddy (while the buddy is on).
    static let send = "send"
    /// Dev Buddy's own terminal, from any app.
    static let terminal = "terminal"
    static let ids = [open, terminal, clip, translate, palette, speak, send]

    /// Tests put their own store here.
    nonisolated(unsafe) static var defaults = UserDefaults.standard
    /// The ones that can be switched off. Off for somebody new: the button after ⌘C does their work, and nobody remembers four
    /// chords. For somebody who had Dev Buddy before, they stay on until switched off.
    static let optional = [open, translate, speak, send]
    /// All with a switch. The terminal has nothing to do with the card, so "switch off four" leaves it alone.
    static let switchable = optional + [terminal]
    static let offKey = "dt.hotkeys.off"
    static func isOn(_ id: String) -> Bool { !switchable.contains(id) || !(defaults.stringArray(forKey: offKey) ?? []).contains(id) }
    static func set(_ id: String, on: Bool) {
        guard switchable.contains(id) else { return }
        var off = Set(defaults.stringArray(forKey: offKey) ?? [])
        if on { off.remove(id) } else { off.insert(id) }
        defaults.set(off.sorted(), forKey: offKey)
    }
    /// The very first launch.
    static func startQuiet() { defaults.set(switchable.sorted(), forKey: offKey) }

    static let openDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_T), carbonMods: UInt32(controlKey | optionKey), code: "KeyT", label: "⌃⌥T", symbol: "⌃⌥")
    static let clipDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_V), carbonMods: UInt32(cmdKey | shiftKey), code: "KeyV", label: "⌘⇧V", symbol: "⌘⇧")
    static let translateDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_T), carbonMods: UInt32(controlKey | shiftKey), code: "KeyT", label: "⌃⇧T T", symbol: "⌃⇧")
    static let speakDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_S), carbonMods: UInt32(controlKey | shiftKey), code: "KeyS", label: "⌃⇧S", symbol: "⌃⇧")
    static let sendDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_F), carbonMods: UInt32(controlKey | shiftKey), code: "KeyF", label: "⌃⇧F", symbol: "⌃⇧")
    static let terminalDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_Grave), carbonMods: UInt32(controlKey | optionKey), code: "Backquote", label: "⌃⌥`", symbol: "⌃⌥")
    static let paletteDefault = HotkeyBinding(keyCode: UInt32(kVK_ANSI_K), carbonMods: UInt32(cmdKey), code: "KeyK", label: "⌘K", symbol: "⌘")

    static func fallback(_ id: String) -> HotkeyBinding {
        switch id {
        case clip: clipDefault
        case translate: translateDefault
        case palette: paletteDefault
        case speak: speakDefault
        case send: sendDefault
        case terminal: terminalDefault
        default: openDefault
        }
    }

    static func binding(_ id: String) -> HotkeyBinding {
        let all = defaults.dictionary(forKey: storageKey) ?? [:]
        return parse(all[id]) ?? fallback(id)
    }

    static func save(_ id: String, _ binding: HotkeyBinding) {
        var all = defaults.dictionary(forKey: storageKey) ?? [:]
        all[id] = binding.json()
        defaults.set(all, forKey: storageKey)
    }

    static func conflicts(_ id: String, _ binding: HotkeyBinding) -> Bool {
        ids.contains { other in
            guard other != id else { return false }
            let current = self.binding(other)
            return current.keyCode == binding.keyCode && current.carbonMods == binding.carbonMods
        }
    }

    static func snapshot() -> [String: [String: Any]] {
        Dictionary(uniqueKeysWithValues: ids.map { id in (id, binding(id).json().merging(["on": isOn(id)]) { $1 }) })
    }

    static func parse(_ raw: Any?) -> HotkeyBinding? {
        guard let dict = raw as? [String: Any],
              let keyCode = number(dict["keyCode"]),
              let mods = number(dict["mods"]), mods != 0,
              let code = dict["code"] as? String, !code.isEmpty,
              let label = dict["label"] as? String, !label.isEmpty,
              let symbol = dict["symbol"] as? String else { return nil }
        return HotkeyBinding(keyCode: keyCode, carbonMods: mods, code: code, label: label, symbol: symbol)
    }

    private static func number(_ raw: Any?) -> UInt32? {
        if let n = raw as? NSNumber { return n.uint32Value }
        if let n = raw as? Int { return UInt32(n) }
        if let n = raw as? UInt32 { return n }
        return nil
    }
}
