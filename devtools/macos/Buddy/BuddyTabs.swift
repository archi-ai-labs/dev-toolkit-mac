import SwiftUI

// The chat window's three tabs: "Ask AI" (talk with the buddy's model), "Messages" (people on your other Macs and the
// LAN) and "Brief" (weather, news and what you follow). They are three windows at the same place, the same size; a tab
// shows one and hides the others, so they read as one.

@MainActor final class BuddyTabs: ObservableObject {
    enum Tab { case ai, messages, brief }
    static let shared = BuddyTabs()

    /// Messages unread, and whether a Mac waits for your yes: shown on the Messages tab.
    @Published var unread = 0
    @Published var waiting = false
    /// Something new in what you follow: a dot on the Brief tab.
    @Published var fresh = false
    /// Set by BuddyController: shows that tab's window.
    var pick: (Tab) -> Void = { _ in }
}

/// The tabs across the top of each window. `now`: the one this window is.
struct TabsBar: View {
    @ObservedObject var tabs = BuddyTabs.shared
    let now: BuddyTabs.Tab
    /// Closes the window: on the tabs' row, top right, the same place in all.
    var close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            tab(.ai, L("Ask AI", "Hỏi AI"), "sparkles", L("Talk with the buddy's AI", "Trò chuyện với AI của buddy"))
            tab(.messages, L("Messages", "Nhắn tin"), "bubble.left.and.bubble.right",
                L("Message people on your other Macs and the LAN", "Nhắn với người dùng Dev Buddy ở máy khác (Tailscale, LAN)"))
            tab(.brief, L("Brief", "Bản tin"), "cloud.sun", L("Weather, news and what you follow", "Thời tiết, tin tức và mục bạn theo dõi"))
            Spacer(minLength: 0)
            IconButton("xmark", L("Close", "Đóng"), action: close)
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.top, 6).padding(.bottom, 2)
    }

    private func tab(_ t: BuddyTabs.Tab, _ title: String, _ icon: String, _ hint: String) -> some View {
        let on = t == now
        return Button { if !on { tabs.pick(t) } } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                Text(title).font(.system(size: 12, weight: on ? .semibold : .medium))
                if t == .messages, tabs.unread > 0 {
                    Text(tabs.unread > 99 ? "99+" : "\(tabs.unread)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Tone.onFill)
                        .padding(.horizontal, 5).frame(minWidth: 16, minHeight: 16)
                        .background(tabs.waiting ? Tone.warn : Tone.fill, in: Capsule())
                }
                if t == .brief, tabs.fresh { Circle().fill(Tone.accent).frame(width: 6, height: 6) }
            }
            .foregroundStyle(on ? Tone.ink : Tone.quiet)
            .padding(.horizontal, 10).frame(minHeight: 28)
            .background(on ? Tone.pill : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hint(hint)
        .accessibilityLabel(title + (t == .messages && tabs.unread > 0 ? ", " + L("\(tabs.unread) unread", "\(tabs.unread) chưa đọc") : "") + (t == .brief && tabs.fresh ? ", " + L("something new", "có tin mới") : ""))
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}
