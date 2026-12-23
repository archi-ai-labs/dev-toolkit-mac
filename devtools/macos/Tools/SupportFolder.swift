import Foundation

/// Where Dev Buddy keeps its data on this Mac: ~/Library/Application Support/Dev Tools. The folder keeps the name from
/// before the app was called Dev Buddy, so what is already there stays found.
enum SupportFolder {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dev Tools", isDirectory: true)
    }
}
