import Foundation

// What the permission card says and does when a shortcut or a button is pressed and macOS has not allowed it yet. Pure
// rules; the card itself is Tools/PermissionCard.swift, macOS is asked in Tools/Permissions.swift.

/// Something the person just pressed that needs macOS's permission.
enum PermUse: String, CaseIterable {
    /// ⌘⇧V with "paste for me" on; the same for a Vault item.
    case paste, vaultPaste
    /// "Grant…" in the settings, for all of them at once.
    case hands
    case translate, speak
    /// The talk key or the mic button; talking back and forth; a voice call.
    case voice, talk, call
    case sendFile, tasks, notices

    /// Every permission it needs, in the order they are asked. The card lists them all at once.
    var kinds: [PermKind] {
        switch self {
        case .paste, .vaultPaste, .hands, .translate, .speak: [.accessibility]
        case .voice, .talk: [.microphone, .speech]
        case .call: [.microphone]
        case .sendFile: [.automation]
        case .tasks: [.screen, .accessibility]
        case .notices: [.notifications]
        }
    }

    /// It works without the permission, only with one more step by hand. Such a card never takes the keyboard, and after
    /// "Not now" it does not come back by itself.
    var extra: Bool {
        switch self {
        case .paste, .vaultPaste, .sendFile, .notices: true
        case .hands, .translate, .speak, .voice, .talk, .call, .tasks: false
        }
    }

    var icon: String {
        switch self {
        case .paste, .vaultPaste: "doc.on.clipboard"
        case .hands: "keyboard"
        case .translate: "character.bubble"
        case .speak: "speaker.wave.2"
        case .voice, .talk: "mic"
        case .call: "phone"
        case .sendFile: "paperplane"
        case .tasks: "cursorarrow.rays"
        case .notices: "bell"
        }
    }

    var title: String {
        switch self {
        case .paste, .vaultPaste: L("Let Dev Buddy paste for you?", "Để Dev Buddy dán hộ bạn?")
        case .hands: L("Let Dev Buddy type and click for you?", "Để Dev Buddy gõ và bấm hộ bạn?")
        case .translate: L("Translating needs your permission", "Dịch cần bạn cho phép")
        case .speak: L("Reading aloud needs your permission", "Đọc to cần bạn cho phép")
        case .voice: L("Voice typing needs your permission", "Gõ bằng giọng nói cần bạn cho phép")
        case .talk: L("Talking needs your permission", "Nói chuyện cần bạn cho phép")
        case .call: L("Calling needs your permission", "Gọi thoại cần bạn cho phép")
        case .sendFile: L("Send the files you selected?", "Gửi luôn file bạn đang chọn?")
        case .tasks: L("This task needs your permission", "Làm hộ cần bạn cho phép")
        case .notices: L("Notifications need your permission", "Thông báo cần bạn cho phép")
        }
    }

    /// One plain sentence.
    var why: String {
        switch self {
        case .paste, .vaultPaste: L("Dev Buddy would press ⌘V in the app you are in, and macOS allows that only if you say so.", "Dev Buddy sẽ bấm ⌘V trong app bạn đang dùng, và macOS chỉ cho làm vậy khi bạn đồng ý.")
        case .hands: L("To paste, to read the text you select, and for tasks you approve.", "Để dán, đọc chữ bạn chọn, và làm việc bạn đã duyệt.")
        case .translate, .speak: L("Dev Buddy has to read the text you select in another app, and macOS allows that only if you say so.", "Dev Buddy phải đọc chữ bạn chọn trong app khác, và macOS chỉ cho làm vậy khi bạn đồng ý.")
        case .voice, .talk: L("Dev Buddy has to hear you and turn what you say into words. It listens only while you talk to it.", "Dev Buddy phải nghe bạn và đổi lời nói thành chữ. Chỉ nghe khi bạn đang nói với nó.")
        case .call: L("The other person has to hear you. The microphone is on only during a call.", "Người bên kia phải nghe được bạn. Micro chỉ bật trong cuộc gọi.")
        case .sendFile: L("Dev Buddy would ask Finder which files are selected, so you don't pick them again.", "Dev Buddy sẽ hỏi Finder bạn đang chọn file nào, để bạn khỏi chọn lại.")
        case .tasks: L("The buddy has to see the screen and click for you, only during a task you approved.", "Nhân vật phải nhìn màn hình và bấm hộ bạn, chỉ trong lúc làm việc bạn đã duyệt.")
        case .notices: L("macOS shows a notification only from apps you allow.", "macOS chỉ hiện thông báo của app được bạn cho phép.")
        }
    }

    /// What works without it.
    var still: String {
        switch self {
        case .paste, .vaultPaste: L("Already copied: press ⌘V to paste it yourself.", "Đã chép sẵn: bấm ⌘V để tự dán.")
        case .hands: L("Without it you copy and paste yourself.", "Chưa cho phép thì bạn tự chép và tự dán.")
        case .translate: L("Without it: copy the text, then press Translate copied text.", "Chưa cho phép thì chép chữ đó, rồi dịch chữ vừa chép.")
        case .speak: L("Without it: copy the text, then press Read copied text.", "Chưa cho phép thì chép chữ đó, rồi nghe đọc chữ vừa chép.")
        case .voice, .talk: L("Without it, typing works as always.", "Chưa cho phép thì vẫn gõ chữ như thường.")
        case .call: L("Without it you can still write and send files.", "Chưa cho phép thì vẫn nhắn tin và gửi file được.")
        case .sendFile: L("Without it: pick the files yourself.", "Chưa cho phép thì tự chọn file bằng tay.")
        case .tasks: L("Without it the buddy still answers and plans, but cannot do it.", "Chưa cho phép thì nhân vật vẫn trả lời, lên kế hoạch, chỉ không làm hộ được.")
        case .notices: L("Without it, news still waits for you inside Dev Buddy.", "Chưa cho phép thì tin vẫn nằm chờ bạn trong Dev Buddy.")
        }
    }

    /// The second button when there is another way to the same result; nil: "Not now".
    var instead: String? {
        switch self {
        case .translate: L("Translate copied text", "Dịch chữ vừa chép")
        case .speak: L("Read copied text", "Đọc chữ vừa chép")
        case .sendFile: L("Pick files…", "Chọn file…")
        default: nil
        }
    }

    /// The last word once everything is allowed. `key`: the shortcut as the person set it, empty when it is off.
    func ready(_ key: String) -> String {
        switch self {
        case .paste, .vaultPaste: L("Next time, what you choose with \(key) is pasted for you.", "Từ lần sau, bạn chọn bằng \(key) là được dán luôn.")
        case .hands: L("Pasting, translating and reading aloud work now.", "Dán, dịch và đọc to dùng được rồi.")
        case .translate where key.isEmpty: L("Translating the text you select works now.", "Dịch chữ bạn chọn dùng được rồi.")
        case .speak where key.isEmpty: L("Reading the text you select aloud works now.", "Đọc to chữ bạn chọn dùng được rồi.")
        case .translate: L("Select some text and press \(key).", "Chọn chữ rồi bấm \(key).")
        case .speak: L("Select some text and press \(key).", "Chọn chữ rồi bấm \(key).")
        case .voice: L("Hold \(key) or press the mic, and speak.", "Giữ \(key) hoặc bấm nút micro, rồi nói.")
        case .talk: L("You can talk now.", "Bạn nói được rồi.")
        case .call: L("Calling now.", "Đang gọi.")
        case .sendFile: L("Sending the selected files.", "Đang gửi file bạn chọn.")
        case .tasks: L("Press Approve and run again.", "Bấm Duyệt và chạy lần nữa.")
        case .notices: L("You will hear from Dev Buddy when something needs you.", "Có việc cần bạn là Dev Buddy báo.")
        }
    }
}

/// How one permission can be had now.
enum PermHow: Equatable {
    case on
    /// macOS asks when the button is pressed.
    case ask
    /// Refused or switched off before: only System Settings helps.
    case settings
    /// The switch is on in System Settings, but was given to an earlier copy of the app, so macOS does not count it.
    case stale
    /// macOS 27.3, "Choose Apps": allowed for a few apps, which is not enough to press keys.
    case few
}

/// The buttons on macOS's own pages, in the Mac's language, which need not be Dev Buddy's.
struct PaneWords: Equatable {
    var pane, override, allow, choose, recent: String

    static let en = PaneWords(pane: "System & App Protection Override", override: "Override System Protections",
                              allow: "Allow System & App Protection Override", choose: "Choose Apps", recent: "Recently Requested")
    static let vi = PaneWords(pane: "Ghi đè biện pháp bảo vệ hệ thống & ứng dụng", override: "Ghi đè biện pháp bảo vệ hệ thống",
                              allow: "Cho phép Ghi đè biện pháp bảo vệ hệ thống & ứng dụng", choose: "Chọn ứng dụng", recent: "Đã yêu cầu gần đây")
    private static let keys = ["ACCESSIBILITY", "ACCESSIBILITY_ADD_BYPASS", "ACCESSIBILITY_BYPASS_ALLOW", "ACCESSIBILITY_ADD_CHOOSE_APPS", "ACCESSIBILITY_ADD_MENU_RECENTLY_REQUESTED"]
    static let file = "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable"

    /// `table`: System Settings' own words, by language. Anything missing there: the words above.
    static func of(_ table: [String: Any]?, languages: [String]) -> PaneWords {
        let tables = (table ?? [:]).compactMapValues { $0 as? [String: Any] }
        let lang = Bundle.preferredLocalizations(from: tables.keys.sorted() + (tables.isEmpty ? ["en", "vi"] : []), forPreferences: languages).first ?? "en"
        let w = keys.compactMap { tables[lang]?[$0] as? String }
        guard w.count == keys.count else { return lang.hasPrefix("vi") ? vi : en }
        return PaneWords(pane: w[0], override: w[1], allow: w[2], choose: w[3], recent: w[4])
    }

    /// Read once, when a card first needs it. Pictures set another one.
    nonisolated(unsafe) static var mac: PaneWords = {
        let langs = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return of(NSDictionary(contentsOfFile: file) as? [String: Any], languages: langs ?? Locale.preferredLanguages)
    }()
}

/// macOS 27.3 has no switch: what the person does in System Settings, one step at a time on the card. Nothing here says to
/// ignore the warning; it says what the permission is used for, and that Cancel is an answer.
enum PermStep: Equatable {
    case remove, add, whole, warning, allow

    static func list(_ pane: AxPane, _ how: PermHow) -> [PermStep] {
        guard pane == .override, how != .on else { return [] }
        return (how == .few || how == .stale ? [.remove] : []) + [.add, .whole, .warning, .allow]
    }

    func title(_ w: PaneWords) -> String {
        switch self {
        case .remove: L("Take Dev Buddy off the list", "Gỡ Dev Buddy khỏi danh sách")
        case .add: L("Press +, then choose Dev Buddy", "Bấm +, rồi chọn Dev Buddy")
        case .whole: L("Press “\(w.override)”", "Bấm “\(w.override)”")
        case .warning: L("Read the red warning", "Đọc cảnh báo màu đỏ")
        case .allow: L("Press “\(w.allow)”", "Bấm “\(w.allow)”")
        }
    }

    func text(_ w: PaneWords) -> String {
        switch self {
        case .remove: L("In the window that opened, choose Dev Buddy in the list, then press −.", "Trong cửa sổ vừa mở, chọn Dev Buddy trong danh sách, rồi bấm −.")
        case .add: L("In the window that opened, under the list. Dev Buddy is below “\(w.recent)”.", "Trong cửa sổ vừa mở, ngay dưới danh sách. Dev Buddy nằm dưới dòng “\(w.recent)”.")
        case .whole: L("With “\(w.choose)”, Dev Buddy cannot press ⌘V and ⌘C for you.", "Nếu chọn “\(w.choose)”, Dev Buddy không bấm hộ ⌘V và ⌘C được.")
        case .warning: L("It lists what any app allowed here could do. Dev Buddy uses it to press ⌘V and ⌘C, read the text you select, and do tasks you approve. If you agree, press OK on each line; if not, Cancel.",
                         "macOS kể mọi điều một app được phép ở đây có thể làm. Dev Buddy dùng quyền này để bấm ⌘V, ⌘C, đọc chữ bạn chọn, và làm việc bạn đã duyệt. Đồng ý thì bấm OK ở từng dòng, không thì bấm Hủy.")
        case .allow: L("Then Touch ID or your password. This card notices by itself.", "Rồi dùng Touch ID hoặc mật khẩu. Xong, thẻ này tự biết.")
        }
    }
}

enum PermAsk {
    /// What a press on a feature leads to. `later`: features whose card was answered with "Not now".
    enum Answer: Equatable { case go, card, quiet }
    static func answer(_ use: PermUse, _ state: (PermKind) -> PermState, later: Set<PermUse>) -> Answer {
        if use.kinds.allSatisfy({ state($0) == .on }) { return .go }
        // Something that cannot work without it says so on every press; it is the person who pressed.
        return use.extra && later.contains(use) ? .quiet : .card
    }

    /// macOS ties Accessibility to the app's signature. `madeFor`: the signature it was granted to, noted while it worked.
    static func stale(madeFor: String?, now: String?, on: Bool) -> Bool {
        guard !on, let madeFor, let now else { return false }
        return madeFor != now
    }

    static func how(_ kind: PermKind, _ state: PermState, stale: Bool, few: Bool = false) -> PermHow {
        if state == .on { return .on }
        if few, kind == .accessibility { return .few }
        if stale, kind == .accessibility { return .stale }
        return state == .ask ? .ask : .settings
    }
}

/// The card from the first look to "ready": which permission it is at, and what to ask macOS next. One press asks for
/// everything the feature needs, one after the other.
struct PermFlow: Equatable {
    enum Stage: Equatable { case ask, waiting(PermKind), ready }
    struct Row: Equatable { let kind: PermKind; var how: PermHow }

    let use: PermUse
    private(set) var rows: [Row]
    private(set) var stage = Stage.ask
    /// The one waited for got macOS's own question, which a "no" ends.
    private var question = false

    init(_ use: PermUse, _ how: (PermKind) -> PermHow) {
        self.use = use
        rows = use.kinds.map { Row(kind: $0, how: how($0)) }
        if next == nil { stage = .ready }
    }

    /// The first one still missing.
    var next: Row? { rows.first { $0.how != .on } }

    /// The main button. Returns what to ask macOS for.
    mutating func press() -> Row? {
        guard let n = next else { stage = .ready; return nil }
        stage = .waiting(n.kind)
        question = n.how == .ask && n.kind != .accessibility && n.kind != .screen
        return n
    }

    /// macOS was read again. Returns the next one to ask for when the one waited for has come.
    mutating func read(_ how: (PermKind) -> PermHow) -> Row? {
        rows = rows.map { Row(kind: $0.kind, how: how($0.kind)) }
        guard let n = next else { stage = .ready; return nil }
        if case .waiting(let k) = stage, n.kind != k, rows.first(where: { $0.kind == k })?.how == .on { return press() }
        return nil
    }

    /// macOS's own question for `kind` was answered. A no goes back to the card, which now opens System Settings.
    /// Accessibility and Screen Recording are switched on in System Settings, so for them the card goes on waiting.
    mutating func answered(_ kind: PermKind, _ how: (PermKind) -> PermHow) -> Row? {
        let more = read(how)
        if stage == .waiting(kind), question, how(kind) != .on { stage = .ask }
        return more
    }
}
