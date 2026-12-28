import Foundation

// The one way in from outside the app: a Unix socket in the support folder, for the NOW server on this Mac (now/mcp).
// Only this user may connect (file mode 0600, and the peer's user id is checked). One request per connection, one line of
// JSON each way, with limits on size and time. What a request may do is decided by AgentCore's list, not here.

final class AgentSocket {
    static let mostRequest = 256 * 1024
    static let readSeconds = 5

    let path: String
    private var listener: Int32 = -1
    private let queue = DispatchQueue(label: "agent.socket", qos: .userInitiated)
    private var source: DispatchSourceRead?
    private let answer: @Sendable (Data) async -> Data

    init(path: String, answer: @escaping @Sendable (Data) async -> Data) {
        self.path = path
        self.answer = answer
    }

    private static func address(_ path: String) -> sockaddr_un? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
        return a
    }

    private static func with<T>(_ a: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }

    /// false: the path is too long for a socket, or another running app already answers on it.
    @discardableResult
    func start() -> Bool {
        guard var a = Self.address(path) else { return false }
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        if probe >= 0 {
            let taken = Self.with(&a) { connect(probe, $0, $1) } == 0
            close(probe)
            if taken { return false }
        }
        unlink(path)   // left behind by an app that has ended
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        let old = umask(0o177)
        let bound = Self.with(&a) { bind(fd, $0, $1) }
        umask(old)
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else { close(fd); return false }
        listener = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.take() }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        return true
    }

    func stop() {
        source?.cancel()
        source = nil
        listener = -1
        unlink(path)
    }

    private func take() {
        let fd = accept(listener, nil, nil)
        guard fd >= 0 else { return }
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { close(fd); return }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var wait = timeval(tv_sec: Self.readSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        let answer = self.answer
        DispatchQueue.global(qos: .userInitiated).async {
            guard let request = Self.line(fd) else { close(fd); return }
            Task.detached {
                var reply = await answer(request)
                reply.append(10)
                Self.send(fd, reply)
                close(fd)
            }
        }
    }

    /// The bytes up to the first newline. nil: too long, too slow, or cut off before the line ended.
    private static func line(_ fd: Int32) -> Data? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 16 * 1024)
        let end = Date().addingTimeInterval(TimeInterval(readSeconds))
        while data.count <= mostRequest, Date() < end {
            let n = read(fd, &buffer, buffer.count)
            guard n > 0 else { return nil }
            if let at = buffer[0..<n].firstIndex(of: 10) {
                data.append(contentsOf: buffer[0..<at])
                return data.count <= mostRequest ? data : nil
            }
            data.append(contentsOf: buffer[0..<n])
        }
        return nil
    }

    private static func send(_ fd: Int32, _ data: Data) {
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let n = write(fd, bytes.baseAddress! + sent, bytes.count - sent)
                guard n > 0 else { return }
                sent += n
            }
        }
    }
}
