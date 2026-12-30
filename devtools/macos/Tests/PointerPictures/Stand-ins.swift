import AppKit

// What the files of the solid Archi name but the pictures never use, so that the rest of the companion is not compiled here.
enum BuddyEnergy: String { case quiet, balanced, lively }
final class BuddyPanel: NSPanel { init() { super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true) } }
