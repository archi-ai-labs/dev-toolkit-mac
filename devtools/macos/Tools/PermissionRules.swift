import Foundation

// Which macOS permission each switched-on feature needs, and what one click should do about it. Pure rules: the live
// side (asking macOS, reading the answers, the page) is Tools/Permissions.swift, the one place the app asks.

enum PermKind: String, CaseIterable {
    case accessibility, notifications, screen, microphone, speech

    var name: String {
        switch self {
        case .accessibility: L("Accessibility", "Trợ năng")
        case .notifications: L("Notifications", "Thông báo")
        case .screen: L("Screen Recording", "Ghi màn hình")
        case .microphone: L("Microphone", "Micro")
        case .speech: L("Speech Recognition", "Nhận dạng giọng nói")
        }
    }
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
}

enum PermRules {
    /// The switched-on features that need `kind`, by name. Empty: nothing needs it now.
    static func usedBy(_ kind: PermKind, _ f: PermFeatures) -> [String] {
        var out: [String] = []
        switch kind {
        case .accessibility:
            // ⌃⇧T T reads the selection with ⌘C, and that shortcut is always there.
            out.append(L("translate the selection", "dịch chữ đang chọn"))
            if f.autoPaste { out.append(L("auto-paste", "tự dán")) }
            if f.autoDecode { out.append(L("decode badge", "nút giải mã")) }
            if f.buddy && f.buddyAgent { out.append(L("buddy tasks", "giao việc cho nhân vật")) }
        case .notifications:
            if f.notifyWaiting { out.append(L("Claude waiting", "Claude chờ bạn")) }
            if f.notifyHealth { out.append("Mac Health") }
        case .screen:
            if f.buddy && f.buddyAgent { out.append(L("buddy tasks", "giao việc cho nhân vật")) }
        case .microphone, .speech:
            break   // the buddy's microphone asks on its first press; never counted as missing
        }
        return out
    }

    /// Listed on the page: needed now, already granted, or part of a feature that is on (the buddy's voice).
    static func listed(_ kind: PermKind, _ state: PermState, _ f: PermFeatures) -> Bool {
        if !usedBy(kind, f).isEmpty || state == .on { return true }
        return (kind == .microphone || kind == .speech) && f.buddy
    }

    /// The count on the gear: permissions that a switched-on feature needs and does not have.
    static func missing(_ states: [PermKind: PermState], _ f: PermFeatures) -> Int {
        PermKind.allCases.filter { states[$0, default: .ask] != .on && !usedBy($0, f).isEmpty }.count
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
}
