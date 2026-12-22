import AppKit
import Combine
import CryptoKit

/// Files from one buddy to another, shown in the share sheet beside the buddy (BuddyShareSheet.swift): which Mac, how
/// long it will take, yes or no on the other Mac, how far it got, and the ten minutes the LAN may send here. The wire is
/// ShareTalk; the network is ShareHub. Exists only while the buddy is on.
@MainActor final class BuddyShare {
    private weak var company: BuddyCompany?
    private let hub = ShareHub()
    /// Words between buddies, on the same port and with the same rules for who may.
    let messages: BuddyMessages
    /// Pings and voice calls, on the same port, between your own Macs and trusted friends.
    let calls: BuddyCalls
    private let sheet = ShareSheet()
    private var window: BesidePanel<ShareSheetView>?
    private var watching: AnyCancellable?, resizing = false

    /// The file picked to send; for a folder, its zip once packed. `bundle`: several files copied into one folder.
    private var source: URL?, zip: Task<URL, Error>?, bundle: URL?
    private var scan: Task<Void, Never>?, measure: Task<Void, Never>?, sending: Task<Void, Never>?
    private var channel: ShareChannel?, rtt = 0.0
    /// The answer to a file offered here: called once, with yes or no.
    private var answer: ((Bool) -> Void)?
    private var lastWord = Date.distantPast
    var onChange: () -> Void = {}

    init(company: BuddyCompany) {
        self.company = company
        messages = BuddyMessages(company: company, hub: hub)
        calls = BuddyCalls(company: company, hub: hub, messages: messages)
        messages.calls = calls
        sheet.owner = self
        hub.decide = { [weak self] o, p in await self?.ask(o, from: p) ?? false }
        hub.progress = { [weak self] o, n in Task { @MainActor in self?.receiving(o, n) } }
        hub.received = { [weak self] u, p in Task { @MainActor in self?.got(u, from: p) } }
        hub.failed = { [weak self] p in Task { @MainActor in self?.lost(p) } }
        hub.lanChanged = { [weak self] in Task { @MainActor in self?.refreshSwitches(); self?.onChange() } }
        hub.problem = { [weak self] s in Task { @MainActor in self?.problem(s) } }
        hub.message = { [weak messages] text, id, p in
            guard let messages else { return .refused }
            return await messages.incoming(text, id: id, p)
        }
        hub.react = { [weak messages] ref, e, p in await messages?.reacted(ref, e, p) ?? false }
        hub.refresh()
        company.follow = { [weak self] in self?.place(); self?.calls.place() }
        // The sheet grows and shrinks with what it says, and stays beside the buddy.
        watching = sheet.objectWillChange.sink { [weak self] _ in
            guard let self, !self.resizing else { return }
            self.resizing = true
            DispatchQueue.main.async { self.resizing = false; self.resize() }
        }
    }

    func stop() {
        for t in [scan, measure, sending] { t?.cancel() }
        drop()
        answer?(false); answer = nil
        calls.stop()
        messages.stop()
        hub.shutdown()
        window?.close(); window = nil
        company?.follow = nil
    }

    // MARK: Settings

    var receiving: Bool { ShareHub.receiving }
    var lanUntil: Date? { hub.lanOpenUntil }
    func set(receiving on: Bool) { ShareHub.receiving = on; if !on { hub.closeLAN() }; hub.refresh(); refreshSwitches(); onChange() }
    /// Others on the LAN may send for ten minutes. Each file is still asked about.
    func set(lan on: Bool) {
        if on { if !ShareHub.receiving { ShareHub.receiving = true }; hub.openLAN() } else { hub.closeLAN() }
        refreshSwitches()
    }
    func forgetKnown() { ShareSelf.known = [:]; refreshSwitches(); onChange() }

    /// The receiving switches, from the buddy menu.
    func openSettings() {
        guard !busy else { return show() }
        refreshSwitches()
        sheet.stage = .settings
        show()
    }

    private func refreshSwitches() {
        sheet.receiving = ShareHub.receiving
        sheet.lanUntil = hub.lanOpenUntil
        sheet.known = ShareSelf.known.count
        if sheet.myID.isEmpty { sheet.myID = ShareSelf.me.id }
    }

    private var busy: Bool { sending != nil || answer != nil || sheet.stage == .receiving }

    // MARK: The window

    private func show() {
        if window == nil {
            window = BesidePanel(ShareSheetView(m: sheet), shadow: true)
        }
        window?.appearance = BuddyTheme.now.appearance
        resize()
        window?.orderFrontRegardless()
    }
    private func hide() { window?.orderOut(nil) }
    /// Where the sheet stands, while it is up.
    var frame: CGRect? { window?.isVisible == true ? window?.frame : nil }

    private func resize() {
        guard let w = window else { return }
        w.setContentSize(w.show(ShareSheetView(m: sheet)))
        place()
    }
    private func place() {
        guard let w = window, w.isVisible || !w.frame.isEmpty, let o = company?.beside(w.frame.size) else { return }
        w.setFrameOrigin(o)
    }

    /// The ✕: a question is declined, a file on its way keeps going out of sight, anything else stops.
    func closeSheet() {
        switch sheet.stage {
        case .offer: decline()
        case .sending, .receiving: hide()
        case .pick, .chosen: cancelPick(); hide()
        case .done, .settings: hide()
        }
    }

    // MARK: Sending

    /// The send shortcut: the files selected in Finder when Finder is in front, else a file picker.
    func quickSend() {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
            switch Self.finderSelection() {
            case .files(let urls): return send(urls)
            case .denied:
                say(L("Finder did not answer", "Finder chưa cho đọc"),
                    L("Allow Dev Buddy for Finder in System Settings › Privacy & Security › Automation, or pick the file here.",
                      "Cho phép Dev Buddy với Finder trong System Settings › Privacy & Security › Automation, hoặc chọn file ở đây."))
            case .none: break
            }
        }
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true; p.canChooseDirectories = true; p.canChooseFiles = true
        p.prompt = L("Send", "Gửi")
        p.message = L("Send to another buddy", "Gửi sang buddy khác")
        NSApp.activate()
        p.begin { [weak self] r in
            MainActor.assumeIsolated { if r == .OK, !p.urls.isEmpty { self?.send(p.urls) } }
        }
    }

    enum FinderPick { case files([URL]), none, denied }

    /// What is selected in the frontmost Finder window (or on the desktop). Asks Finder over Apple Events: macOS asks the
    /// person once whether Dev Buddy may.
    static func finderSelection() -> FinderPick {
        let source = """
        tell application "Finder"
            set out to {}
            repeat with i in (get selection)
                set end of out to POSIX path of (i as alias)
            end repeat
            return out
        end tell
        """
        var err: NSDictionary?
        guard let r = NSAppleScript(source: source)?.executeAndReturnError(&err) else {
            return (err?[NSAppleScript.errorNumber] as? Int) == -1743 ? .denied : .none
        }
        let n = r.numberOfItems
        let urls = n == 0 ? [] : (1...n).compactMap { r.atIndex($0)?.stringValue }.map { URL(fileURLWithPath: $0) }
        return urls.isEmpty ? .none : .files(urls)
    }

    /// Several files go as one zip: copied into one folder first (a clone on APFS, so it costs no room).
    func send(_ urls: [URL], to target: ShareTarget? = nil) {
        guard urls.count > 1 else { if let u = urls.first { send(u, to: target) }; return }
        if busy { return send(urls[0], to: target) }   // says it is busy
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("devbuddy-share-\(UUID().uuidString)")
        let folder = root.appendingPathComponent(L("\(urls.count) files", "\(urls.count) file"))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for u in urls {
                let name = ShareName.free(u.lastPathComponent) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
                try FileManager.default.copyItem(at: u, to: folder.appendingPathComponent(name))
            }
        } catch {
            try? FileManager.default.removeItem(at: root)
            return say(L("Can't send", "Chưa gửi được"), L("Those files could not be read.", "Không đọc được các file đó."))
        }
        send(folder, to: target)
        bundle = root
    }

    /// Something dropped on the buddy: the sheet opens and looks for Macs that can take it. With `target` (from a
    /// conversation) it goes straight to the time for that Mac.
    func send(_ url: URL, to target: ShareTarget? = nil) {
        if busy {
            show()
            return say(L("Busy with another file", "Đang bận với file khác"), L("Wait for it, or stop it first.", "Chờ xong, hoặc dừng nó trước."))
        }
        cancelPick()
        source = url
        let file = ShareSheet.File.local(url)
        sheet.file = file
        sheet.targets = []; sheet.target = nil; sheet.looking = true; sheet.outcome = nil
        sheet.stage = .pick
        show()
        // A folder is packed while the Macs are looked for.
        if file.folder {
            zip = Task { try await Self.zip(url) }
            Task { [weak self] in
                guard let z = try? await self?.zip?.value, let self, self.source == url else { return }
                self.sheet.file?.size = Int64((try? z.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        if let target, target.awake {
            sheet.targets = [target]; sheet.looking = false
            return choose(target)
        }
        scan = Task { [weak self, hub] in
            let found = await hub.scan()
            guard let self, !Task.isCancelled, self.sheet.stage == .pick else { return }
            self.sheet.targets = found
            self.sheet.looking = false
            let awake = found.filter(\.awake)
            if awake.count == 1 { self.choose(awake[0]) }
        }
    }

    /// A row was clicked: connects, measures the speed, and shows the time before anything is sent.
    func choose(_ t: ShareTarget) {
        drop()
        sheet.target = t; sheet.secs = nil; sheet.rate = nil; sheet.problem = nil; sheet.measuring = true
        sheet.stage = .chosen
        measure = Task { [weak self, hub] in
            do {
                let ch = try await hub.connect(t)
                let (rate, rtt) = try await ShareTalk.measure(ch)
                guard let self, !Task.isCancelled, self.sheet.target == t else { return ch.line.close() }
                self.channel = ch; self.rtt = rtt
                if let zip = self.zip { _ = try await zip.value }
                self.sheet.rate = rate
                self.sheet.secs = ShareETA.seconds(size: self.sheet.file?.size ?? 0, rate: rate, rtt: rtt)
                self.sheet.measuring = false
            } catch {
                guard let self, !Task.isCancelled, self.sheet.target == t else { return }
                self.sheet.measuring = false
                self.sheet.problem = Self.why(error, t.name)
            }
        }
    }

    /// Back to the list of Macs.
    func back() {
        measure?.cancel(); drop()
        sheet.target = nil; sheet.problem = nil
        sheet.stage = .pick
    }

    func go() {
        guard let ch = channel, let t = sheet.target, let f = sheet.file, let secs = sheet.secs, let rate = sheet.rate, let source else { return }
        channel = nil
        sheet.done = 0; sheet.waiting = true; sheet.began = Date()
        if sheet.myID.isEmpty { sheet.myID = ShareSelf.me.id }
        sheet.stage = .sending
        sending = Task { [weak self] in
            defer { ch.line.close() }
            do {
                let file = try await self?.zip?.value ?? source
                let name = f.folder ? f.name + ".zip" : f.name
                let saved = try await ShareTalk.send(ch, url: file, offer: .init(file: name, size: f.size, folder: f.folder, secs: secs, rate: rate, route: t.route)) { done in
                    Task { @MainActor in self?.sent(done, of: f.size) }
                }
                self?.finish(.init(ok: true, title: L("Sent", "Đã gửi"),
                                   detail: L("\(saved) is in the Downloads of \(t.name).", "\(saved) đã nằm trong Downloads của \(t.name).")))
                if let p = t.peer { self?.messages.file(name, size: f.size, with: p, mine: true, ok: true) }
            } catch {
                let why = Self.why(error, t.name)
                self?.finish(.init(ok: false, title: L("Not sent", "Chưa gửi"), detail: why))
                if let p = t.peer, !(error is CancellationError) { self?.messages.file(f.folder ? f.name + ".zip" : f.name, size: f.size, with: p, mine: true, ok: false, why: why) }
            }
        }
    }

    private func sent(_ done: Int64, of size: Int64) {
        guard sheet.stage == .sending else { return }
        if sheet.waiting { sheet.waiting = false; sheet.began = Date() }
        guard done == size || Date().timeIntervalSince(lastWord) >= 0.25 else { return }
        lastWord = Date()
        sheet.done = done
    }

    func stopSending() { sending?.cancel(); sending = nil }

    private func finish(_ o: ShareSheet.Outcome) {
        sending = nil
        cleanUp()
        sheet.outcome = o
        sheet.stage = .done
        show()
    }

    private func cancelPick() {
        scan?.cancel(); measure?.cancel()
        drop()
        cleanUp()
    }
    private func drop() { channel?.line.close(); channel = nil }
    private func cleanUp() {
        zip?.cancel()
        if let zip { Task { if let u = try? await zip.value { try? FileManager.default.removeItem(at: u.deletingLastPathComponent()) } } }
        zip = nil; source = nil
        if let bundle { try? FileManager.default.removeItem(at: bundle) }
        bundle = nil
    }

    private static func why(_ e: Error, _ name: String) -> String {
        switch e as? ShareError {
        case .declined("space"): L("\(name) does not have room for it.", "\(name) không còn đủ chỗ trống.")
        case .declined: L("\(name) said no, or did not answer.", "\(name) đã từ chối hoặc không trả lời.")
        case .cancelled: L("Stopped. Nothing was kept on the other Mac.", "Đã dừng. Máy kia không giữ lại gì.")
        case .refused: L("Another Mac answered in place of \(name), so nothing was sent.", "Một máy khác trả lời thay cho \(name) nên không gửi gì.")
        case .damaged: L("The file changed on the way and was thrown away. Try again.", "File bị sai lệch trên đường đi nên đã bị bỏ. Hãy gửi lại.")
        default: e is CancellationError ? L("Stopped. Nothing was kept on the other Mac.", "Đã dừng. Máy kia không giữ lại gì.")
            : L("Could not reach \(name). Its buddy may be off, or its LAN window closed.", "Không kết nối được \(name). Buddy bên đó có thể đã tắt, hoặc đã đóng cửa sổ LAN.")
        }
    }

    private static func zip(_ dir: URL) async throws -> URL {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("devbuddy-share-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let out = tmp.appendingPathComponent(dir.lastPathComponent + ".zip")
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", dir.path, out.path]
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw ShareError.closed }
        }.value
        return out
    }

    // MARK: Receiving

    /// A Mac that was let in offers a file. Nothing is written until you say yes; no answer in a minute is a no.
    private func ask(_ o: ShareTalk.Offer, from p: SharePeer) async -> Bool {
        // Sending a file yourself: the offer is told no rather than taking the sheet away from it.
        guard sending == nil, answer == nil else { return false }
        return await withCheckedContinuation { c in
            let once = Once()
            answer = { yes in if once.first() { c.resume(returning: yes) } }
            cancelPick()
            sheet.file = .offered(o)
            sheet.peer = p; sheet.secs = o.secs; sheet.until = Date().addingTimeInterval(ShareWire.askFor)
            sheet.stage = .offer
            show()
            Timer.scheduledTimer(withTimeInterval: ShareWire.askFor, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.sheet.stage == .offer, self.sheet.peer == p else { return }
                    self.answer?(false); self.answer = nil
                    self.sheet.outcome = .init(ok: false, title: L("Declined", "Đã từ chối"),
                                               detail: L("No answer in a minute, so the file from \(p.name) was declined.", "Không trả lời trong 1 phút nên file từ \(p.name) đã bị từ chối."))
                    self.sheet.stage = .done
                }
            }
        }
    }

    func accept() {
        sheet.done = 0; sheet.began = Date()
        sheet.stage = .receiving
        answer?(true); answer = nil
    }
    func decline() {
        answer?(false); answer = nil
        hide()
    }
    func stopIncoming() { hub.cancelIncoming() }

    private func receiving(_ o: ShareTalk.Offer, _ got: Int64) {
        guard sheet.stage == .receiving, got == o.size || Date().timeIntervalSince(lastWord) >= 0.25 else { return }
        lastWord = Date()
        sheet.done = got
    }

    private func got(_ u: URL, from p: SharePeer) {
        let size = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        messages.file(u.lastPathComponent, size: size, with: p, mine: false, ok: true)
        sheet.outcome = .init(ok: true, title: L("Received", "Đã nhận"),
                              detail: L("\(u.lastPathComponent) from \(p.name) is in Downloads. It came from the network, so macOS checks it before an app in it can open.",
                                        "\(u.lastPathComponent) từ \(p.name) đã vào Downloads. File đến từ mạng nên macOS sẽ kiểm tra trước khi mở app bên trong."),
                              reveal: u)
        sheet.stage = .done
        show()
    }

    private func lost(_ p: SharePeer) {
        guard sheet.stage == .receiving else { return }
        sheet.outcome = .init(ok: false, title: L("Not received", "Chưa nhận được"),
                              detail: L("The file from \(p.name) did not arrive whole. Nothing was kept.", "File từ \(p.name) không tới trọn vẹn. Không giữ lại gì."))
        sheet.stage = .done
        show()
    }

    func reveal(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]); hide() }

    private func problem(_ s: String) { say(L("Can't receive files", "Không nhận file được"), s) }

    /// A short word from the buddy, outside the sheet.
    private func say(_ title: String, _ detail: String) {
        company?.answer(BuddyNotice(topic: nil, title: title, detail: detail, button: "", place: .none, cue: .dropped))
    }
}
