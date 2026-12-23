import Foundation

/// In-memory clipboard stack. Index 0 = most recent.
/// Never writes to disk: quitting the app (or locking the screen, if enabled) loses everything.
final class ClipStore {
    static let defaultCapacity = 40
    /// Clips bigger than this (UTF-8 bytes) are ignored to keep memory small.
    static let maxBytes = 256 * 1024

    private(set) var items: [String] = []
    let capacity: Int

    init(capacity: Int = ClipStore.defaultCapacity) {
        precondition(capacity > 0, "capacity must be > 0")
        self.capacity = capacity
    }

    var count: Int { items.count }
    var isEmpty: Bool { items.isEmpty }

    func item(at index: Int) -> String? {
        items.indices.contains(index) ? items[index] : nil
    }

    /// Puts text on top of the stack. A duplicate is moved to the top instead of stored twice.
    /// Returns false when the text is ignored (empty, whitespace-only, too large).
    @discardableResult
    func push(_ text: String) -> Bool {
        guard ClipStore.isStorable(text) else { return false }
        if let existing = items.firstIndex(of: text) {
            items.remove(at: existing)
        }
        items.insert(text, at: 0)
        if items.count > capacity {
            items.removeLast(items.count - capacity)
        }
        return true
    }

    func remove(at index: Int) {
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
    }

    func clear() {
        items.removeAll(keepingCapacity: false)
    }

    static func isStorable(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= maxBytes else { return false }
        return !text.allSatisfy(\.isWhitespace)
    }
}
