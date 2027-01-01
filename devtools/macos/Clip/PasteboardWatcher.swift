import AppKit

/// Polls the pasteboard's changeCount (cheap, no content read) and reads the
/// plain-text content only when it changed and the filter allows it.
final class PasteboardWatcher {
    private let pasteboard: NSPasteboard
    private var lastChangeCount: Int
    private var timer: Timer?
    /// The count before the change that `onCopy` tells of.
    private(set) var before = -1

    /// While paused, changes are skipped and never imported later.
    var isPaused = false
    var onText: ((String) -> Void)?
    /// Every copy that may be recorded, also one without text (files): its types, its text, and its place in the pasteboard's count.
    var onCopy: ((_ types: [String], _ text: String?, _ count: Int) -> Void)?

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        // Whatever was on the clipboard before launch is not imported.
        self.lastChangeCount = pasteboard.changeCount
    }

    func start(interval: TimeInterval = 0.4) {
        stop()
        lastChangeCount = pasteboard.changeCount
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common) // keeps running while a menu is open
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Checks for a change once. Returns the recorded text (used by tests).
    @discardableResult
    func poll() -> String? {
        let current = pasteboard.changeCount
        guard current != lastChangeCount else { return nil }
        before = lastChangeCount; lastChangeCount = current
        guard !isPaused else { return nil }

        let types = pasteboard.types?.map(\.rawValue) ?? []
        guard ClipFilter.shouldRecord(types: types) else { return nil }
        let text = pasteboard.string(forType: .string)
        if let text, ClipFilter.isKey(text) { return nil }
        if let text { onText?(text) }
        onCopy?(types, text, current)
        return text
    }

    /// Looks again at what changed since `count`, also when that went by during a pause.
    func poll(since count: Int) { lastChangeCount = count; poll() }

    /// Whether nothing was copied since `count`.
    func isStill(_ count: Int) -> Bool { pasteboard.changeCount == count }
    /// The files on the pasteboard.
    func files() -> [URL] { pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }

    /// Of the picture on the pasteboard, in pixels.
    func pictureSize() -> (Int, Int)? {
        guard let r = NSImage(pasteboard: pasteboard)?.representations.first, r.pixelsWide > 0 else { return nil }
        return (r.pixelsWide, r.pixelsHigh)
    }

    var count: Int { pasteboard.changeCount }
    /// Whether the text on it carries fonts, colours or links that a plain text would lose.
    static func isRich(_ types: [String]) -> Bool { types.contains { ["public.rtf", "public.html", "com.apple.flat-rtfd", "com.apple.webarchive"].contains($0) } }

    typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]
    /// All that is on it, in every form it has.
    func snapshot() -> Snapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.reduce(into: [:]) { entry, type in if let data = item.data(forType: type) { entry[type] = data } }
        }
    }
    /// Puts it back. Not recorded as a copy.
    func restore(_ snapshot: Snapshot) {
        pasteboard.clearContents()
        if !snapshot.isEmpty {
            pasteboard.writeObjects(snapshot.map { entry in
                let item = NSPasteboardItem()
                for (type, data) in entry { item.setData(data, forType: type) }
                return item
            })
        }
        resync()
    }

    /// Treats the current pasteboard state as already seen (nothing recorded).
    /// Used after the translate feature's temporary ⌘C + restore.
    func resync() {
        lastChangeCount = pasteboard.changeCount
    }

    /// Puts text on the pasteboard as plain text. Our own write is not recorded again.
    func write(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        lastChangeCount = pasteboard.changeCount
    }
}
