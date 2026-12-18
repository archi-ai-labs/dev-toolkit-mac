import AppKit
import Carbon.HIToolbox

/// Reads the text selected in the frontmost app, DeepL-style:
/// send ⌘C, take the new clipboard text, then put the previous clipboard back.
/// Neither the copy nor the restore is recorded in the clipboard history.
@MainActor
final class SelectionGrabber {
    private let pasteboard: NSPasteboard
    private let watcher: PasteboardWatcher

    init(pasteboard: NSPasteboard = .general, watcher: PasteboardWatcher) {
        self.pasteboard = pasteboard
        self.watcher = watcher
    }

    func grab() async throws -> String {
        guard Paster.hasPermission else {
            throw TranslateError(message: L("Accessibility permission is needed to read the selected text: Settings › Permissions.", "Cần quyền Trợ năng để lấy chữ đang chọn: Cài đặt › Quyền."))
        }
        // Still-held ⌃⇧ from the hotkey would turn our ⌘C into ⌃⇧⌘C: wait until ⌃, ⌘ and ⇧ are all up.
        guard await waitForModifiersReleased(timeout: 1.5) else {
            throw TranslateError(message: L("Release ⌃⇧ after pressing ⌃⇧T T.", "Hãy thả phím ⌃⇧ sau khi bấm ⌃⇧T T."))
        }

        let snapshot = snapshotPasteboard()
        let before = pasteboard.changeCount
        let wasPaused = watcher.isPaused
        watcher.isPaused = true
        defer {
            restore(snapshot, onlyIfChangedSince: before)
            watcher.resync()
            watcher.isPaused = wasPaused
        }

        Paster.sendCommand(CGKeyCode(kVK_ANSI_C))

        // Only trust the clipboard if ⌘C actually changed it — otherwise it still holds
        // whatever was copied earlier (maybe a password) and must not be translated/sent.
        let deadline = Date().addingTimeInterval(0.8)
        while pasteboard.changeCount == before && Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        guard pasteboard.changeCount != before else {
            throw TranslateError(message: L("No text is selected.", "Không thấy text nào đang được bôi đen."))
        }
        let types = pasteboard.types?.map(\.rawValue) ?? []
        guard ClipFilter.shouldRecord(types: types) else {
            throw TranslateError(message: L("This content is marked as a password — not translated.", "Nội dung này được đánh dấu là mật khẩu — không dịch."))
        }
        guard let text = pasteboard.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            throw TranslateError(message: L("The selection is not text.", "Phần được chọn không phải là text."))
        }
        return text
    }

    private func waitForModifiersReleased(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !NSEvent.modifierFlags.intersection([.command, .shift, .control, .option]).isEmpty {
            if Date() >= deadline { return false }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return true
    }

    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

    private func snapshotPasteboard() -> Snapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            var entry: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { entry[type] = data }
            }
            return entry
        }
    }

    private func restore(_ snapshot: Snapshot, onlyIfChangedSince changeCount: Int) {
        guard pasteboard.changeCount != changeCount else { return } // nothing was copied
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }
        let items: [NSPasteboardItem] = snapshot.map { entry in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        }
        pasteboard.writeObjects(items)
    }
}
