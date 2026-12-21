import AppKit

/// Finder's right-click › Services (Quick Actions) › "Send to Another Buddy": the chosen files open the send sheet, as the
/// ⌃⇧F shortcut does. Declared under NSServices in Info.plist (build.sh); macOS calls `sendToBuddy` with the files.
final class BuddyService: NSObject {
    private let buddy: BuddyController

    init(buddy: BuddyController) { self.buddy = buddy }

    @objc func sendToBuddy(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter(\.isFileURL)
        let why: String? = MainActor.assumeIsolated {
            NSApp.activate()
            return buddy.sendFromService(urls)
        }
        if let why { error.pointee = why as NSString }
    }
}
