import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ScreenCaptureKit

// The real screen, mouse and keyboard. Decides nothing: AgentRun asks AgentGuard before every call to `perform`.

@MainActor final class MacHands: AgentHands {
    /// Hides the buddy's windows that are in the way of these points (no points: in the way of the keyboard), so a click
    /// or a key never lands on them. Returns how to bring them back.
    var stepAside: ([CGPoint]) -> () -> Void = { _ in {} }
    /// Esc stops the task. It has to let go of the key while the agent itself presses Esc.
    var holdEscape: (Bool) -> Void = { _ in }

    let touch = UserTouch()
    private func mine() throws { try Task.checkCancellation(); if touch.any { throw HandsOff() } }

    // MARK: Looking

    /// The only place in the app that captures the screen.
    func capture(_ permit: AgentPermit) async throws -> AgentShot {
        guard permit.live else { throw AgentProblem(text: "No approved task is running.") }
        guard Permissions.granted(.screen) else { throw AgentProblem(text: L("Screen Recording is off for Dev Buddy.", "Dev Buddy chưa có quyền Ghi màn hình.")) }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let at = CGPoint(x: focusedFrame()?.midX ?? 0, y: focusedFrame()?.midY ?? 0)
        guard let display = content.displays.first(where: { $0.frame.contains(at) }) ?? content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw AgentProblem(text: L("No display to look at.", "Không có màn hình nào để nhìn."))
        }
        // Secrets never enter the picture: password managers, terminals and Dev Buddy itself are left out of it.
        let hidden = content.applications.filter { AgentGuard.neverApps.contains($0.bundleIdentifier.lowercased()) || $0.processID == getpid() }
        let size = ScreenMap.imageSize(for: display.frame.size), config = SCStreamConfiguration()
        config.width = Int(size.width); config.height = Int(size.height); config.showsCursor = true
        guard permit.live else { throw AgentProblem(text: "No approved task is running.") }
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: []), configuration: config)
        guard permit.live else { throw CancellationError() }
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw AgentProblem(text: L("Couldn't take the picture.", "Không chụp được màn hình.")) }
        return AgentShot(png: png, map: ScreenMap(display: display.frame, image: CGSize(width: image.width, height: image.height)))
    }

    private func focusedFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication, let w: AXUIElement = AX.get(AX.app(app.processIdentifier), kAXFocusedWindowAttribute) else { return nil }
        return AX.frame(w)
    }

    func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

    // MARK: What is there

    func find(app name: String) -> AgentTarget? {
        let want = AgentGuard.plain(name)
        guard !want.isEmpty else { return nil }
        if let a = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && Self.names($0.localizedName, $0.bundleURL).contains { AgentGuard.plain($0) == want } }) {
            return Self.describe(a)
        }
        return Self.installed().first { $0.names.contains { AgentGuard.plain($0) == want } }.map {
            AgentTarget(app: $0.names[0], otherNames: Array($0.names.dropFirst()), bundle: $0.bundle, own: $0.bundle == Bundle.main.bundleIdentifier)
        }
    }

    /// Where an app is, by any of its names: an installed one first, else one that runs from somewhere else.
    static func url(app name: String) -> URL? {
        let want = AgentGuard.plain(name)
        guard !want.isEmpty else { return nil }
        return installed().first { $0.names.contains { AgentGuard.plain($0) == want } }?.url
            ?? NSWorkspace.shared.runningApplications.first { names($0.localizedName, $0.bundleURL).contains { AgentGuard.plain($0) == want } }?.bundleURL
    }

    private static func names(_ shown: String?, _ url: URL?) -> [String] {
        var n = [shown ?? ""]
        if let url {
            n.append(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
            n.append(url.deletingPathExtension().lastPathComponent)
            if let b = Bundle(url: url) { n += ["CFBundleDisplayName", "CFBundleName"].compactMap { b.object(forInfoDictionaryKey: $0) as? String } }
        }
        var seen = Set<String>()
        return n.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func installed() -> [(names: [String], bundle: String, url: URL)] {
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices/Applications", NSHomeDirectory() + "/Applications"]
        return folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: $0), includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "app" }
            .map { (names(nil, $0), Bundle(url: $0)?.bundleIdentifier ?? "", $0) }
            .filter { !$0.0.isEmpty }
    }

    static func describe(_ a: NSRunningApplication) -> AgentTarget {
        let n = names(a.localizedName, a.bundleURL)
        return AgentTarget(app: n.first ?? "", otherNames: Array(n.dropFirst()), bundle: a.bundleIdentifier ?? "", own: a.processIdentifier == getpid())
    }

    func targets(_ action: AgentAction) async -> [AgentTarget] {
        let back = stepAside(action.points); defer { back() }
        try? await Task.sleep(for: .milliseconds(30))
        switch action {
        case .look, .wait, .openApp: return []
        case .move(let p), .click(let p, _, _, _), .scroll(let p, _, _, _): return [under(p)].compactMap { $0 }
        case .drag(let a, let b, _): let both = [under(a), under(b)].compactMap { $0 }; return both.count == 2 ? both : []
        case .type, .key: return [focused()].compactMap { $0 }
        }
    }

    private func under(_ p: CGPoint) -> AgentTarget? {
        // The window server knows whose window is on top; accessibility knows what is in it.
        // Neither window: the menu bar or the desktop, where accessibility alone knows.
        let top = Self.windowOwner(at: p)
        if let top { AX.openUp(top) }
        var hit: AXUIElement?
        let root = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(root, 0.5)
        guard AXUIElementCopyElementAtPosition(root, Float(p.x), Float(p.y), &hit) == .success, let hit else {
            guard let top, let app = NSRunningApplication(processIdentifier: top) else { return nil }
            var t = Self.describe(app)
            t.readable = false
            return t
        }
        var other: pid_t = 0
        AXUIElementGetPid(hit, &other)
        let pid = top ?? other
        if top != nil, Self.isHelper(other) { other = pid }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        var t = Self.describe(app)
        // Two answers about who is there (a panel of a helper process): judge the stricter way, as unreadable.
        if other != pid, let o = NSRunningApplication(processIdentifier: other), o.bundleIdentifier != app.bundleIdentifier {
            if AgentGuard.neverApps.contains((o.bundleIdentifier ?? "").lowercased()) { return Self.describe(o) }
            t.readable = false
            return t
        }
        fill(&t, from: hit)
        return t
    }

    private static func windowOwner(at p: CGPoint) -> pid_t? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list {   // front to back
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.contains(p),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01, let pid = w[kCGWindowOwnerPID as String] as? pid_t else { continue }
            // Dock and Window Server keep clear, screen-sized windows on top of everything.
            let owner = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            if owner == nil || (owner == "com.apple.dock" && r.height > 400) { continue }
            return pid
        }
        return nil
    }

    /// Web content lives in a helper process without a name of its own: it belongs to the browser around it.
    private static func isHelper(_ pid: pid_t) -> Bool {
        guard let a = NSRunningApplication(processIdentifier: pid) else { return true }
        return (a.bundleIdentifier ?? "").hasPrefix("com.apple.WebKit")
    }

    /// Who gets the keys. Not always the app in front: a floating panel (a launcher, a password manager's quick access) can
    /// hold the keyboard while another app is active, so ask the system, not the app. No answer: nil, and the person is asked.
    private func focused() -> AgentTarget? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        AX.openUp(front.processIdentifier)
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        guard let e: AXUIElement = AX.get(system, kAXFocusedUIElementAttribute) else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(e, &pid)
        if Self.isHelper(pid) { pid = front.processIdentifier }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        var t = Self.describe(app)
        if NSApp.keyWindow != nil { t.own = true }
        let root = AX.app(pid)
        fill(&t, from: e)
        if IsSecureEventInputEnabled() { t.secure = true }
        if let w: AXUIElement = AX.get(root, kAXFocusedWindowAttribute), let b: AXUIElement = AX.get(w, kAXDefaultButtonAttribute) { t.defaultButton = AX.words(b) }
        return t
    }

    /// Role and name of the thing pressed. Words inside a button belong to the button, so climb to it.
    func fill(_ t: inout AgentTarget, from hit: AXUIElement) {
        t.role = AX.get(hit, kAXRoleAttribute) ?? ""
        t.secure = (AX.get(hit, kAXSubroleAttribute) as String?) == (kAXSecureTextFieldSubrole as String)
        var parts = [AX.words(hit)], e = hit
        let pressable = ["AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton"]
        for _ in 0..<5 where !pressable.contains(t.role) {
            guard let up: AXUIElement = AX.get(e, kAXParentAttribute) else { break }
            let role: String = AX.get(up, kAXRoleAttribute) ?? ""
            if pressable.contains(role) { t.role = role; parts.append(AX.words(up)); break }
            e = up
        }
        t.label = String(parts.filter { !$0.isEmpty }.joined(separator: " ").prefix(120))
        let vague = ["", "AXWindow", "AXApplication", "AXGroup", "AXUnknown", "AXWebArea"]
        t.readable = !(vague.contains(t.role) && t.label.isEmpty)
    }

    // MARK: Doing

    func perform(_ action: AgentAction) async throws {
        switch action {
        case .look: return
        case .wait(let s): return try await Task.sleep(for: .seconds(s))
        case .openApp(let name): return try await open(name)
        default: break
        }
        guard Permissions.granted(.accessibility) else { throw AgentProblem(text: L("Dev Buddy is not allowed to click and type yet: Settings › Permissions.", "Dev Buddy chưa được phép gõ và bấm hộ: Cài đặt › Quyền.")) }
        let back = stepAside(action.points); defer { back() }
        try await Task.sleep(for: .milliseconds(30))
        try mine()
        switch action {
        case .move(let p): try mouse(.mouseMoved, p)
        case .click(let p, let b, let count, let mods):
            let (down, up): (CGEventType, CGEventType) = b == .left ? (.leftMouseDown, .leftMouseUp) : (.rightMouseDown, .rightMouseUp)
            try mouse(.mouseMoved, p)
            try await Task.sleep(for: .milliseconds(40))
            try mine()
            for n in 1...count {
                try mouse(down, p, b, clicks: n, mods); try mouse(up, p, b, clicks: n, mods)
                if n < count { try await Task.sleep(for: .milliseconds(60)) }
            }
        case .drag(let a, let b, let mods):
            try mouse(.mouseMoved, a); try mouse(.leftMouseDown, a, .left, clicks: 1, mods)
            // Let go of the button even when stopped halfway.
            defer { try? mouse(.leftMouseUp, b, .left, clicks: 1, mods) }
            for i in 1...12 {
                let k = Double(i) / 12
                try await Task.sleep(for: .milliseconds(20))
                try mine()
                try mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), .left, clicks: 1, mods)
            }
        case .scroll(let p, let dx, let dy, let mods):
            try mouse(.mouseMoved, p)
            guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { throw AgentProblem(text: "scroll") }
            e.flags = Self.flags(mods); Self.send(e)
        case .type(let text):
            for ch in text {
                try mine()
                if ch.isNewline { try keyPress(36, []) } else {
                    let units = Array(String(ch).utf16)
                    for down in [true, false] {
                        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { throw AgentProblem(text: "type") }
                        e.flags = []
                        e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                        Self.send(e)
                    }
                }
                try await Task.sleep(for: .milliseconds(8))
            }
        case .key(let k, let times):
            if k.key == "escape" { holdEscape(false) }
            defer { if k.key == "escape" { holdEscape(true) } }
            for _ in 0..<times { try mine(); try keyPress(k.code, Self.flags(k.mods)); try await Task.sleep(for: .milliseconds(25)) }
            if k.key == "escape" { try await Task.sleep(for: .milliseconds(80)) }
        case .look, .wait, .openApp: break
        }
        try await Task.sleep(for: .milliseconds(450))   // let the app show the result before the next picture
    }

    private func open(_ name: String) async throws {
        guard let t = find(app: name) else { throw AgentProblem(text: L("\(name) isn't on this Mac.", "Máy này không có \(name).")) }
        let url = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == t.bundle && !t.bundle.isEmpty }?.bundleURL ?? Self.installed().first { $0.bundle == t.bundle }?.url
        guard let url else { throw AgentProblem(text: L("Couldn't open \(name).", "Không mở được \(name).")) }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do { _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config) } catch { throw AgentProblem(text: L("Couldn't open \(name).", "Không mở được \(name).")) }
        try await Task.sleep(for: .milliseconds(1200))
    }

    static func flags(_ m: Set<KeyChord.Mod>) -> CGEventFlags {
        var f = CGEventFlags()
        if m.contains(.command) { f.insert(.maskCommand) }
        if m.contains(.shift) { f.insert(.maskShift) }
        if m.contains(.option) { f.insert(.maskAlternate) }
        if m.contains(.control) { f.insert(.maskControl) }
        return f
    }

    /// The only place that posts an event: each one carries our mark.
    private static func send(_ e: CGEvent) {
        e.setIntegerValueField(.eventSourceUserData, value: UserTouch.tag)
        e.post(tap: .cghidEventTap)
    }

    private func mouse(_ type: CGEventType, _ p: CGPoint, _ b: AgentAction.Button = .left, clicks: Int = 0, _ mods: Set<KeyChord.Mod> = []) throws {
        guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: b == .left ? .left : .right) else { throw AgentProblem(text: "mouse") }
        if clicks > 0 { e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        e.flags = Self.flags(mods)
        Self.send(e)
    }

    private func keyPress(_ code: UInt16, _ flags: CGEventFlags) throws {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { throw AgentProblem(text: "key") }
            e.flags = flags
            Self.send(e)
        }
    }
}

/// Small accessibility reads with a short timeout, so a busy app cannot freeze the menu bar app.
enum AX {
    static func app(_ pid: pid_t) -> AXUIElement {
        let e = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(e, 0.5)
        return e
    }
    static func get<T>(_ e: AXUIElement, _ attribute: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attribute as CFString, &v) == .success, let v else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(v) == AXUIElementGetTypeID() ? (v as! T) : nil }
        return v as? T
    }
    static func words(_ e: AXUIElement) -> String {
        var w = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].compactMap { get(e, $0) as String? }
        if (get(e, kAXRoleAttribute) as String?) == kAXStaticTextRole, let v: String = get(e, kAXValueAttribute) { w.append(v) }
        if let t: AXUIElement = get(e, kAXTitleUIElementAttribute), let v: String = get(t, kAXValueAttribute) { w.append(v) }
        return w.filter { !$0.isEmpty }.joined(separator: " ")
    }
    static func frame(_ e: AXUIElement) -> CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv: AXValue = value(e, kAXPositionAttribute), let sv: AXValue = value(e, kAXSizeAttribute), AXValueGetValue(pv, .cgPoint, &p), AXValueGetValue(sv, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
    private static func value(_ e: AXUIElement, _ a: String) -> AXValue? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        return (v as! AXValue)
    }
    /// Electron apps describe their windows only after being asked.
    static func openUp(_ pid: pid_t) { AXUIElementSetAttributeValue(app(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue) }
}

/// Sends the agent's turns to Claude. One retry when the service is busy; never past the task's deadline.
@MainActor final class ClaudeBrain: AgentBrain {
    // One model for the whole task: its thinking goes back to it on every turn.
    private let key: String, model: ClaudeModel
    init(key: String, model: ClaudeModel) { self.key = key; self.model = model }

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil
        return URLSession(configuration: c)
    }()

    func next(_ messages: [[String: Any]], within seconds: Double) async throws -> AgentReply {
        let request = try AgentAPI.turnRequest(messages, key: key, model: model), end = ProcessInfo.processInfo.systemUptime + seconds
        for attempt in 0..<2 {
            let (status, data) = try await Self.send(request, within: end - ProcessInfo.processInfo.systemUptime)
            if status == 200 {
                AISpend.shared.add(.of(data), id: "claude")
                guard let r = AgentReply(data) else { throw AgentProblem(text: L("The answer came back unreadable.", "Câu trả lời không đọc được.")) }
                return r
            }
            guard attempt == 0, status == 429 || status >= 500 else { throw AgentProblem(text: ChatProviders.problem("Anthropic", status: status, body: data)) }
            try await Task.sleep(for: .seconds(3))
        }
        throw AgentProblem(text: "unreachable")
    }

    static func send(_ request: URLRequest, within seconds: Double) async throws -> (Int, Data) {
        try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            group.addTask {
                do {
                    let (data, response) = try await session.data(for: request)
                    return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
                } catch let e as URLError where e.code != .cancelled {
                    throw AgentProblem(text: L("Couldn't reach the service: \(e.localizedDescription)", "Không kết nối được: \(e.localizedDescription)"))
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(max(0.1, seconds)))
                throw AgentProblem(text: L("No answer in time.", "Chờ trả lời quá lâu."))
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}
