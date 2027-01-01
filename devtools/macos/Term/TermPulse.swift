import Darwin
import Foundation
import Synchronization

// Whether a server the terminal is signed in to is still there. `ssh` asks it now and then, when nothing else comes, and says on its own
// pipe when it asked and when something came back. So nothing here looks at anything by the clock: between two questions it rests.

/// A connection that was made and does not answer now. nil at a session: all is well, as far as anybody knows.
struct TermLink: Equatable {
    enum State { case waiting, lost }
    var state = State.waiting
    /// When the first question went that was not answered (system uptime).
    var since = 0.0
    /// The address this Mac had for the connection is gone: its network is off, or another one.
    var cut = false
    /// Return was pressed, and nothing has come since.
    var unsure = false
}

/// Counts ssh's questions and what comes back. On the queue the program is read on.
final class TermPulse {
    /// What ssh is told where the person's own settings say nothing: how often to ask, and how often in vain before it gives up by itself.
    /// That is long after the screen has said that the connection is lost, so one that comes back in a few minutes goes on as it was.
    static var every = 8, tries = 22
    /// Unanswered for so long: it is said; and then it counts as lost. With a question every 8 s that is 24 s at the latest.
    static var calm = 4.0, over = 16.0
    /// Lost after so long where the Mac's own address is gone.
    static var brief = 5.0

    private let queue: DispatchQueue, tell: (TermLink?) -> Void, isCut: () -> Bool
    private var asked: Double?, asks = 0, cut = false, returned = false, turn = 0
    private var shown: TermLink?
    private static var now: Double { ProcessInfo.processInfo.systemUptime }   // stands still while the Mac sleeps

    init(_ queue: DispatchQueue, isCut: @escaping () -> Bool, tell: @escaping (TermLink?) -> Void) { self.queue = queue; self.isCut = isCut; self.tell = tell }

    /// ssh has asked whether the server is there.
    func ask() {
        asks += 1
        guard asked == nil else { return }
        asked = Self.now
        look(in: Self.calm)
    }
    /// Something came from the server, whatever it was.
    func heard() {
        returned = false
        guard asked != nil else { return }
        asked = nil; asks = 0; cut = false; turn += 1
        if shown != nil { shown = nil; tell(nil) }
    }
    func typed(_ bytes: [UInt8]) { if bytes.contains(13) { returned = true } }
    func stop() { turn += 1; asked = nil }

    /// The network of this Mac has changed, or the Mac has woken up. `woke`: the time before does not count.
    func network(woke: Bool = false) {
        if woke, asked != nil, shown?.state != .lost { asked = Self.now; asks = 1; look(in: Self.calm) }
        let c = isCut()
        guard c != cut else { return }
        cut = c
        if c {
            if asked == nil { asked = Self.now }
            if shown == nil { say(.waiting) } else if var s = shown { s.cut = true; show(s) }
            if shown?.state != .lost { look(in: Self.brief) }
        } else {
            if var s = shown { s.cut = false; show(s) }
            if shown?.state != .lost { asked = Self.now; asks = 1; look(in: Self.calm) }
        }
    }

    private func look(in s: Double) {
        turn += 1
        let mine = turn
        queue.asyncAfter(deadline: .now() + s) { [weak self] in if let self, self.turn == mine { self.judge() } }
    }
    private func judge() {
        guard let asked else { return }
        let t = Self.now - asked + 0.01
        if cut, t >= Self.brief {
            cut = isCut()
            if cut { return say(.lost) }
        }
        // ssh asks again only when nothing at all came meanwhile. With one question alone it may be what is being sent that is slow.
        if t >= Self.over, asks > 1 || t >= Self.over * 2 { return say(.lost) }
        if t >= Self.calm { say(.waiting) }
        look(in: t < Self.calm ? Self.calm - t : (t < Self.over ? Self.over : Self.over * 2) - t)
    }
    private func say(_ s: TermLink.State) { show(TermLink(state: s, since: asked ?? Self.now, cut: cut, unsure: returned)) }
    private func show(_ l: TermLink) { if l != shown { shown = l; tell(l) } }
}

/// The addresses of this Mac that a program's connections were made from.
enum TermRoute {
    /// Every connection of this program, and of those it started, was made from an address this Mac does not have any more.
    /// False when nothing is known, as for one that shares the connection of another ssh.
    static func isCut(_ pid: pid_t, has: () -> Set<String> = here) -> Bool {
        let used = family(pid).flatMap(sources).filter { !$0.hasPrefix("127.") && $0 != "::1" }
        guard !used.isEmpty else { return false }
        return Set(used).isDisjoint(with: has())
    }
    private static func family(_ pid: pid_t, _ depth: Int = 0) -> [pid_t] {
        var kids = [pid_t](repeating: 0, count: 64)
        let n = depth < 3 ? proc_listchildpids(pid, &kids, Int32(kids.count * MemoryLayout<pid_t>.size)) : 0
        return [pid] + kids.prefix(max(0, min(Int(n), kids.count))).filter { $0 > 0 }.flatMap { family($0, depth + 1) }
    }
    private static func sources(_ pid: pid_t) -> [String] {
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: 256)
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
        return fds.prefix(max(0, Int(size) / MemoryLayout<proc_fdinfo>.stride)).compactMap { f in
            guard f.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { return nil }
            var s = socket_fdinfo(), t = MemoryLayout<socket_fdinfo>.size
            guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(t)) == t, s.psi.soi_kind == Int32(SOCKINFO_TCP) else { return nil }
            let tcp = s.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == Int32(TSI_S_ESTABLISHED) else { return nil }
            var b = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            t = b.count
            if tcp.tcpsi_ini.insi_vflag & UInt8(INI_IPV4) != 0 { var a = tcp.tcpsi_ini.insi_laddr.ina_46.i46a_addr4; inet_ntop(AF_INET, &a, &b, socklen_t(t)) } else { var a = tcp.tcpsi_ini.insi_laddr.ina_6; inet_ntop(AF_INET6, &a, &b, socklen_t(t)) }
            return String(cString: b)
        }
    }
    static func here() -> Set<String> {
        var first: UnsafeMutablePointer<ifaddrs>?, out = Set<String>()
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var i = first
        while let p = i {
            i = p.pointee.ifa_next
            guard let a = p.pointee.ifa_addr else { continue }
            var b = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            switch Int32(a.pointee.sa_family) {
            case AF_INET: a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { var x = $0.pointee.sin_addr; inet_ntop(AF_INET, &x, &b, socklen_t(b.count)) }
            case AF_INET6: a.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                var x = $0.pointee.sin6_addr
                if p.pointee.ifa_addr.pointee.sa_family == UInt8(AF_INET6), x.__u6_addr.__u6_addr8.0 == 0xFE { x.__u6_addr.__u6_addr8.2 = 0; x.__u6_addr.__u6_addr8.3 = 0 }   // macOS keeps the interface in there
                inet_ntop(AF_INET6, &x, &b, socklen_t(b.count)) }
            default: continue
            }
            out.insert(String(cString: b))
        }
        return out
    }
}

/// How often ssh asks is said in a file it reads after the person's own, so that whatever stands in `~/.ssh/config` counts first. On the
/// command line it would win over that. ssh hands the file on to the ssh of a machine in between.
enum TermManners {
    private static let lock = Mutex(())
    /// The person's own file, and the name of ours. A test has others.
    static var own = "~/.ssh/config", name = "devbuddy-sshrc"
    /// nil where there can be no such file; ssh then does as ever.
    static func file() -> String? {
        let path = (NSTemporaryDirectory() as NSString).appendingPathComponent(name)
        // ssh puts it on a command line of its own as it is.
        guard path.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || "/._-+".utf8.contains($0) }) else { return nil }
        let text = "# Written by Dev Buddy for its terminal. What ssh reads by itself comes first and wins.\nInclude \(own)\nInclude /etc/ssh/ssh_config\nHost *\n  ServerAliveInterval \(TermPulse.every)\n  ServerAliveCountMax \(TermPulse.tries)\n"
        return lock.withLock { _ in
            if (try? String(contentsOfFile: path, encoding: .utf8)) == text { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path); return path }   // macOS clears away what is old
            guard (try? text.write(toFile: path, atomically: true, encoding: .utf8)) != nil, chmod(path, 0o600) == 0 else { return nil }
            return path
        }
    }
}
