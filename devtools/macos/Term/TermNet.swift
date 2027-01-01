import AppKit
import Network

/// Tells when this Mac's network is another one or none, and when the Mac has woken up. macOS does the watching.
@MainActor
final class TermNet {
    private let path = NWPathMonitor(), then: (Bool) -> Void
    private var wake: NSObjectProtocol?, soon: DispatchWorkItem?, first = true

    /// `then(true)`: the Mac was asleep.
    init(_ then: @escaping (Bool) -> Void) {
        self.then = then
        path.pathUpdateHandler = { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            if self.first { self.first = false } else { self.tell(false, in: 0.5) }   // several come at once; the addresses follow a moment later
        } }
        path.start(queue: .main)
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.then(true); self?.tell(false, in: 3) }
        }
    }
    private func tell(_ woke: Bool, in s: Double) {
        soon?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.then(woke) }
        soon = w
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }
    func stop() {
        path.cancel(); soon?.cancel()
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        wake = nil
    }
}
