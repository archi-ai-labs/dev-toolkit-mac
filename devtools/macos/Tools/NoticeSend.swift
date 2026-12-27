import Foundation
import UserNotifications

/// The one way out for a notification: its category, then the history once macOS has taken it.
enum NoticeSend {
    static func send(_ kind: NoticeKind, id: String, _ c: UNMutableNotificationContent, log: [NoticeLog.Entry]? = nil, done: @escaping (Error?) -> Void = { _ in }) {
        c.categoryIdentifier = kind.category
        let entries = log ?? [entry(kind, id: id, session: c.userInfo[Notice.session] as? String, title: c.title, detail: c.body)]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil)) { err in
            if err == nil { NoticeLog.shared.add(entries) }
            done(err)
        }
    }
    static func entry(_ kind: NoticeKind, id: String, session: String? = nil, title: String, detail: String) -> NoticeLog.Entry {
        NoticeLog.Entry(at: Date().timeIntervalSince1970, id: id, category: kind.category, session: session, title: title, detail: detail)
    }

    /// The buttons of each kind, in the language of the app.
    static func register() {
        let off = UNNotificationAction(identifier: Notice.off, title: L("Turn off this kind", "Tắt loại này"), options: [.foreground])
        let update = [UNNotificationAction(identifier: Notice.updateNow, title: L("Update", "Cập nhật"), options: [.foreground]),
                      UNNotificationAction(identifier: Notice.updateLater, title: L("Later", "Để sau"))]
        UNUserNotificationCenter.current().setNotificationCategories(Set(NoticeKind.allCases.map {
            UNNotificationCategory(identifier: $0.category, actions: ($0 == .update ? update : []) + [off], intentIdentifiers: [])
        }))
    }
}
