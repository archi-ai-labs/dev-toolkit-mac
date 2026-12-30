import Foundation
import Security

/// Whether the login keychain may bring up its own dialog is one switch for the whole app, so everything that turns it goes through here.
enum KeychainQuiet {
    private static let lock = NSLock()
    /// `asking`: a dialog may come. Otherwise what would need one fails instead.
    static func run<T>(asking: Bool = false, _ body: () -> T) -> T {
        lock.withLock {
            SecKeychainSetUserInteractionAllowed(asking)
            defer { SecKeychainSetUserInteractionAllowed(true) }
            return body()
        }
    }
}
