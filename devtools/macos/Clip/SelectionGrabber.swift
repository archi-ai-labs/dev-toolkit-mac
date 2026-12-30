import AppKit

/// Reads the text selected in the frontmost app, DeepL-style:
/// send ⌘C, take the new clipboard text, then put the previous clipboard back.
/// Neither the copy nor the restore is recorded in the clipboard history. When the user presses ⌘C meanwhile, theirs wins: it stays
/// on the clipboard and is recorded.
@MainActor
final class SelectionGrabber {
    private let pasteboard: NSPasteboard
    private let watcher: PasteboardWatcher
    private let keys: CopyKeys
    private let mayPress: () -> Bool, press: (_ silent: Bool) -> Void, held: () -> NSEvent.ModifierFlags
    /// The clipboard is again what it was at this place of its count.
    var onRestored: ((_ before: Int) -> Void)?

    /// `mayPress`: whether macOS lets the app press keys. `press`: presses ⌘C. `held`: the modifier keys that are down.
    init(pasteboard: NSPasteboard = .general, watcher: PasteboardWatcher, keys: CopyKeys, mayPress: @escaping () -> Bool, press: @escaping (_ silent: Bool) -> Void,
         held: @escaping () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }) {
        self.pasteboard = pasteboard
        self.watcher = watcher
        self.keys = keys
        self.mayPress = mayPress; self.press = press; self.held = held
    }

    /// `silent`: nobody asked for it (a selection was made). Then it gives way to a user who is about to press a ⌘ shortcut or
    /// has just copied, with a CancellationError.
    func grab(silent: Bool = false) async throws -> String {
        guard mayPress() else {
            throw TranslateError(message: L("Dev Buddy is not allowed to read the selected text yet: Settings › Permissions.", "Dev Buddy chưa được phép lấy chữ đang chọn: Cài đặt › Quyền."))
        }
        // Still-held ⌃⇧ from the hotkey would turn our ⌘C into ⌃⇧⌘C: wait until ⌃, ⌘ and ⇧ are all up.
        let patience = Date().addingTimeInterval(1.5)
        while true {
            let down = held().intersection([.command, .shift, .control, .option])
            if silent, down.contains(.command) || keys.pressed(within: 1) { throw CancellationError() }
            if down.isEmpty { break }
            guard Date() < patience else { throw TranslateError(message: L("Release ⌃⇧ after pressing ⌃⇧T T.", "Hãy thả phím ⌃⇧ sau khi bấm ⌃⇧T T.")) }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }

        watcher.poll()   // what the user copied a moment ago is recorded before the pause
        let snapshot = watcher.snapshot()
        let before = pasteboard.changeCount
        let wasPaused = watcher.isPaused
        watcher.isPaused = true
        keys.ownBegins()
        press(silent)

        // Only trust the clipboard if ⌘C actually changed it — otherwise it still holds
        // whatever was copied earlier (maybe a password) and must not be translated/sent.
        let deadline = Date().addingTimeInterval(0.8)
        while pasteboard.changeCount == before && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        let copied = pasteboard.changeCount != before
        let types = copied ? pasteboard.types?.map(\.rawValue) ?? [] : []
        let text = copied ? pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) : nil

        // Put back what was there, unless the user copied meanwhile.
        let theirs = keys.userCopied(since: before)
        if copied, !theirs { watcher.restore(snapshot); onRestored?(before) }
        watcher.isPaused = wasPaused
        if theirs { watcher.poll(since: before) }
        keys.ownEnds(kept: theirs)

        if silent, theirs { throw CancellationError() }
        guard copied else {
            throw TranslateError(message: L("No text is selected.", "Không thấy text nào đang được bôi đen."))
        }
        guard ClipFilter.shouldRecord(types: types) else {
            throw TranslateError(message: L("This content is marked as a password — not translated.", "Nội dung này được đánh dấu là mật khẩu — không dịch."))
        }
        guard let text, !text.isEmpty else {
            throw TranslateError(message: L("The selection is not text.", "Phần được chọn không phải là text."))
        }
        return text
    }
}
