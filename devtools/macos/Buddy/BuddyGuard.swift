import CoreGraphics
import Foundation

// What the agent may do, decided in code before every single action. Pure rules, tested in Tests/Buddy.

/// A key with its modifiers, from the model's spelling ("super+s", "Return").
struct KeyChord: Equatable {
    enum Mod: String, CaseIterable { case command, shift, option, control }
    var mods: Set<Mod>
    var key: String       // canonical, lower case
    var code: UInt16

    private static let modNames: [String: Mod] = ["super": .command, "cmd": .command, "command": .command, "meta": .command, "win": .command,
                                                  "shift": .shift, "alt": .option, "option": .option, "ctrl": .control, "control": .control]
    private static let alias = ["enter": "return", "kp_enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete",
                                "page_up": "pageup", "prior": "pageup", "page_down": "pagedown", "next": "pagedown", " ": "space",
                                "minus": "-", "equal": "=", "plus": "=", "comma": ",", "period": ".", "slash": "/", "backslash": "\\", "semicolon": ";",
                                "apostrophe": "'", "grave": "`", "bracketleft": "[", "bracketright": "]"]
    private static let codes: [String: UInt16] = {
        var c: [String: UInt16] = ["return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53, "forwarddelete": 117, "home": 115, "end": 119,
                                   "pageup": 116, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
                                   "=": 24, "-": 27, "]": 30, "[": 33, "'": 39, ";": 41, "\\": 42, ",": 43, "/": 44, ".": 47, "`": 50]
        for (k, v) in zip("asdfhgzxcv", 0...9) { c[String(k)] = UInt16(v) }
        for (k, v) in zip("bqweryt", 11...17) { c[String(k)] = UInt16(v) }
        for (k, v) in [("1", 18), ("2", 19), ("3", 20), ("4", 21), ("6", 22), ("5", 23), ("9", 25), ("7", 26), ("8", 28), ("0", 29), ("o", 31), ("u", 32), ("i", 34), ("p", 35), ("l", 37), ("j", 38), ("k", 40), ("n", 45), ("m", 46)] { c[k] = UInt16(v) }
        for (i, v) in [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].enumerated() { c["f\(i + 1)"] = UInt16(v) }
        return c
    }()

    static func mods(_ text: String?) -> Set<Mod>? {
        guard let text, !text.isEmpty else { return [] }
        let found = text.split(separator: "+").map { modNames[$0.lowercased()] }
        return found.contains(nil) ? nil : Set(found.compactMap { $0 })
    }

    init?(_ text: String) {
        // "ctrl++" and "+" mean the plus key itself.
        var parts = text.hasSuffix("+") && text.count > 1 ? text.dropLast(2).split(separator: "+").map(String.init) + ["plus"] : text == "+" ? ["plus"] : text.split(separator: "+").map(String.init)
        guard let last = parts.popLast(), let mods = Self.mods(parts.joined(separator: "+")) else { return nil }
        let low = last == " " ? " " : last.lowercased(), key = Self.alias[low] ?? low
        guard let code = Self.codes[key] else { return nil }
        self.mods = mods.union(last == "plus" || last == "+" ? [.shift] : last.count == 1 && last != low ? [.shift] : [])
        self.key = key; self.code = code
    }

    var label: String {
        let m: [(Mod, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let names = ["return": "Return", "escape": "Esc", "delete": "⌫", "tab": "Tab", "space": "Space"]
        return m.filter { mods.contains($0.0) }.map(\.1).joined() + (names[key] ?? key.uppercased())
    }
}

/// One thing to do, with points already in screen coordinates (origin at the top left of the main display).
enum AgentAction: Equatable {
    enum Button: String { case left, right }
    case look
    case wait(Double)
    case move(CGPoint)
    case click(CGPoint, Button, count: Int, Set<KeyChord.Mod>)
    case drag(CGPoint, CGPoint, Set<KeyChord.Mod>)
    case scroll(CGPoint, dx: Int, dy: Int, Set<KeyChord.Mod>)
    case type(String)
    case key(KeyChord, times: Int)
    case openApp(String)

    /// Looking and waiting change nothing and do not count as a step.
    var acts: Bool { switch self { case .look, .wait: false; default: true } }

    /// The places it touches. Empty for the keyboard.
    var points: [CGPoint] {
        switch self {
        case .move(let p), .click(let p, _, _, _), .scroll(let p, _, _, _): [p]
        case .drag(let a, let b, _): [a, b]
        default: []
        }
    }

    var label: String {
        switch self {
        case .look: L("look at the screen", "nhìn màn hình")
        case .wait(let s): L("wait \(Int(s)) s", "chờ \(Int(s)) giây")
        case .move: L("move the pointer", "di chuột")
        case .click(_, let b, let n, _): b == .right ? L("right-click", "bấm chuột phải") : n > 1 ? L("double-click", "bấm đúp") : L("click", "bấm")
        case .drag: L("drag", "kéo")
        case .scroll: L("scroll", "cuộn")
        case .type(let t): L("type “\(t.prefix(60))”", "gõ “\(t.prefix(60))”")
        case .key(let k, _): L("press \(k.label)", "bấm phím \(k.label)")
        case .openApp(let n): L("open \(n)", "mở \(n)")
        }
    }
}

/// How the last picture the model saw maps to the display it was taken from.
struct ScreenMap: Equatable {
    var display: CGRect    // global points, top-left origin
    var image: CGSize      // pixels sent to the model

    static func imageSize(for display: CGSize, longEdge: CGFloat = 1280) -> CGSize {
        let k = min(1, longEdge / max(display.width, display.height))
        return CGSize(width: (display.width * k).rounded(), height: (display.height * k).rounded())
    }
    func point(_ x: Double, _ y: Double) -> CGPoint? {
        guard x.isFinite, y.isFinite, x >= 0, y >= 0, x < image.width, y < image.height else { return nil }
        return CGPoint(x: display.minX + (x + 0.5) * display.width / image.width, y: display.minY + (y + 0.5) * display.height / image.height)
    }
}

struct BadCall: Error, Equatable { var why: String }

extension AgentAction {
    static let maxWait = 10.0, maxText = 2_000

    /// Reads one call of the computer toolset. Anything unknown or out of range is refused, never guessed.
    static func read(_ name: String, _ input: [String: Any], map: ScreenMap?, pointer: CGPoint) throws -> AgentAction {
        func at(_ field: String, optional: Bool = false) throws -> CGPoint {
            guard let raw = input[field] else {
                if optional { return pointer }
                throw BadCall(why: "\(field) is missing")
            }
            guard let map else { throw BadCall(why: "Take a screenshot first") }
            guard let n = raw as? [NSNumber], n.count == 2, let p = map.point(n[0].doubleValue, n[1].doubleValue) else {
                throw BadCall(why: "\(field) is outside the screenshot (\(Int(map.image.width))x\(Int(map.image.height)))")
            }
            return p
        }
        func mods() throws -> Set<KeyChord.Mod> {
            guard let m = KeyChord.mods(input["text"] as? String) else { throw BadCall(why: "Unknown modifier key") }
            return m
        }
        switch name {
        case "screenshot": return .look
        case "wait":
            guard let s = (input["duration"] as? NSNumber)?.doubleValue, s >= 0 else { throw BadCall(why: "duration is missing") }
            return .wait(min(s, maxWait))
        case "mouse_move": return .move(try at("coordinate"))
        case "left_click": return .click(try at("coordinate", optional: true), .left, count: 1, try mods())
        case "double_click": return .click(try at("coordinate", optional: true), .left, count: 2, try mods())
        case "triple_click": return .click(try at("coordinate", optional: true), .left, count: 3, try mods())
        case "right_click": return .click(try at("coordinate", optional: true), .right, count: 1, try mods())
        case "left_click_drag": return .drag(try at("start_coordinate"), try at("coordinate"), try mods())
        case "scroll":
            guard let n = (input["scroll_amount"] as? NSNumber)?.intValue, n > 0 else { throw BadCall(why: "scroll_amount is missing") }
            let k = min(n, 30), p = try at("coordinate", optional: true), m = try mods()
            switch input["scroll_direction"] as? String {
            case "up": return .scroll(p, dx: 0, dy: k, m)
            case "down": return .scroll(p, dx: 0, dy: -k, m)
            case "left": return .scroll(p, dx: k, dy: 0, m)
            case "right": return .scroll(p, dx: -k, dy: 0, m)
            default: throw BadCall(why: "scroll_direction must be up, down, left or right")
            }
        case "type":
            guard let t = input["text"] as? String, !t.isEmpty else { throw BadCall(why: "text is missing") }
            guard t.count <= maxText else { throw BadCall(why: "Type at most \(maxText) characters at a time") }
            return .type(t)
        case "key":
            guard let t = input["text"] as? String, let k = KeyChord(t) else { throw BadCall(why: "Unknown key") }
            return .key(k, times: min(max((input["repeat"] as? NSNumber)?.intValue ?? 1, 1), 50))
        default: throw BadCall(why: "\(name) is not available")
        }
    }
}

/// What an action would land on.
struct AgentTarget: Equatable {
    var app = ""                    // the name macOS shows
    var otherNames: [String] = []   // file name and so on: an app has an English and a local name
    var bundle = ""
    var role = ""                   // accessibility role, "" when it could not be read
    var label = ""
    var readable = true
    var secure = false              // a password field, or macOS has locked keyboard input to one
    var defaultButton = ""          // what Return would press
    var own = false                 // one of Dev Buddy's windows
}

enum Verdict: Equatable {
    case go
    /// Pause and ask. Approval covers this one action.
    case ask(String)
    /// Never done by the agent, whatever anyone clicks. The person can do it themselves and let it go on.
    case never(String)
    /// An app outside the approved plan.
    case newApp(String)
    /// Not done and nobody is disturbed: the model is told why and finds another way.
    case tell(String)
}

enum AgentGuard {
    /// Secrets, shells and the macOS security windows. Dev Buddy is here too: the agent must not press its own Approve button.
    static let neverApps: Set<String> = [
        "com.apple.keychainaccess", "com.apple.passwords", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.lastpass.lastpassmacdesktop", "com.dashlane.dashlanephonefinal", "org.keepassxc.keepassxc", "me.proton.pass.electron",
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
        "com.apple.scripteditor2", "com.apple.automator", "com.apple.securityagent", "com.apple.loginwindow", "com.apple.localauthentication.uiagent",
        "com.apple.coreservices.uiagent", "com.apple.accessibility.universalaccessauthwarn", "com.apple.usernotificationcenter", "com.apple.tccd",
        "com.ledger.live", "io.trezor.trezorsuite", "com.electron.exodus", "exodusmovement.exodus", "local.devtools.menubar",
    ]
    /// Approved as part of a plan, every change in them is still asked about.
    static let askApps: Set<String> = ["com.apple.systempreferences", "com.apple.installer", "com.apple.diskutility", "com.apple.migrateassistant", "com.apple.archiveutility",
                                       "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92", "com.apple.dt.xcode", "com.anthropic.claudefordesktop"]
    /// Dev Buddy' own global shortcuts, set by the app. Pressed by the agent they would open the clipboard history or paste.
    nonisolated(unsafe) static var ownShortcuts: () -> [(code: UInt16, mods: Set<KeyChord.Mod>)] = { [] }
    /// Return sends here.
    static let messaging: Set<String> = ["com.apple.mobilesms", "com.apple.mail", "com.microsoft.outlook", "com.tinyspeck.slackmacgap", "ru.keepcoder.telegram", "com.tdesktop.telegram",
                                         "net.whatsapp.whatsapp", "com.vng.zalo", "com.hnc.discord", "com.microsoft.teams2", "com.facebook.archon", "org.whispersystems.signal-desktop", "us.zoom.xos"]
    static let browsers: Set<String> = ["com.apple.safari", "com.google.chrome", "org.mozilla.firefox", "company.thebrowser.browser", "com.microsoft.edgemac", "com.brave.browser", "com.operasoftware.opera", "com.vivaldi.vivaldi"]

    /// Words on a button that commit to something. Compared without case, as whole words.
    static let heavyWords = [
        "send", "reply all", "post", "publish", "share", "submit", "delete", "remove", "erase", "trash", "discard", "don't save", "dont save", "empty", "reset", "uninstall", "install",
        "buy", "pay", "purchase", "order", "checkout", "subscribe", "transfer", "withdraw", "donate", "sign", "approve", "authorize", "allow", "grant", "accept", "agree", "confirm",
        "log out", "sign out", "shut down", "restart", "unsubscribe", "block", "merge", "deploy", "replace", "overwrite",
        "gửi", "đăng bài", "đăng tải", "xuất bản", "chia sẻ", "nộp", "xoá", "xóa", "gỡ", "thùng rác", "bỏ thay đổi", "không lưu", "đặt lại", "cài đặt ngay", "gỡ cài đặt",
        "mua", "thanh toán", "đặt hàng", "đăng ký gói", "chuyển tiền", "chuyển khoản", "rút tiền", "nạp tiền", "ký", "phê duyệt", "cho phép", "cấp quyền", "chấp nhận", "đồng ý", "xác nhận",
        "đăng xuất", "tắt máy", "khởi động lại", "chặn", "thay thế", "ghi đè",
    ].map(words)

    /// Lower case words with single spaces. Accents stay: without them "gỡ" (remove) would match every "Go" button.
    static func words(_ s: String) -> String {
        let letters = s.precomposedStringWithCanonicalMapping.lowercased().map { (c: Character) -> Character in c.isLetter || c.isNumber ? c : " " }
        return String(letters).split(separator: " ").joined(separator: " ")
    }

    /// Also without accents, for comparing app names.
    static func plain(_ s: String) -> String {
        words(s.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)).replacingOccurrences(of: "đ", with: "d")
    }

    static func heavy(_ label: String) -> Bool {
        let t = " " + words(String(label.prefix(120))) + " "
        return heavyWords.contains { t.contains(" \($0) ") }
    }

    static func approved(_ t: AgentTarget, apps: [String]) -> Bool {
        let names = Set(([t.app] + t.otherNames).map(plain)).subtracting([""])
        return apps.contains { names.contains(plain($0)) }
    }

    /// `targets`: what is under each point, or what has the keyboard. Every one of them has to pass.
    static func check(_ action: AgentAction, targets: [AgentTarget], apps: [String]) -> Verdict {
        if case .look = action { return .go }
        if case .wait = action { return .go }
        guard !targets.isEmpty else { return .ask(L("I can't tell what this would land on.", "Tôi không biết thao tác này sẽ chạm vào đâu.")) }
        // The strictest answer wins, so one harmless end of a drag cannot hide the other.
        return targets.map { one(action, $0, apps) }.max { weight($0) < weight($1) } ?? .go
    }

    private static func weight(_ v: Verdict) -> Int {
        switch v { case .go: 0; case .ask: 1; case .newApp: 2; case .tell: 3; case .never: 4 }
    }

    private static func one(_ action: AgentAction, _ t: AgentTarget, _ apps: [String]) -> Verdict {
        if t.own { return .tell("A window of Dev Buddy is there. It is the user's control panel for you and off limits.") }
        let bundle = t.bundle.lowercased()
        if neverApps.contains(bundle) { return .never(L("\(t.app) is off limits for me.", "\(t.app) nằm ngoài phạm vi tôi được đụng vào.")) }
        if case .move = action { return .go }
        if ["com.apple.dock", "com.apple.spotlight", "com.apple.controlcenter"].contains(bundle) { return .tell("Do not use the Dock, Spotlight or Control Center. Use open_app.") }
        if case .key(let k, _) = action, ownShortcuts().contains(where: { $0.code == k.code && $0.mods == k.mods }) {
            return .tell("\(k.label) is a shortcut of Dev Buddy and off limits. Use the menu or a button instead.")
        }
        let keyboard: Bool = switch action { case .type, .key: true; default: false }
        if keyboard, t.secure { return .never(L("This is a password field. Only you type there.", "Đây là ô mật khẩu, chỉ bạn mới gõ vào được.")) }
        if !approved(t, apps: apps) { return .newApp(t.app.isEmpty ? L("an unknown app", "một app không rõ tên") : t.app) }

        if case .scroll = action { return .go }
        if case .openApp = action { return .go }
        if askApps.contains(bundle) { return .ask(L("Changes in \(t.app) are asked about one by one.", "Mỗi thao tác trong \(t.app) đều phải hỏi bạn.")) }

        switch action {
        case .click, .drag:
            guard t.readable else { return .ask(L("\(t.app) doesn't say what this button is.", "\(t.app) không cho biết nút này là gì.")) }
            if heavy(t.label) { return .ask(L("This presses “\(t.label.prefix(60))” in \(t.app).", "Thao tác này bấm “\(t.label.prefix(60))” trong \(t.app).")) }
            if t.label.isEmpty, ["AXButton", "AXImage", "AXLink", "AXMenuButton", "AXPopUpButton"].contains(t.role) { return .ask(L("This button in \(t.app) has no name.", "Nút này trong \(t.app) không có tên.")) }
        case .type(let text):
            if let why = riskyText(text) { return why }
            // Tab, Esc and the like move to another control, and what follows would land there unseen. As a key of its own, the new place is checked.
            if text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && !Character($0).isNewline }) {
                return .tell("Type plain text only. Press Tab, Escape or any other key with a separate key action, then look again.")
            }
            if t.role == "AXButton", t.label.isEmpty || heavy(t.label), text.contains(where: \.isWhitespace) {
                return .ask(L("This presses “\(t.label)” in \(t.app).", "Phím này bấm “\(t.label)” trong \(t.app)."))
            }
            if text.contains(where: \.isNewline), let why = returnKey(t, bundle) { return .ask(why) }
        case .key(let k, _):
            if let why = riskyKey(k) { return .ask(why) }
            if k.key == "return", let why = returnKey(t, bundle) { return .ask(why) }
            if k.key == "space" || k.key == "return", t.role == "AXButton", t.label.isEmpty || heavy(t.label) {
                return .ask(L("This presses “\(t.label)” in \(t.app).", "Phím này bấm “\(t.label)” trong \(t.app)."))
            }
        default: break
        }
        return .go
    }

    private static func returnKey(_ t: AgentTarget, _ bundle: String) -> String? {
        if messaging.contains(bundle) { return L("Return may send a message in \(t.app).", "Phím Return có thể gửi tin trong \(t.app).") }
        if browsers.contains(bundle), !t.readable || t.role == "AXTextArea" || t.role.isEmpty {
            return L("Return may post what is typed in \(t.app).", "Phím Return có thể đăng phần vừa gõ trong \(t.app).")
        }
        if heavy(t.defaultButton) { return L("Return presses “\(t.defaultButton)” in \(t.app).", "Phím Return sẽ bấm “\(t.defaultButton)” trong \(t.app).") }
        return nil
    }

    private static func riskyKey(_ k: KeyChord) -> String? {
        let cmd = k.mods.contains(.command)
        let risky = (cmd && ["delete", "forwarddelete", "q", "w", "space", "escape", "return"].contains(k.key))
            || (cmd && k.mods.contains(.shift) && k.key == "d")                        // send in Mail
            || (k.mods.contains(.control) && ["space", "escape"].contains(k.key))
            || (k.mods.contains(.option) && ["space", "escape"].contains(k.key))        // launchers such as Raycast
        return risky ? L("\(k.label) can delete, send, close or lock something.", "\(k.label) có thể xoá, gửi, đóng hoặc khoá thứ gì đó.") : nil
    }

    private static func riskyText(_ text: String) -> Verdict? {
        func has(_ p: String) -> Bool { text.range(of: p, options: .regularExpression) != nil }
        let digits = text.filter(\.isNumber)
        if has(#"(?:\d[ -]?){13,19}"#), (13...19).contains(digits.count), luhn(digits) { return .never(L("This looks like a card number.", "Phần này trông như số thẻ.")) }
        if has(#"-----BEGIN [A-Z ]*PRIVATE KEY|\b(sk|pk|rk)[-_][A-Za-z0-9_-]{16,}|\bgh[pousr]_[A-Za-z0-9]{20,}|\bAKIA[0-9A-Z]{16}\b|\beyJ[A-Za-z0-9_-]{10,}\."#) {
            return .never(L("This looks like a secret key.", "Phần này trông như khoá bí mật."))
        }
        // A dangerous shell command (CommandRisk, agentic-ai's rules): asked about with its reason. Terminals are off limits
        // already, so it would land in a document or a chat; tier 2 (installs, pushes) is fine there. The pattern below stays as a backstop.
        if CommandRisk.looksLikeCommand(text), case let r = CommandRisk.classify(text), r.tier >= 3 {
            return .ask(L("This types a dangerous command: \(r.reason)", "Phần này gõ một lệnh nguy hiểm: \(r.reason)"))
        }
        if has(#"(?i)\b(sudo|rm\s+-[a-z]*[rf]|mkfs|diskutil|chmod\s+-R|curl[^\n]*\|\s*(ba|z)?sh|osascript)\b"#) { return .ask(L("This looks like a system command.", "Phần này trông như lệnh hệ thống.")) }
        return nil
    }

    private static func luhn(_ s: String) -> Bool {
        s.reversed().enumerated().reduce(0) { sum, x in
            let d = x.element.wholeNumberValue ?? 0, v = x.offset % 2 == 1 ? d * 2 : d
            return sum + (v > 9 ? v - 9 : v)
        } % 10 == 0
    }
}
