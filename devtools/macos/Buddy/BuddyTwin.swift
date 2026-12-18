import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ScreenCaptureKit

// Twin: the buddy works beside the person. It sees only the windows of the approved apps and acts on them through
// accessibility and events sent to that one app, so the person's pointer, keyboard and front app stay theirs.
// The rules are the same as MacHands': AgentRun asks AgentGuard before every call to `perform`.

@MainActor final class TwinHands: AgentHands {
    /// Never watched: the person keeps working the whole time.
    let touch = UserTouch()
    private let base: MacHands
    private var apps: [String] = []
    private var pointerAt = CGPoint.zero
    /// The app last acted on: it gets the keys.
    private var current: pid_t?
    /// Windows that were there before the task: the person's, even in an approved app. Never looked at or touched.
    private var theirs = Set<CGWindowID>(), counted = Set<pid_t>()
    /// The window the last picture showed: every point the model gives is in it.
    private var shown: (pid: pid_t, window: CGWindowID)?

    init(base: MacHands) { self.base = base }

    var note: String? {
        """
        Twin mode: you work in the background while the user keeps using the Mac. Each screenshot shows one window of the task, \
        even when it is not on the user's screen. The user's own windows are left out, even those of an approved app: you work only in windows that opened during this task. Clicks and keys go to the approved app alone, without moving the user's pointer \
        or bringing the app to the front, so never use shortcuts that switch apps or Spaces. The menu bar is the user's: use buttons and keyboard shortcuts instead. If a screenshot says there is no window yet, \
        call open_app, or press super+n for a new window if the app is already open (keys go to that app).
        """
    }

    /// A new task: what is open now is the person's.
    func reset() { theirs = []; counted = []; current = nil; shown = nil }

    func working(in apps: [String]) {
        self.apps = apps
        let fresh = pids().subtracting(counted)
        counted.formUnion(fresh)
        let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in all { if let pid = w[kCGWindowOwnerPID as String] as? pid_t, fresh.contains(pid), let id = w[kCGWindowNumber as String] as? CGWindowID { theirs.insert(id) } }
    }
    func find(app name: String) -> AgentTarget? { base.find(app: name) }
    func pointer() -> CGPoint { pointerAt }

    /// The running apps the task may use: never Dev Buddy, never an app that is off limits.
    private func pids() -> Set<pid_t> {
        let bundles = Set(apps.compactMap { base.find(app: $0)?.bundle }.filter { !$0.isEmpty && !AgentGuard.neverApps.contains($0.lowercased()) })
        return Set(NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier != getpid() && bundles.contains($0.bundleIdentifier ?? "") }
            .map(\.processIdentifier))
    }

    /// Ordinary windows, panels and menus; not the menu bar or status items.
    private static func usable(_ layer: Int) -> Bool { (0...101).contains(layer) && layer != 24 && layer != 25 }

    // MARK: Looking

    /// The only place in Twin that captures the screen: the approved apps' windows and nothing else.
    func capture(_ permit: AgentPermit) async throws -> AgentShot {
        guard permit.live else { throw AgentProblem(text: "No approved task is running.") }
        guard Permissions.granted(.screen) else { throw AgentProblem(text: L("Screen Recording is off for Dev Buddy.", "Dev Buddy chưa có quyền Ghi màn hình.")) }
        let mine = pids(), skip = theirs
        // Not only what is on screen: with Stage Manager or on another Space the window is real but shown small, or not at all.
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let order = Self.zOrder()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func real(_ w: SCWindow) -> Bool { w.windowLayer == 0 && w.frame.width >= 200 && w.frame.height >= 150 }
        var windows = content.windows.filter { w in
            guard let pid = w.owningApplication?.processID, mine.contains(pid), !skip.contains(w.windowID) else { return false }
            return real(w)
        }
        // An app with one window (Notes, Mail, Music) never opens another: the person's window is shared,
        // but only while they are in another app.
        var sharing = false
        if windows.isEmpty {
            windows = content.windows.filter { w in
                guard let pid = w.owningApplication?.processID, mine.contains(pid), pid != front else { return false }
                return real(w)
            }
            sharing = !windows.isEmpty
        }
        windows.sort { (order[$0.windowID] ?? .max) < (order[$1.windowID] ?? .max) }
        Self.log("look apps=\(apps) pids=\(mine.sorted()) theirs=\(skip.count) front=\(front ?? 0) sharing=\(sharing) task=" + windows.map { "[\($0.owningApplication?.bundleIdentifier ?? "?") on=\($0.isOnScreen) \(Int($0.frame.width))x\(Int($0.frame.height))]" }.joined(separator: " "))
        // The app last acted on comes first; then the task's window in front.
        guard let win = windows.first(where: { $0.owningApplication?.processID == current }) ?? windows.first, let pid = win.owningApplication?.processID else {
            shown = nil
            return try blank(content.displays, busy: mine.contains(front ?? -1))
        }
        shown = (pid, win.windowID)
        let size = ScreenMap.imageSize(for: win.frame.size), config = SCStreamConfiguration()
        config.width = Int(size.width); config.height = Int(size.height); config.showsCursor = false
        guard permit.live else { throw AgentProblem(text: "No approved task is running.") }
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: win), configuration: config)
        guard permit.live else { throw CancellationError() }
        return AgentShot(png: try Self.png(image), map: ScreenMap(display: win.frame, image: CGSize(width: image.width, height: image.height)))
    }

    /// Front to back, every window, on screen or not.
    private static func zOrder() -> [CGWindowID: Int] {
        let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var order: [CGWindowID: Int] = [:]
        for (i, w) in all.enumerated() { if let id = w[kCGWindowNumber as String] as? CGWindowID, order[id] == nil { order[id] = i } }
        return order
    }

    private static func bounds(_ id: CGWindowID) -> CGRect? {
        guard let w = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let b = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: b)
    }

    /// No window to show: a gray picture that says so, so the model opens a window instead of guessing.
    private func blank(_ displays: [SCDisplay], busy: Bool) throws -> AgentShot {
        let main = displays.first { $0.displayID == CGMainDisplayID() }?.frame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let w = 640, h = 400
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw AgentProblem(text: "blank") }
        ctx.setFillColor(gray: 0.5, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let words = busy
            ? "Twin mode: the user is using this app right now.\nIts windows are theirs until they switch away.\nCall wait for a few seconds, then take a screenshot."
            : "Twin mode: no window of this task yet.\nPress super+n for a new window (keys go to the approved app),\nor call open_app."
        NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white]).draw(in: CGRect(x: 30, y: 30, width: w - 60, height: h - 60))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = ctx.makeImage() else { throw AgentProblem(text: "blank") }
        return AgentShot(png: try Self.png(image), map: ScreenMap(display: CGRect(x: main.minX, y: main.minY, width: 640, height: 400), image: CGSize(width: w, height: h)))
    }

    private static func png(_ image: CGImage) throws -> Data {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw AgentProblem(text: L("Couldn't take the picture.", "Không chụp được màn hình.")) }
        return png
    }

    // MARK: What is there

    /// What the picture showed at this point: a menu the app opened over it, or the window itself.
    private func owner(at p: CGPoint) -> (pid: pid_t, window: CGWindowID, menu: Bool)? {
        guard let shown, NSRunningApplication(processIdentifier: shown.pid) != nil else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list where w[kCGWindowOwnerPID as String] as? pid_t == shown.pid && w[kCGWindowLayer as String] as? Int == 101 {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.contains(p),
                  let id = w[kCGWindowNumber as String] as? CGWindowID, !theirs.contains(id) else { continue }
            return (shown.pid, id, true)
        }
        guard let r = Self.bounds(shown.window), r.contains(p) else { return nil }
        return (shown.pid, shown.window, false)
    }

    private func keyPid() -> pid_t? {
        let mine = pids()
        if let shown, mine.contains(shown.pid) { return shown.pid }
        if let current, mine.contains(current) { return current }
        return nil
    }

    /// The task's window as accessibility knows it.
    private func axWindow(_ pid: pid_t, _ id: CGWindowID) -> AXUIElement? {
        guard let r = Self.bounds(id), let list: [AXUIElement] = AX.get(AX.app(pid), kAXWindowsAttribute) else { return nil }
        return list.first { w in AX.frame(w).map { abs($0.minX - r.minX) < 3 && abs($0.minY - r.minY) < 3 && abs($0.width - r.width) < 3 && abs($0.height - r.height) < 3 } ?? false }
    }

    /// The deepest element of the window at this point, found by walking it: works when the window is not on screen.
    private func walk(_ root: AXUIElement, _ p: CGPoint) -> AXUIElement? {
        var best: AXUIElement?, queue = [root], seen = 0
        while let e = queue.popLast(), seen < 4000 {
            seen += 1
            guard let f = AX.frame(e), f.contains(p) else { continue }
            best = e
            queue = (AX.get(e, kAXChildrenAttribute) as [AXUIElement]?) ?? []
        }
        return best
    }

    /// Hit-tests inside that one app, so the windows of others in front do not count.
    private func element(_ pid: pid_t, _ p: CGPoint, menu: Bool = false) -> AXUIElement? {
        AX.openUp(pid)
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(AX.app(pid), Float(p.x), Float(p.y), &hit) == .success, let hit, menu || ours(hit, pid: pid) { return hit }
        guard !menu, let shown, shown.pid == pid, let w = axWindow(pid, shown.window) else { return nil }
        return walk(w, p)
    }

    /// Whether an element the app answered with sits in one of the task's windows, not in the person's window of the same app.
    private func ours(_ e: AXUIElement, pid: pid_t) -> Bool {
        guard let w: AXUIElement = AX.get(e, kAXWindowAttribute), let f = AX.frame(w) else { return false }
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { i in
            guard i[kCGWindowOwnerPID as String] as? pid_t == pid, let id = i[kCGWindowNumber as String] as? CGWindowID, !theirs.contains(id) || id == shown?.window,
                  let b = i[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return false }
            return abs(r.minX - f.minX) < 3 && abs(r.minY - f.minY) < 3 && abs(r.width - f.width) < 3 && abs(r.height - f.height) < 3
        }
    }

    func targets(_ action: AgentAction) async -> [AgentTarget] {
        switch action {
        case .look, .wait, .openApp: return []
        case .move(let p), .click(let p, _, _, _), .scroll(let p, _, _, _): return [under(p)].compactMap { $0 }
        case .drag(let a, let b, _): let both = [under(a), under(b)].compactMap { $0 }; return both.count == 2 ? both : []
        case .type, .key: return [focused(action)].compactMap { $0 }
        }
    }

    private func under(_ p: CGPoint) -> AgentTarget? {
        guard let (pid, _, menu) = owner(at: p), let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        var t = MacHands.describe(app)
        guard let hit = element(pid, p, menu: menu) else { t.readable = false; return t }
        var other: pid_t = 0
        AXUIElementGetPid(hit, &other)
        if other != pid, let o = NSRunningApplication(processIdentifier: other), !(o.bundleIdentifier ?? "").hasPrefix("com.apple.WebKit") {
            t.readable = false
            return t
        }
        base.fill(&t, from: hit)
        return t
    }

    private func focused(_ action: AgentAction) -> AgentTarget? {
        guard let pid = keyPid(), let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        AX.openUp(pid)
        let root = AX.app(pid)
        // Keys go to the app's focused field: if that is in the person's window, nobody can say where they land.
        // ⌘N only opens a window of the task's own, wherever the focus is.
        if case .key(let k, 1) = action, k.key == "n", k.mods == [.command] { return MacHands.describe(app) }
        guard let e: AXUIElement = AX.get(root, kAXFocusedUIElementAttribute), ours(e, pid: pid) else { return nil }
        var t = MacHands.describe(app)
        base.fill(&t, from: e)
        if IsSecureEventInputEnabled() { t.secure = true }
        if let w: AXUIElement = AX.get(root, kAXFocusedWindowAttribute), let b: AXUIElement = AX.get(w, kAXDefaultButtonAttribute) { t.defaultButton = AX.words(b) }
        return t
    }

    /// The task's last window, for the button under "Done": its app comes to the front with that window on top.
    var result: (pid: pid_t, window: CGWindowID, app: String)? {
        guard let shown, let a = NSRunningApplication(processIdentifier: shown.pid) else { return nil }
        return (shown.pid, shown.window, a.localizedName ?? "")
    }

    static func show(_ r: (pid: pid_t, window: CGWindowID, app: String)) {
        guard let a = NSRunningApplication(processIdentifier: r.pid) else { return }
        AX.openUp(r.pid)
        if let b = bounds(r.window), let list: [AXUIElement] = AX.get(AX.app(r.pid), kAXWindowsAttribute),
           let w = list.first(where: { AX.frame($0).map { abs($0.minX - b.minX) < 3 && abs($0.minY - b.minY) < 3 } ?? false }) {
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        a.activate()
    }

    // MARK: Doing

    func perform(_ action: AgentAction) async throws {
        switch action {
        case .look: return
        case .wait(let s): return try await Task.sleep(for: .seconds(s))
        case .openApp(let name): return try await open(name)
        default: break
        }
        guard Permissions.granted(.accessibility) else { throw AgentProblem(text: L("Accessibility is off for Dev Buddy.", "Dev Buddy chưa có quyền Trợ năng.")) }
        try Task.checkCancellation()
        let nothing = AgentProblem(text: "None of the approved apps has a window there. Take a screenshot.")
        if let shown, theirs.contains(shown.window), NSWorkspace.shared.frontmostApplication?.processIdentifier == shown.pid {
            Self.log("hold: the person is in the shared app")
            throw AgentProblem(text: "The user is using this app right now. Call wait, then take a screenshot.")
        }
        let kind: String = switch action { case .click: "click"; case .drag: "drag"; case .scroll: "scroll"; case .type: "type"; case .key(let k, _): "key \(k.label)"; case .move: "move"; default: "other" }
        defer { Self.log("did \(kind)") }   // never the words typed
        switch action {
        case .move(let p): pointerAt = p
        case .click(let p, let b, let count, let mods):
            pointerAt = p
            guard let (pid, window, menu) = owner(at: p) else { Self.log("click \(Int(p.x)),\(Int(p.y)): no window"); throw nothing }
            current = pid
            if b == .left, count == 1, mods.isEmpty, let e = element(pid, p, menu: menu), press(e) { Self.log("click by accessibility"); break }
            Self.log("click by events")
            let (down, up): (CGEventType, CGEventType) = b == .left ? (.leftMouseDown, .leftMouseUp) : (.rightMouseDown, .rightMouseUp)
            for n in 1...count {
                try mouse(down, p, b, clicks: n, mods, pid, window); try mouse(up, p, b, clicks: n, mods, pid, window)
                if n < count { try await Task.sleep(for: .milliseconds(60)) }
            }
        case .drag(let a, let b, let mods):
            guard let (pid, window, _) = owner(at: a) else { throw nothing }
            current = pid; pointerAt = b
            try mouse(.leftMouseDown, a, .left, clicks: 1, mods, pid, window)
            defer { try? mouse(.leftMouseUp, b, .left, clicks: 1, mods, pid, window) }
            for i in 1...12 {
                let k = Double(i) / 12
                try await Task.sleep(for: .milliseconds(20))
                try Task.checkCancellation()
                try mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), .left, clicks: 1, mods, pid, window)
            }
        case .scroll(let p, let dx, let dy, let mods):
            guard let (pid, window, _) = owner(at: p) else { throw nothing }
            pointerAt = p
            guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { throw AgentProblem(text: "scroll") }
            e.location = p; e.flags = Self.flags(mods)
            Self.send(e, to: pid, window: window)
        case .type(let text):
            guard let pid = keyPid() else { throw nothing }
            for (i, part) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                try Task.checkCancellation()
                if i > 0 { try keyPress(36, [], pid) }
                if part.isEmpty { continue }
                if insert(String(part), pid) { Self.log("type by accessibility"); continue }
                Self.log("type by events")
                for ch in part {
                    let units = Array(String(ch).utf16)
                    for down in [true, false] {
                        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { throw AgentProblem(text: "type") }
                        e.flags = []
                        e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                        Self.send(e, to: pid)
                    }
                    try await Task.sleep(for: .milliseconds(8))
                }
            }
        case .key(let k, let times):
            guard let pid = keyPid() else { throw nothing }
            for _ in 0..<times { try Task.checkCancellation(); try keyPress(k.code, Self.flags(k.mods), pid); try await Task.sleep(for: .milliseconds(25)) }
        case .look, .wait, .openApp: break
        }
        try await Task.sleep(for: .milliseconds(450))   // let the app show the result before the next picture
    }

    /// Buttons, links and menu items are pressed through accessibility; a text field gets the app's focus.
    /// False: nothing to press here, so the click goes as mouse events.
    private func press(_ hit: AXUIElement) -> Bool {
        let pressable = ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton"]
        let fields = ["AXTextField", "AXTextArea", "AXComboBox"]
        var e = hit
        for _ in 0..<5 {
            let role: String = AX.get(e, kAXRoleAttribute) ?? ""
            if fields.contains(role) { return AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success }
            if pressable.contains(role) { return AXUIElementPerformAction(e, kAXPressAction as CFString) == .success }
            guard let up: AXUIElement = AX.get(e, kAXParentAttribute) else { break }
            e = up
        }
        return false
    }

    /// Puts the words where the app's cursor is, without the keyboard. False: the field does not take it this way.
    private func insert(_ text: String, _ pid: pid_t) -> Bool {
        guard let e: AXUIElement = AX.get(AX.app(pid), kAXFocusedUIElementAttribute) else { return false }
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(e, kAXSelectedTextAttribute as CFString, &settable) == .success, settable.boolValue else { return false }
        return AXUIElementSetAttributeValue(e, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }

    private func open(_ name: String) async throws {
        guard let t = find(app: name), !t.bundle.isEmpty,
              let url = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == t.bundle })?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: t.bundle) else {
            throw AgentProblem(text: L("Couldn't open \(name).", "Không mở được \(name)."))
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false   // the front app stays the person's
        do {
            let pid = try await NSWorkspace.shared.openApplication(at: url, configuration: config).processIdentifier
            current = pid
            counted.insert(pid)   // started by the task: its windows are the task's
        }
        catch { Self.log("open \(t.bundle) failed: \(error.localizedDescription)"); throw AgentProblem(text: L("Couldn't open \(name).", "Không mở được \(name).")) }
        Self.log("open \(t.bundle) pid=\(current ?? 0)")
        try await Task.sleep(for: .milliseconds(1200))
    }

    /// What Twin saw, for finding out why it sees nothing: app ids, window sizes and layers. Never titles, text or pictures.
    static func log(_ line: String) {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DevTools")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("twin.log")
        if let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int, size > 200_000 { try? FileManager.default.removeItem(at: file) }
        let text = ISO8601DateFormatter().string(from: Date()) + " " + line + "\n"
        if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
        else { try? Data(text.utf8).write(to: file) }
    }

    private static func flags(_ m: Set<KeyChord.Mod>) -> CGEventFlags {
        var f = CGEventFlags()
        if m.contains(.command) { f.insert(.maskCommand) }
        if m.contains(.shift) { f.insert(.maskShift) }
        if m.contains(.option) { f.insert(.maskAlternate) }
        if m.contains(.control) { f.insert(.maskControl) }
        return f
    }

    /// The only place in Twin that sends an event: to one app, never to the whole system, and each one carries our mark.
    private static func send(_ e: CGEvent, to pid: pid_t, window: CGWindowID? = nil) {
        if let window {
            // The window under the pointer, as the system would have filled it in.
            for field in [91, 92] { if let f = CGEventField(rawValue: UInt32(field)) { e.setIntegerValueField(f, value: Int64(window)) } }
        }
        e.setIntegerValueField(.eventSourceUserData, value: UserTouch.tag)
        e.postToPid(pid)
    }

    private func mouse(_ type: CGEventType, _ p: CGPoint, _ b: AgentAction.Button, clicks: Int, _ mods: Set<KeyChord.Mod>, _ pid: pid_t, _ window: CGWindowID) throws {
        guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: b == .left ? .left : .right) else { throw AgentProblem(text: "mouse") }
        if clicks > 0 { e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        e.flags = Self.flags(mods)
        Self.send(e, to: pid, window: window)
    }

    private func keyPress(_ code: UInt16, _ flags: CGEventFlags, _ pid: pid_t) throws {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { throw AgentProblem(text: "key") }
            e.flags = flags
            Self.send(e, to: pid)
        }
    }
}
