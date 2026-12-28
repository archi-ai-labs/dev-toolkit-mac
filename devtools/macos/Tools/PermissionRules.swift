import Foundation

// Which macOS permission each switched-on feature needs, which plain-word group it is shown in, and what one click
// should do about it. Pure rules: the live
// side (asking macOS, reading the answers, the page) is Tools/Permissions.swift, the one place the app asks.

/// Where macOS keeps the permission to press keys and read other apps. macOS 27 moved it twice, under a new name each time.
enum AxPane: Equatable {
    /// macOS 26 and earlier: "Accessibility", with a switch.
    case accessibility
    /// 27.0 to 27.2: "Device Control and Data Access", with a switch.
    case device
    /// 27.3 and later: "System & App Protection Override". No question, no switch: the person adds the app with +, and
    /// macOS shows a red warning. "Accessibility" there is only for assistive apps such as screen readers.
    case override

    static func of(_ v: OperatingSystemVersion) -> AxPane {
        v.majorVersion < 27 ? .accessibility : v.majorVersion == 27 && v.minorVersion < 3 ? .device : .override
    }
    /// Tests and pictures set another one.
    nonisolated(unsafe) static var current = of(ProcessInfo.processInfo.operatingSystemVersion)

    var name: String {
        switch self {
        case .accessibility: L("Accessibility", "Trợ năng")
        case .device: L("Device Control and Data Access", "Điều khiển thiết bị và truy cập dữ liệu")
        case .override: L("System & App Protection Override", "Ghi đè biện pháp bảo vệ hệ thống & ứng dụng")
        }
    }
}

/// How far macOS lets Dev Buddy press keys and read other apps.
enum AxGrant: Equatable {
    case none
    /// "Choose Apps" on macOS 27.3: a few apps only, and pressing keys is not part of it.
    case few
    case all

    /// `trusted` alone is not enough since 27.3: it is also true for a few chosen apps. `everywhere`: macOS's answer for all
    /// apps, nil before 27.3. A yes to `post` (may send keys) counts too, so a doubtful answer takes nothing away.
    static func of(trusted: Bool, everywhere: Bool?, post: Bool) -> AxGrant {
        !trusted ? .none : everywhere == false && !post ? .few : .all
    }
}

enum PermKind: String, CaseIterable {
    case accessibility, screen, microphone, speech, notifications, automation

    var name: String {
        switch self {
        case .accessibility: AxPane.current.name
        case .notifications: L("Notifications", "Thông báo")
        case .screen: L("Screen Recording", "Ghi màn hình")
        case .microphone: L("Microphone", "Micro")
        case .speech: L("Speech Recognition", "Nhận dạng giọng nói")
        case .automation: L("Automation (Finder)", "Tự động hoá (Finder)")
        }
    }

    /// Every permission is in exactly one group.
    var group: PermGroup {
        switch self {
        case .accessibility: .hands
        case .screen: .eyes
        case .microphone, .speech: .ears
        case .notifications: .tell
        case .automation: .files
        }
    }
}

/// What a permission lets Dev Buddy do, in words that need no knowledge of macOS. In the order of the page.
enum PermGroup: String, CaseIterable {
    case hands, eyes, ears, tell, files

    var name: String {
        switch self {
        case .hands: L("Type and click for you", "Gõ và bấm hộ bạn")
        case .eyes: L("See your screen", "Nhìn màn hình")
        case .ears: L("Hear you", "Nghe bạn nói")
        case .tell: L("Tell you in time", "Báo khi có việc")
        case .files: L("Take files from Finder", "Lấy file từ Finder")
        }
    }

    var about: String {
        switch self {
        case .hands: L("Reads what you select, pastes, clicks", "Đọc chữ bạn chọn, dán, bấm nút")
        case .eyes: L("Only during a task you gave it", "Chỉ khi đang làm việc bạn giao")
        case .ears: L("Only when you press talk or call", "Chỉ khi bạn bấm nói hoặc đang gọi")
        case .tell: L("In the corner of the screen", "Hiện ở góc màn hình")
        case .files: L("Only the ones you selected", "Chỉ file bạn đang chọn")
        }
    }

    var kinds: [PermKind] { PermKind.allCases.filter { $0.group == self } }
}

/// `ask`: macOS has not asked yet, so a click shows its question. `off`: asked and refused (or switched off), so only
/// System Settings can change it.
enum PermState: String { case on, ask, off }

/// The features that are switched on now.
struct PermFeatures: Equatable {
    var autoPaste = false
    var autoDecode = false
    var buddy = false
    var buddyAgent = false
    var notifyWaiting = false
    var notifyHealth = false
    /// The shortcuts that are switched on.
    var translateKey = false
    var speakKey = false
    var sendKey = false
}

enum PermRules {
    /// The switched-on features that need `kind`, by name. Empty: nothing needs it now.
    static func usedBy(_ kind: PermKind, _ f: PermFeatures) -> [String] {
        var out: [String] = []
        switch kind {
        case .accessibility:
            // Both shortcuts read the selection with ⌘C.
            if f.translateKey { out.append(L("translate the selection", "dịch chữ đang chọn")) }
            if f.speakKey { out.append(L("read the selection aloud", "đọc to chữ đang chọn")) }
            if f.autoPaste { out.append(L("auto-paste", "tự dán")) }
            if f.autoDecode { out.append(L("decode badge", "nút giải mã")) }
            if f.buddy && f.buddyAgent { out.append(L("buddy tasks", "giao việc cho nhân vật")) }
        case .notifications:
            if f.notifyWaiting { out.append(L("Claude waiting", "Claude chờ bạn")) }
            if f.notifyHealth { out.append("Mac Health") }
        case .screen:
            if f.buddy && f.buddyAgent { out.append(L("buddy tasks", "giao việc cho nhân vật")) }
        case .microphone, .speech, .automation:
            break   // asked for on first use (`onFirstUse`); never counted as missing
        }
        return out
    }

    /// The switched-on features that ask for `kind` themselves the first time they are used. Not having it is no fault,
    /// so it is never counted as missing.
    static func onFirstUse(_ kind: PermKind, _ f: PermFeatures) -> [String] {
        guard f.buddy else { return [] }
        let typing = L("typing by voice", "gõ bằng giọng nói"), talking = L("talking with the buddy", "nói chuyện với nhân vật")
        return switch kind {
        case .microphone: [typing, talking, L("voice calls", "gọi thoại")]
        case .speech: [typing, talking]
        case .automation: f.sendKey ? [L("the send-file shortcut", "phím tắt gửi file")] : []
        case .accessibility, .notifications, .screen: []
        }
    }

    /// What the page names beside a permission. Without it: what does not work. With it: everything that uses it, also
    /// what only shows up when it happens to be there (a new version, a shared port's link).
    static func uses(_ kind: PermKind, _ state: PermState, _ f: PermFeatures) -> [String] {
        let out = usedBy(kind, f) + onFirstUse(kind, f)
        guard kind == .notifications, state == .on else { return out }
        return out + [L("new versions", "bản mới"), L("shared port links", "link cổng")]
    }

    /// Listed on the page: needed now, already granted, or asked for on first use by a feature that is on.
    static func listed(_ kind: PermKind, _ state: PermState, _ f: PermFeatures) -> Bool {
        state == .on || !usedBy(kind, f).isEmpty || !onFirstUse(kind, f).isEmpty
    }

    /// The page: every group in its fixed order with the permissions listed in it. A group with none is what nothing
    /// needs yet. `state` is asked once for each kind.
    static func page(_ f: PermFeatures, _ state: (PermKind) -> PermState) -> [(group: PermGroup, rows: [(kind: PermKind, state: PermState)])] {
        PermGroup.allCases.map { g in
            (g, g.kinds.map { ($0, state($0)) }.filter { listed($0.0, $0.1, f) })
        }
    }

    /// The count on the gear: permissions that a switched-on feature needs and does not have.
    static func missing(_ f: PermFeatures, _ state: (PermKind) -> PermState) -> Int {
        PermKind.allCases.filter { !usedBy($0, f).isEmpty && state($0) != .on }.count
    }

    enum Step: String { case none, ask, settings }
    /// A click: macOS's own question when it has not asked yet, System Settings when it has.
    static func step(_ state: PermState) -> Step {
        switch state {
        case .on: .none
        case .ask: .ask
        case .off: .settings
        }
    }
    /// For the button in the settings: on macOS 27.3 the card always leads the way to `accessibility`.
    static func step(_ state: PermState, _ kind: PermKind) -> Step {
        kind == .accessibility && AxPane.current == .override && state != .on ? .ask : step(state)
    }
}
