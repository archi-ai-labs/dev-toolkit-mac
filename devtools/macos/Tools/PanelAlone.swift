import Foundation

/// The panel opens by itself after a launch or an install, so that the launch does not look like nothing happened. When nobody
/// uses it, it closes by itself again; left open, it drew its numbers for hours. Pure; tested in Tests/Usage.
struct PanelAlone {
    /// The opening this is about, and the reason in the usage log's close.
    static let via = "launch", reason = "unused"
    /// Seconds it stays.
    static let wait = 60.0
    /// The page settles on its tab by itself for a moment; a tab change in that time is not somebody's.
    static let settles = 3.0
    private var since: Double?

    struct Look {
        /// The pointer is over the panel.
        var pointer = false
        /// A popup, an update or a permission is under way.
        var busy = false
        /// The tab that shows; nil: not known yet.
        var tab: String?
    }

    /// Nil `since`: somebody opened this panel or has used it, and it is never closed for them.
    var isWatching: Bool { since != nil }
    /// `reader`: VoiceOver is on. Its presses come as no click and no key.
    mutating func opened(via: String, reader: Bool, at now: Double) { since = via == Self.via && !reader ? now : nil }
    mutating func used() { since = nil }
    mutating func tabChanged(at now: Double) { if let since, now - since > Self.settles { used() } }

    /// True: close it now.
    mutating func look(_ l: Look, at now: Double) -> Bool {
        guard let since else { return false }
        if l.pointer || l.busy || l.tab == "start" { used(); return false }   // "start": the guide of the first days
        guard now - since >= Self.wait, l.tab != nil else { return false }
        used()
        return true
    }
}
