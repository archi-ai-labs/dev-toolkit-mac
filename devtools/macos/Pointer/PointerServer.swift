import CoreGraphics
import Foundation

/// Where the pointers of this Mac are kept. The tests use a pretend one.
protocol PointerServer {
    /// The pointer under this name, nil when nobody has loaded it yet.
    func read(_ name: String) -> PointerImage?
    /// The answer of the system. 0 proves nothing: macOS 27 also says 0 for names it ignores, so read it back.
    func write(_ name: String, _ image: PointerImage) -> Int32
    func remove(_ name: String) -> Int32
    /// Draws the pointer on the screen anew. Without it a resting pointer keeps its old picture until an app sets it again.
    func refresh()
}

/// The window server, through functions Apple does not document. Any of them may be gone in another macOS: then there is no
/// SystemPointers at all, and nothing is changed.
struct SystemPointers: PointerServer {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Copy = @convention(c) (Int32, UnsafePointer<CChar>, UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<Int>,
                                             UnsafeMutablePointer<CGFloat>, UnsafeMutablePointer<Unmanaged<CFArray>?>) -> Int32
    private typealias Register = @convention(c) (Int32, UnsafePointer<CChar>, Bool, Bool, CGSize, CGPoint, Int, CGFloat, CFArray, UnsafeMutablePointer<Int32>) -> Int32
    private typealias Remove = @convention(c) (Int32, UnsafePointer<CChar>, Bool) -> Int32

    private let connection: Connection, copy: Copy, register: Register, drop: Remove

    /// The functions that this macOS no longer has.
    static var missing: [String] { ["CGSMainConnectionID", "CGSCopyRegisteredCursorImages", "CGSRegisterCursorWithImages", "CGSRemoveRegisteredCursor"].filter { find($0) == nil } }
    private static func find(_ name: String) -> UnsafeMutableRawPointer? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) }   // -2: RTLD_DEFAULT

    init?() {
        guard let a = Self.find("CGSMainConnectionID"), let b = Self.find("CGSCopyRegisteredCursorImages"),
              let c = Self.find("CGSRegisterCursorWithImages"), let d = Self.find("CGSRemoveRegisteredCursor") else { return nil }
        connection = unsafeBitCast(a, to: Connection.self); copy = unsafeBitCast(b, to: Copy.self)
        register = unsafeBitCast(c, to: Register.self); drop = unsafeBitCast(d, to: Remove.self)
        if connection() == 0 { return nil }   // no screen session, such as over ssh
    }

    func read(_ name: String) -> PointerImage? {
        var size = CGSize.zero, hot = CGPoint.zero, frames = 0, seconds: CGFloat = 0, list: Unmanaged<CFArray>?
        let answer = copy(connection(), name, &size, &hot, &frames, &seconds, &list)
        guard let images = list?.takeRetainedValue() as? [CGImage], answer == 0, !images.isEmpty else { return nil }
        let out = PointerImage(size: size, hot: hot, frames: frames, seconds: seconds, images: images)
        return out.pictures.count == images.count ? out : nil
    }

    func write(_ name: String, _ image: PointerImage) -> Int32 {
        let images = image.pictures.compactMap(\.image)
        guard !images.isEmpty, images.count == image.pictures.count else { return -1 }
        var seed: Int32 = 0
        // For every app (not only this one), and at once.
        return register(connection(), name, true, true, image.size, image.hot, image.frames, image.seconds, images as CFArray, &seed)
    }

    /// A number that changes whenever another pointer is shown; asking is far cheaper than reading the pointer. nil: not in this macOS.
    func seed() -> Int32? { Self.find("CGSCurrentCursorSeed").map { unsafeBitCast($0, to: Connection.self)() } }

    func remove(_ name: String) -> Int32 { drop(connection(), name, true) }

    /// Sets the plain arrow once, from the background. The app under the pointer sets its own again at the next move.
    /// Two more functions without documents; when they are gone the change only shows a moment later.
    func refresh() { show(0) }
    /// Sets one of the system's pointers by its number until an app sets another. 4: busy.
    func show(_ number: Int32) {
        typealias Property = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        typealias Show = @convention(c) (Int32, Int32) -> Int32
        guard let a = Self.find("CGSSetConnectionProperty"), let b = Self.find("CoreCursorSet") else { return }
        let id = connection()
        _ = unsafeBitCast(a, to: Property.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)   // of this process only
        _ = unsafeBitCast(b, to: Show.self)(id, number)
    }
}
