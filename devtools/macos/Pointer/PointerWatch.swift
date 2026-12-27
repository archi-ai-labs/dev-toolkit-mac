import Foundation

/// Starts PointerGuard and starts it again when it dies. No pointer may be changed while there is none.
final class PointerWatch {
    private let program: URL, folder: URL
    private(set) var pid: pid_t = 0
    private var source: DispatchSourceProcess?, ended = false
    /// The guard is gone and could not be started again: give the pointers back now.
    var lost: () -> Void = {}

    init(program: URL, folder: URL) { self.program = program; self.folder = folder }

    /// The guard may end now, as it does by itself once the claim is free: it is not started again.
    func stop() { ended = true }

    /// True once the guard says it is ready.
    func start() -> Bool {
        if pid > 0 { return true }
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { return false }
        defer { close(ends[0]) }
        var files: posix_spawn_file_actions_t?, how: posix_spawnattr_t?
        posix_spawn_file_actions_init(&files); posix_spawnattr_init(&how)
        defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&how) }
        posix_spawn_file_actions_adddup2(&files, ends[1], 1)
        // A session of its own, and none of the app's open files.
        posix_spawnattr_setflags(&how, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var arguments: [UnsafeMutablePointer<CChar>?] = [strdup(program.path), strdup(folder.path), nil]
        defer { arguments.forEach { free($0) } }
        var child: pid_t = 0
        let answer = posix_spawn(&child, program.path, &files, &how, &arguments, environ)
        close(ends[1])
        guard answer == 0 else { return false }
        var wait = pollfd(fd: ends[0], events: Int16(POLLIN), revents: 0), word = [UInt8](repeating: 0, count: 5)
        guard poll(&wait, 1, 3000) == 1, read(ends[0], &word, 5) == 5 else { kill(child, SIGKILL); waitpid(child, nil, 0); return false }
        pid = child
        let s = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: .main)
        s.setEventHandler { [self] in   // held until the guard is gone, so its end is always taken note of
            waitpid(child, nil, 0)
            pid = 0; source = nil
            if !ended, !start() { lost() }
        }
        s.resume(); source = s
        return true
    }
}
