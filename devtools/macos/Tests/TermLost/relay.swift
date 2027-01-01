import Darwin
import Foundation

// A server of this run alone: macOS's own sshd as this user on 127.0.0.1, with keys that are made here and thrown away. In front of it stand
// small relays that can stop passing bytes, as a network does that is gone without a word. Nothing of this Mac's network is touched.

final class Relay {
    private let to: UInt16, lock = NSLock()
    private var listener: Int32 = -1, still = false, slow = 0.0, open: [Int32] = []
    let port: UInt16
    /// Bytes are taken and kept back until it is off again.
    var frozen: Bool { get { lock.withLock { still } } set { lock.withLock { still = newValue } } }
    /// Each piece is so late.
    var late: Double { get { lock.withLock { slow } } set { lock.withLock { slow = newValue } } }

    init(to: UInt16) {
        self.to = to
        (listener, port) = Relay.listen()
        let l = listener
        Thread.detachNewThread { [weak self] in
            while true {
                let a = accept(l, nil, nil)
                guard a >= 0, let self else { return }
                let b = Relay.call(self.to)
                guard b >= 0 else { Darwin.close(a); continue }
                for f in [a, b] { var on: Int32 = 1; setsockopt(f, SOL_SOCKET, SO_NOSIGPIPE, &on, 4); setsockopt(f, IPPROTO_TCP, TCP_NODELAY, &on, 4) }
                self.lock.withLock { self.open += [a, b] }
                self.pump(a, b); self.pump(b, a)
            }
        }
    }
    private func pump(_ a: Int32, _ b: Int32) {
        Thread.detachNewThread { [weak self] in
            var buf = [UInt8](repeating: 0, count: 65536)
            while true {
                let n = read(a, &buf, buf.count)
                guard n > 0 else { break }
                if let s = self?.late, s > 0 { usleep(UInt32(s * 1e6)) }
                while self?.frozen == true { usleep(5000) }
                var k = 0
                while k < n { let m = write(b, Array(buf[k..<n]), n - k); if m <= 0 { break }; k += m }
                if k < n { break }
            }
            while self?.frozen == true { usleep(5000) }   // a network that is gone does not tell of an end either
            shutdown(a, SHUT_RDWR); shutdown(b, SHUT_RDWR)
        }
    }
    /// Both ends are told that it is over.
    func cut() { lock.withLock { open.forEach { shutdown($0, SHUT_RDWR) } } }

    private static func address(_ p: UInt16) -> sockaddr_in { var a = sockaddr_in(); a.sin_len = 16; a.sin_family = sa_family_t(AF_INET); a.sin_port = p.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1"); return a }
    static func listen() -> (Int32, UInt16) {
        let s = socket(AF_INET, SOCK_STREAM, 0); var a = address(0), n = socklen_t(16)
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(s, $0, 16); _ = Darwin.listen(s, 32); getsockname(s, $0, &n) } }
        return (s, a.sin_port.bigEndian)
    }
    static func call(_ p: UInt16) -> Int32 {
        let s = socket(AF_INET, SOCK_STREAM, 0); var a = address(p)
        _ = fcntl(s, F_SETFD, FD_CLOEXEC)
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, 16) } }
        if ok != 0 { Darwin.close(s); return -1 }
        return s
    }
}

final class OwnSSHD {
    let home: URL, port: UInt16, key: String
    private let sshd = Process()

    init?(_ home: URL) {
        self.home = home; key = home.appendingPathComponent("key").path
        func make(_ name: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen"); p.arguments = ["-q", "-t", "ed25519", "-N", "", "-C", "test", "-f", home.appendingPathComponent(name).path]; try? p.run(); p.waitUntilExit() }
        make("host"); make("key")
        let (s, p) = Relay.listen(); Darwin.close(s); port = p   // a port that is free just now
        let conf = home.appendingPathComponent("sshd.conf").path
        try? "Port \(p)\nListenAddress 127.0.0.1\nHostKey \(home.path)/host\nAuthorizedKeysFile \(home.path)/key.pub\nPidFile none\nStrictModes no\nUsePAM no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nMaxStartups 100\nPrintMotd no\nPrintLastLog no\n".write(toFile: conf, atomically: true, encoding: .utf8)
        sshd.executableURL = URL(fileURLWithPath: "/usr/sbin/sshd"); sshd.arguments = ["-D", "-f", conf, "-E", home.path + "/sshd.log"]
        guard (try? sshd.run()) != nil else { return nil }
        for _ in 0..<200 { let c = Relay.call(p); if c >= 0 { Darwin.close(c); return }; usleep(20000) }
        return nil
    }
    func stop() { sshd.terminate() }
    /// The person's own file of ssh, made up.
    func config(_ more: String = "") -> String {
        let f = home.appendingPathComponent("own-\(UUID().uuidString.prefix(6))").path
        try! "\(more)\nHost *\n  User \(NSUserName())\n  IdentityFile \(key)\n  IdentitiesOnly yes\n  IdentityAgent none\n  UserKnownHostsFile \(home.path)/known\n  StrictHostKeyChecking no\n  LogLevel ERROR\n".write(toFile: f, atomically: true, encoding: .utf8)
        chmod(f, 0o600)
        return f
    }
}
