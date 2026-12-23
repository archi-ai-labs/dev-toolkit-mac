import AppKit
import CoreGraphics
import WebKit

// Work mode, the live side: the main display's modes through CoreGraphics, readings from pmset / ifconfig / pgrep,
// one admin prompt per switch for the root steps, the idle screen saver's preference, the AWDL watch while in Remote,
// and the page bridge.
// The rules (which mode, what is saved, which commands) are in Tools/WorkMode.swift and tested there.

enum WorkDisplay {
    /// `kDisplayModeDefaultFlag` (IOGraphicsTypes.h): the mode macOS picks for this display by default.
    static let defaultFlag: UInt32 = 0x4

    static var main: CGDirectDisplayID { CGMainDisplayID() }

    static func key(_ d: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(d))-\(CGDisplayModelNumber(d))-\(CGDisplaySerialNumber(d))"
    }

    static func info(_ m: CGDisplayMode) -> DisplayMode {
        DisplayMode(width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight, refresh: m.refreshRate)
    }

    /// Every mode the desktop can use, the low-resolution duplicates (non-Retina 1920 × 1200 and the like) included.
    static func all(_ d: CGDirectDisplayID = main) -> [CGDisplayMode] {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return ((CGDisplayCopyAllDisplayModes(d, opts) as? [CGDisplayMode]) ?? []).filter { $0.isUsableForDesktopGUI() }
    }

    static func current(_ d: CGDirectDisplayID = main) -> DisplayMode? { CGDisplayCopyDisplayMode(d).map(info) }

    static func defaults(_ d: CGDirectDisplayID = main) -> [DisplayMode] {
        all(d).filter { $0.ioFlags & defaultFlag != 0 }.map(info)
    }

    /// Switches to the mode that matches `target` exactly (as picked from `all`), kept after a restart.
    static func set(_ target: DisplayMode, on d: CGDirectDisplayID = main) -> Bool {
        guard let mode = all(d).first(where: { info($0) == target }) else { return false }
        if current(d) == target { return true }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, d, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config); return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }
}

extension IdlePreference {
    /// `idleTime` in com.apple.screensaver, for the current user on this Mac (`defaults -currentHost`). No root needed.
    static let live = IdlePreference(read: readLive, write: { value in
        CFPreferencesSetValue(key, value.preference as CFPropertyList?, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return sync() && readLive() == value
    })
    private static func readLive() -> IdleTime? {
        sync()
        return IdleTime(preference: CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost))
    }
    private static let key = "idleTime" as CFString, domain = "com.apple.screensaver" as CFString
    @discardableResult private static func sync() -> Bool {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}

final class WorkMode {
    static let shared = WorkMode()
    static let ecoKey = "workModeEco", targetKey = "workModeDisplay", customKey = "workModeCustom", lockBackKey = "workModeLockBackAt"
    /// For the other Mac: it needs AWDL off too, or its Wi-Fi keeps leaving the channel.
    static let otherMacCommand = "sudo ifconfig awdl0 down"

    let store = WorkStore(url: SupportFolder.url.appendingPathComponent("work-mode.json"))
    private var switcher: WorkSwitch { WorkSwitch(store: store, idle: .live) }

    var eco: Bool {
        get { UserDefaults.standard.bool(forKey: Self.ecoKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.ecoKey) }
    }
    /// The Remote display mode, as `DisplayMode.id`.
    var target: String {
        get { (UserDefaults.standard.string(forKey: Self.targetKey)).flatMap { DisplayMode(id: $0) != nil ? $0 : nil } ?? ModePick.remoteDefault }
        set { UserDefaults.standard.set(newValue, forKey: Self.targetKey) }
    }

    /// Remote applied as Custom: the user's display and Eco. Plain Remote always uses 1920 × 1200 at 60 Hz, no Eco.
    var custom: Bool {
        get { UserDefaults.standard.bool(forKey: Self.customKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.customKey) }
    }
    /// "normal" | "remote" | "custom", as shown.
    var mode: String { !isRemote ? "normal" : custom ? "custom" : "remote" }

    private(set) var saved: WorkSaved?
    var isRemote: Bool { saved != nil }
    private(set) var busy = false
    private(set) var reading: WorkReading?
    /// macOS brought awdl0 back while in Remote (AirDrop opened, a restart…).
    private(set) var awdlBack = false
    /// What the last switch did, when there is something to say (cancelled, a fallback mode, a failure).
    private(set) var note: String?
    /// The note says something failed (red on the page), not just what happened.
    private(set) var noteError = false
    /// When Normal put the automatic lock back; it works again after the next unlock or restart. Kept over a relaunch.
    private var lockBackAt: Date? {
        get { UserDefaults.standard.object(forKey: Self.lockBackKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: Self.lockBackKey) }
    }
    var lockOnce: Bool { !isRemote && lockBackAt != nil }
    var onChange: () -> Void = {}
    private var timer: Timer?

    private init() { saved = store.load() }

    func start() {
        if let at = lockBackAt, let boot = Self.bootTime(), boot > at { lockBackAt = nil }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            guard let self, self.lockBackAt != nil else { return }
            self.lockBackAt = nil; self.onChange()
        }
        refresh()
        watch()
    }

    private static func bootTime() -> Date? {
        var t = timeval(), size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &t, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(t.tv_sec))
    }

    // MARK: Readings (no root)

    private static func run(_ path: String, _ args: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = out
        p.standardError = out
        do { try p.run() } catch { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    static func awdlUp() -> Bool? { WorkParse.interfaceUp(run(WorkPlan.ifconfig, ["awdl0"])) }

    /// A few short commands; call it off the main thread.
    static func read() -> WorkReading {
        let pmset = run(WorkPlan.pmset, ["-g"]), custom = WorkParse.lowPowerBySource(run(WorkPlan.pmset, ["-g", "custom"]))
        let d = WorkDisplay.main
        return WorkReading(sleepDisabled: WorkParse.sleepDisabled(pmset), awdlUp: awdlUp(), lowPower: WorkParse.lowPower(pmset),
                           lowPowerBattery: custom.battery, lowPowerAC: custom.ac,
                           display: WorkDisplay.current(d), displayKey: WorkDisplay.key(d),
                           sharing: !run("/usr/bin/pgrep", ["-x", "screensharingd"]).isEmpty,
                           idleTime: IdlePreference.live.read(), displaySleep: WorkParse.displaySleep(pmset))
    }

    /// `notify: false` for reads the page asked for: telling the page again would make it ask again, forever.
    func refresh(notify: Bool = true, _ done: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Self.read()
            DispatchQueue.main.async {
                self.reading = r
                self.awdlBack = self.isRemote && r.awdlUp == true
                if notify { self.onChange() }
                done?()
            }
        }
    }

    /// While in Remote, every 30 s: is awdl0 up again? Only reads; turning it off waits for a click.
    private func watch() {
        timer?.invalidate(); timer = nil
        guard isRemote else { return }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            DispatchQueue.global(qos: .utility).async {
                let up = Self.awdlUp()
                DispatchQueue.main.async {
                    guard let self, self.isRemote, !self.busy else { return }
                    let back = up == true
                    if back != self.awdlBack { self.awdlBack = back; self.reading?.awdlUp = up; self.onChange() }
                }
            }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Switching

    /// One admin prompt for the whole line. The line holds only fixed paths and digits (tests check: no quotes).
    private static func root(_ script: String, prompt: String) -> RootOutcome {
        let src = "do shell script \"\(script)\" with administrator privileges with prompt \"\(prompt)\""
        let p = Process(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", src]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        do { try p.run() } catch { return .failed(error.localizedDescription) }
        let data = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if p.terminationStatus == 0 { return .ok }
        return text.contains("-128") ? .cancelled : .failed(text.isEmpty ? "osascript \(p.terminationStatus)" : text)
    }

    /// Normal, Remote or Custom (Remote with the user's display and Eco). Cancelling the password prompt changes nothing,
    /// the display and the idle lock included. Only picking a mode stops the lock; the Eco switch leaves it as it is.
    func set(mode: String, eco newEco: Bool? = nil) {
        guard !busy, ["normal", "remote", "custom"].contains(mode) else { return }
        let remote = mode != "normal", custom = mode == "custom"
        let eco = custom ? (newEco ?? self.eco) : false
        let target = DisplayMode(id: custom ? self.target : ModePick.remoteDefault)
        busy = true; note = nil; noteError = false; onChange()
        DispatchQueue.global(qos: .userInitiated).async {
            let before = Self.read(), existing = self.store.load()
            // Normal while nothing of Remote is left: no password, no display change.
            if !remote, existing == nil, !before.sleepDisabled, before.awdlUp != false {
                DispatchQueue.main.async {
                    self.note = L("Already Normal. Nothing changed.", "Đang ở Bình thường. Không có gì thay đổi.")
                    self.refresh { self.busy = false; self.onChange() }
                }
                return
            }
            let script = remote ? WorkPlan.remoteScript(existing: existing, eco: eco, awdl: before.awdlUp != nil)
                                : WorkPlan.normalScript(existing, awdl: before.awdlUp != nil)
            let stopLock = remote && newEco == nil
            let prompt = stopLock ? L("Dev Buddy wants to switch this Mac to Remote mode. It will no longer lock by itself.",
                                      "Dev Buddy muốn chuyển máy sang chế độ Từ xa. Máy sẽ không tự khoá nữa.")
                       : remote ? L("Dev Buddy wants to change Eco in Custom mode.", "Dev Buddy muốn đổi mục Tiết kiệm của chế độ Tuỳ chỉnh.")
                                : L("Dev Buddy wants to switch this Mac back to Normal mode.", "Dev Buddy muốn đưa máy về chế độ Bình thường.")
            let outcome = Self.root(script, prompt: prompt)
            DispatchQueue.main.async {
                switch outcome {
                case .cancelled:
                    self.note = L("Cancelled. Nothing changed.", "Đã huỷ. Không có gì thay đổi.")
                case .failed(let why):
                    self.note = L("Didn't switch fully (Right now shows what changed): ", "Chưa chuyển hết (mục Hiện tại cho biết cái gì đã đổi): ") + why; self.noteError = true
                case .ok:
                    if let newEco { self.eco = newEco }
                    if remote {
                        self.custom = custom
                        let done = self.switcher.remote(after: outcome, existing: existing, before: before, eco: eco, stopLock: stopLock)
                        self.saved = done.saved
                        self.lockBackAt = nil
                        self.note = target.flatMap { self.showRemote($0) }
                        self.say(done.lock)
                    } else {
                        self.note = self.showNormal(existing)
                        let done = self.switcher.normal(after: outcome, existing: existing)
                        self.saved = done.saved
                        self.say(done.lock)
                    }
                }
                self.watch()
                self.refresh { self.busy = false; self.onChange() }
            }
        }
    }

    /// A lock that didn't follow the switch is said before anything else.
    private func say(_ lock: WorkSwitch.Lock) {
        switch lock {
        case .fine: return
        case .lockOnce: lockBackAt = Date(); return   // the card and the menu say it until the next unlock
        case .notStopped: note = L("Automatic lock could not be turned off: this Mac may still lock by itself.",
                                   "Chưa tắt được tự khoá: máy vẫn có thể tự khoá.")
        case .notRestored: note = L("Automatic lock is still off. Choose Normal again, or set it in System Settings › Lock Screen.",
                                    "Tự khoá vẫn đang tắt. Chọn lại Bình thường, hoặc đặt trong Cài đặt hệ thống › Màn hình khoá.")
        }
        noteError = true
    }

    /// In Remote while macOS still starts the screen saver and locks: in Remote since before this existed, or the user set a
    /// time. Never changed without a click.
    var stillLocks: Bool { isRemote && reading?.idleTime.map { !$0.isNever } == true }
    var lockStopped: Bool { isRemote && reading?.idleTime?.isNever == true }

    /// The one-click fix for `stillLocks`. No password: it is the user's own preference.
    func stopLock() {
        guard !busy, let existing = saved else { return }
        note = nil; noteError = false
        let done = switcher.stopLock(existing: existing)
        saved = done.saved
        say(done.lock)
        refresh()
    }

    /// Display → the Remote mode. Says so when the exact mode was not there.
    private func showRemote(_ target: DisplayMode) -> String? {
        guard let pick = ModePick.pick(WorkDisplay.all().map(WorkDisplay.info), target) else {
            return L("No mode of at least 1600 points without Retina: the display was left as it is.",
                     "Không có chế độ rộng từ 1600 điểm mà không Retina: màn hình giữ nguyên.")
        }
        guard WorkDisplay.set(pick.mode) else { return L("The display didn't switch.", "Màn hình chưa đổi được.") }
        return pick.exact ? nil : L("\(target.label) isn't available here; using \(pick.mode.label).",
                                    "Máy không có \(target.label); đang dùng \(pick.mode.label).")
    }

    /// Display → the mode from before Remote, on the same display. Nothing saved: the display's default, but only when
    /// it is at a non-Retina mode now (a Retina mode was picked by the user, not left by Remote).
    private func showNormal(_ saved: WorkSaved?) -> String? {
        let d = WorkDisplay.main, modes = WorkDisplay.all(d).map(WorkDisplay.info)
        if let s = saved?.display {
            guard saved?.displayKey == WorkDisplay.key(d) else {
                return L("The main display is not the one from before Remote: left as it is.", "Màn hình chính không phải màn hình lúc trước: giữ nguyên.")
            }
            if let m = ModePick.restore(modes, s) {
                return WorkDisplay.set(m) ? nil : L("The display didn't switch back.", "Màn hình chưa đổi lại được.")
            }
        }
        guard saved?.display != nil || (WorkDisplay.current(d)?.scale ?? 2) == 1,
              let m = ModePick.fallbackDefault(WorkDisplay.defaults(d)) else { return nil }
        return WorkDisplay.set(m) ? nil : L("The display didn't switch back.", "Màn hình chưa đổi lại được.")
    }

    /// The one-click fix when macOS brought AWDL back.
    func awdlOff() {
        guard !busy else { return }
        busy = true; note = nil; noteError = false; onChange()
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Self.root(WorkPlan.awdlOffScript, prompt: L("Dev Buddy wants to turn AWDL off again.", "Dev Buddy muốn tắt lại AWDL."))
            DispatchQueue.main.async {
                if case .cancelled = outcome { self.note = L("Cancelled. Nothing changed.", "Đã huỷ. Không có gì thay đổi.") }
                if case .failed(let why) = outcome { self.note = L("Didn't switch: ", "Chưa chuyển được: ") + why; self.noteError = true }
                self.refresh { self.busy = false; self.onChange() }
            }
        }
    }

    /// Eco: while in Custom it is applied at once (one prompt), otherwise kept for the next Custom.
    func setEco(_ on: Bool) {
        if mode == "custom" { set(mode: "custom", eco: on) } else { eco = on; onChange() }
    }

    /// A new Custom display mode: while in Custom it is applied at once (no root needed).
    func setTarget(_ id: String) {
        guard let t = DisplayMode(id: id) else { return }
        target = id
        if mode == "custom" { note = showRemote(t); noteError = false }
        refresh()
    }

    // MARK: Page

    func snapshot() -> [String: Any] {
        let current = reading?.display
        var choices = ModePick.choices(WorkDisplay.all().map(WorkDisplay.info))
        // Remote runs at 60 Hz (half the redraws of 120), so the list holds the 60 Hz modes; the saved target always stays.
        choices = choices.filter { $0.hz == 60 || $0.id == target }
        var s: [String: Any] = [
            "mode": mode, "remote": isRemote, "busy": busy, "eco": eco, "target": target, "awdlBack": awdlBack, "lockOnce": lockOnce,
            "choices": choices.map { ["id": $0.id, "label": $0.label] }, "command": Self.otherMacCommand,
        ]
        if let r = reading {
            s["sleepOff"] = r.sleepDisabled
            s["awdl"] = r.awdlUp.map { $0 ? "up" : "down" } ?? "none"
            s["lowPower"] = r.lowPower
            s["sharing"] = r.sharing
            s["stillLocks"] = stillLocks
            s["lockStopped"] = lockStopped
            s["displaySleep"] = r.displaySleep ?? 0
        }
        if let current { s["display"] = current.label }
        if let note { s["note"] = note; s["noteError"] = noteError }
        return s
    }
}

/// Page → app for Settings › Work mode: `{read}`, `{mode: "normal" | "remote" | "custom"}`, `{eco: Bool}`, `{display: id}`,
/// `{awdlOff: true}`, `{stopLock: true}`. Replies with `WorkMode.snapshot()`; switches reply at once with `busy` and the page reads again
/// when `workLoad()` is called after the switch.
final class WorkModeBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        let w = WorkMode.shared
        if let mode = body["mode"] as? String { w.set(mode: mode) }
        else if let on = body["eco"] as? Bool { w.setEco(on) }
        else if let id = body["display"] as? String { w.setTarget(id) }
        else if body["awdlOff"] != nil { w.awdlOff() }
        else if body["stopLock"] != nil { w.stopLock() }
        else if body["read"] != nil { return w.refresh(notify: false) { replyHandler(w.snapshot(), nil) } }
        replyHandler(w.snapshot(), nil)
    }
}
