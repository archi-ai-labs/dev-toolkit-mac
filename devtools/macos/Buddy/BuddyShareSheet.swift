import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The share sheet: one small window beside the buddy for everything about files between buddies. Which Mac (each a
// row marked as yours or on the LAN), how long it takes, how far it got, a file offered to you, and the two switches
// for receiving. BuddyShare fills it and does what its buttons say.

/// What the sheet shows. Changed only by BuddyShare.
@MainActor final class ShareSheet: ObservableObject {
    enum Stage: Equatable { case pick, chosen, sending, offer, receiving, done, settings }
    struct File: Equatable { var name: String, size: Int64, folder: Bool, icon: NSImage }
    struct Outcome: Equatable { var ok: Bool, title: String, detail: String, reveal: URL? = nil }

    @Published var stage = Stage.settings
    @Published var file: File?
    // Sending
    @Published var looking = false
    @Published var targets: [ShareTarget] = []
    @Published var target: ShareTarget?
    @Published var measuring = false
    @Published var secs: Double?
    @Published var rate: Double?
    @Published var problem: String?
    @Published var done: Int64 = 0
    @Published var began = Date()
    @Published var waiting = false
    // Receiving
    @Published var peer: SharePeer?
    @Published var until = Date()
    @Published var outcome: Outcome?
    // Settings
    @Published var receiving = true
    @Published var lanUntil: Date?
    @Published var known = 0
    /// This Mac's id, so its code can be read out to whoever it sends to.
    @Published var myID = ""

    weak var owner: BuddyShare?
}

extension ShareTarget {
    var key: String { id ?? "off-" + name + route }
}

struct ShareSheetView: View {
    static let width: CGFloat = 300
    @ObservedObject var m: ShareSheet

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: titleIcon).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(m.stage != .done ? Tone.quiet : m.outcome?.ok == false ? Tone.warn : Tone.ok).accessibilityHidden(true)
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .hint(titleHint)
                Spacer(minLength: 0)
                IconButton("xmark", m.stage == .offer ? L("Decline", "Từ chối") : L("Close", "Đóng")) { m.owner?.closeSheet() }
            }
            .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 42)
            Rectangle().fill(Tone.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 12)
        }
        .frame(width: Self.width, alignment: .leading)
        .font(.system(size: 13))
        .foregroundStyle(Tone.ink)
        .buddyHints()
        .buddySurface(radius: BuddyTheme.now.inner)
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private var titleIcon: String {
        switch m.stage {
        case .pick, .chosen, .sending: "arrow.up.forward.circle"
        case .offer, .receiving: "arrow.down.circle"
        case .done: m.outcome?.ok == false ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
        case .settings: "antenna.radiowaves.left.and.right"
        }
    }

    private var titleHint: String {
        switch m.stage {
        case .pick, .chosen: L("Send this file to another Mac with Dev Buddy", "Gửi file này sang máy khác có Dev Buddy")
        case .sending: L("It goes straight to the other Mac, sealed end to end", "Đi thẳng sang máy kia, mã hoá hai đầu")
        case .offer: L("Another Mac wants to send you this file; nothing arrives until you say yes", "Máy khác muốn gửi file này; chưa bấm Nhận thì chưa có gì về")
        case .receiving: L("Coming into Downloads", "Đang về thư mục Downloads")
        case .done: ""
        case .settings: L("Who may send files to this Mac", "Ai được gửi file tới máy này")
        }
    }

    private var title: String {
        switch m.stage {
        case .pick, .chosen: L("Send to a Mac", "Gửi sang máy")
        case .sending: L("Sending", "Đang gửi")
        case .offer: L("Incoming file", "File gửi đến")
        case .receiving: L("Receiving", "Đang nhận")
        case .done: m.outcome?.title ?? ""
        case .settings: L("Receive files", "Nhận file")
        }
    }

    @ViewBuilder private var content: some View {
        switch m.stage {
        case .pick: pick
        case .chosen: chosen
        case .sending: sending
        case .offer: offer
        case .receiving: receiving
        case .done: done
        case .settings: settings
        }
    }

    // MARK: Pieces

    private func fileRow(_ f: ShareSheet.File) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: f.icon).resizable().interpolation(.high).frame(width: 30, height: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(f.name).lineLimit(1).truncationMode(.middle)
                Text(f.folder && f.size == 0 ? L("Folder, packed as zip", "Thư mục, nén thành zip") : Self.size(f.size) + (f.folder ? " · zip" : ""))
                    .font(.system(size: 12)).foregroundStyle(Tone.quiet)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Tone.pill.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private static func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    private static func route(_ r: String) -> String { r == "Tailscale" ? "Tailscale" : L("LAN", "mạng LAN") }

    private func bar(_ part: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.pill)
                Capsule().fill(Tone.fill).frame(width: max(6, g.size.width * min(max(part, 0), 1)))
            }
        }
        .frame(height: 6)
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .linear(duration: 0.2), value: part)
        .accessibilityElement().accessibilityLabel(L("Progress", "Tiến độ")).accessibilityValue("\(Int(part * 100))%")
    }

    /// "43%" and "5 seconds left", from what arrived so far.
    private func progress(_ size: Int64) -> some View {
        let part = size > 0 ? Double(m.done) / Double(size) : 0
        let took = Date().timeIntervalSince(m.began), rate = took > 0.5 ? Double(m.done) / took : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(Int(part * 100))%").monospacedDigit()
                Spacer(minLength: 0)
                if rate > 0, m.done < size { IconFact(icon: ShareGlyph(kind: .clock, size: 12), text: Self.short(Double(size - m.done) / rate)) }
            }
            .font(.system(size: 12)).foregroundStyle(Tone.quiet)
            bar(part)
        }
    }

    private func macIcon(_ t: ShareTarget) -> some View {
        Image(systemName: t.trust == .mine ? "laptopcomputer" : "desktopcomputer").font(.system(size: 17)).frame(width: 26).foregroundStyle(Tone.quiet)
            .accessibilityHidden(true)
    }

    /// How a Mac is reached: Tailscale's mark or the LAN, with the words in a tooltip and for VoiceOver.
    @ViewBuilder private func routeIcon(_ route: String) -> some View {
        if route == "Tailscale" { TailscaleIcon(size: 11) } else { ShareGlyph(kind: .lan, size: 12) }
    }

    /// "about 9 seconds" → "~9 seconds".
    private static func short(_ s: Double) -> String {
        ShareETA.words(s).replacingOccurrences(of: "about ", with: "~").replacingOccurrences(of: "khoảng ", with: "~")
    }

    // MARK: 1. Which Mac

    @ViewBuilder private var pick: some View {
        if let f = m.file { fileRow(f) }
        if m.looking && m.targets.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("Looking…", "Đang tìm…")).foregroundStyle(Tone.quiet)
            }
            .frame(minHeight: 44)
        } else if m.targets.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "desktopcomputer.trianglebadge.exclamationmark").font(.system(size: 18)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                Text(L("No Mac found", "Chưa thấy máy nào")).foregroundStyle(Tone.quiet)
            }
            .frame(minHeight: 44)
            .hint(L("Your Macs show up with Dev Buddy on and the same Tailscale account; others while their LAN is open.",
                    "Máy của bạn hiện khi bật Dev Buddy và cùng tài khoản Tailscale; máy khác hiện khi đang mở LAN."))
        }
        VStack(spacing: 2) {
            ForEach(m.targets, id: \.key) { t in
                Button { m.owner?.choose(t) } label: {
                    HStack(spacing: 10) {
                        macIcon(t)
                        Text(ShareSelf.label(t.id, t.name, device: t.device)).lineLimit(1)
                        Spacer(minLength: 0)
                        if t.awake {
                            routeIcon(t.route)
                            ShieldIcon(trust: t.trust, size: 15)
                        } else {
                            Image(systemName: "moon.zzz").font(.system(size: 12)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 8).frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(Hover()).disabled(!t.awake).opacity(t.awake ? 1 : 0.5)
                .hint(t.awake ? Self.trustWords(t.trust) + " · " + Self.route(t.route) : L("Buddy is off", "Buddy đang tắt"))
                .accessibilityLabel(ShareSelf.label(t.id, t.name, device: t.device) + ", " + (t.awake ? Self.trustWords(t.trust) + ", " + Self.route(t.route) : L("buddy is off", "buddy đang tắt")))
            }
        }
        IconFact(icon: ShareGlyph(kind: .lan, size: 11), text: L("Not here? Open the LAN on that Mac", "Không thấy? Mở LAN trên máy kia"))
    }

    // MARK: 2. How long

    @ViewBuilder private var chosen: some View {
        if let f = m.file { fileRow(f) }
        if let t = m.target {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    macIcon(t)
                    Text(ShareSelf.label(t.id, t.name, device: t.device)).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 0)
                    routeIcon(t.route)
                    ShieldIcon(trust: t.trust, size: 15)
                }
                .hint(Self.trustWords(t.trust) + " · " + Self.route(t.route))
                if let p = m.problem {
                    Text(p).foregroundStyle(Tone.warn).fixedSize(horizontal: false, vertical: true)
                } else if m.measuring || m.secs == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L("Measuring…", "Đang đo…")).foregroundStyle(Tone.quiet)
                    }
                } else if let s = m.secs {
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            ShareGlyph(kind: .clock, size: 15, color: Tone.ink)
                            Text(Self.short(s)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        }
                        if let r = m.rate { IconFact(icon: ShareGlyph(kind: .speed, size: 12), text: ShareETA.speed(r)) }
                    }
                    .hint(L("Time to send; the other Mac needs the same to receive", "Thời gian gửi; bên kia nhận cũng mất chừng ấy"))
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 6) {
                    Choice(L("Send", "Gửi"), main: true) { m.owner?.go() }.disabled(m.secs == nil || m.problem != nil)
                    if m.targets.filter(\.awake).count > 1 || m.problem != nil { Choice(L("Other Mac", "Đổi máy"), raised: true) { m.owner?.back() } }
                }
            }
            .padding(10)
            .background(Tone.fill.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    // MARK: 3. On its way

    @ViewBuilder private var sending: some View {
        if let f = m.file { fileRow(f) }
        HStack(spacing: 6) {
            Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
            Text(m.target.map { ShareSelf.label($0.id, $0.name, device: $0.device) } ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1)
            if m.waiting {
                Spacer(minLength: 0)
                ProgressView().controlSize(.mini)
                Text(L("Waiting", "Chờ nhận")).font(.system(size: 12)).foregroundStyle(Tone.quiet)
            }
        }
        if m.waiting, !m.myID.isEmpty, m.target?.trust != .mine {
            IconFact(icon: ShareGlyph(kind: .key, size: 13, color: Tone.ink), text: Self.code(m.myID), strong: true)
                .hint(L("They see this code; read it out so they know it is you", "Bên kia thấy mã này; đọc cho họ để biết là bạn"))
        }
        if !m.waiting, let f = m.file { progress(f.size) }
        Choice(L("Stop", "Dừng"), raised: true) { m.owner?.stopSending() }
    }

    // MARK: 4. Offered to you

    /// "100b39b6…" → "100B 39B6": the start of the id, which comes from the Mac's key, so a name can't borrow it.
    static func code(_ id: String) -> String {
        let s = id.prefix(8).uppercased()
        return s.count < 8 ? s : s.prefix(4) + " " + s.suffix(4)
    }

    static func shieldHint(_ t: ShareTrust) -> String {
        switch t {
        case .mine: L("Your own Mac: Tailscale proves it is on your account", "Máy của bạn: Tailscale xác nhận cùng tài khoản")
        case .known: L("A LAN Mac that sent you a file before", "Máy trong LAN từng gửi file cho bạn")
        case .stranger: L("A LAN Mac you have never had a file from; check its code", "Máy LAN chưa từng gửi cho bạn; hãy đối chiếu mã")
        case .friend: L("A friend you trust: it may message you any time; files are still asked about", "Bạn tin cậy: nhắn được bất cứ lúc nào; file vẫn hỏi")
        }
    }

    static func trustWords(_ t: ShareTrust) -> String {
        switch t {
        case .mine: L("Your Mac", "Máy của bạn")
        case .known: L("Sent to you before", "Từng gửi cho bạn")
        case .stranger: L("New Mac", "Máy lạ")
        case .friend: L("Trusted friend", "Bạn tin cậy")
        }
    }

    /// Who sends: the shield says how far to trust it, then what can be checked. Your Macs by the name Tailscale has
    /// for them; any other Mac by its address and code, its own name in quotes since it picked it itself.
    private func sender(_ p: SharePeer) -> some View {
        let mine = p.trust == .mine
        return HStack(alignment: .top, spacing: 10) {
            ShieldIcon(trust: p.trust, size: 28).hint(Self.shieldHint(p.trust))
            VStack(alignment: .leading, spacing: 3) {
                Text(mine ? ShareSelf.label(p.id, p.name, device: p.device) : ShareSelf.nicknames[p.id] ?? "“\(p.name)”").font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .hint(mine ? L("Name from Tailscale", "Tên theo Tailscale") : L("Name it gave itself; anyone can pick any name", "Tên máy đó tự đặt; ai cũng đặt được"))
                HStack(spacing: 10) {
                    Text(Self.trustWords(p.trust)).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(mine || p.trust == .friend ? Tone.ok : p.trust == .stranger ? Tone.warn : Tone.quiet)
                    if !p.host.isEmpty { IconFact(icon: routeIcon(p.route), text: p.host).hint(Self.route(p.route)) }
                }
                if !mine {
                    IconFact(icon: ShareGlyph(kind: .key, size: 13, color: Tone.ink), text: Self.code(p.id), strong: true)
                        .hint(L("Take it only if the sender reads you this code", "Chỉ nhận khi người gửi đọc đúng mã này"))
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("From ", "Từ ") + (mine ? (p.device ?? p.name) : p.name) + ", " + Self.trustWords(p.trust)
                            + (mine ? "" : ", " + L("code ", "mã ") + Self.code(p.id)))
    }

    @ViewBuilder private var offer: some View {
        if let p = m.peer { sender(p) }
        if let f = m.file { fileRow(f) }
        HStack(spacing: 12) {
            if let s = m.secs { IconFact(icon: ShareGlyph(kind: .clock, size: 12), text: Self.short(s)) }
            IconFact(icon: ShareGlyph(kind: .tray, size: 12), text: "Downloads")
                .hint(L("Saved in Downloads; nothing opens by itself", "Lưu vào Downloads, không tự mở"))
        }
        HStack(spacing: 6) {
            Choice(L("Receive", "Nhận"), main: true) { m.owner?.accept() }
            Choice(L("Decline", "Từ chối"), raised: true) { m.owner?.decline() }
            Spacer(minLength: 0)
            CountdownRing(until: m.until)
        }
    }

    @ViewBuilder private var receiving: some View {
        if let f = m.file { fileRow(f) }
        HStack(spacing: 6) {
            Image(systemName: "arrow.left").font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
            Text(m.peer.map { ShareSelf.label($0.id, $0.name, device: $0.device) } ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1)
        }
        if let f = m.file { progress(f.size) }
        Choice(L("Stop", "Dừng"), raised: true) { m.owner?.stopIncoming() }
    }

    // MARK: Done

    @ViewBuilder private var done: some View {
        if let o = m.outcome {
            Text(o.detail).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true)
            if let u = o.reveal { Choice(L("Show in Finder", "Hiện trong Finder"), main: true) { m.owner?.reveal(u) } }
        }
    }

    // MARK: 5. Receiving switches

    /// The menu's own switch: a system one turns grey in a window that is never the active one.
    private func toggle(_ on: Bool, _ name: String, _ flip: @escaping () -> Void) -> some View {
        Button(action: flip) { MenuSwitch(on: on).scaleEffect(1.1).padding(4).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(name).accessibilityValue(on ? L("On", "Bật") : L("Off", "Tắt")).accessibilityAddTraits(.isToggle)
    }

    @ViewBuilder private var settings: some View {
        HStack(spacing: 10) {
            TailscaleIcon(size: 14).frame(width: 20)
            Text(L("Your Macs", "Máy của bạn"))
            Spacer(minLength: 0)
            toggle(m.receiving, L("Your Macs over Tailscale", "Máy của bạn qua Tailscale")) { m.owner?.set(receiving: !m.receiving) }
        }
        .hint(L("Your Macs on Tailscale may always send; you still say yes to each file", "Máy cùng tài khoản Tailscale luôn được gửi tới; mỗi file bạn vẫn bấm Nhận"))
        HStack(spacing: 10) {
            ShareGlyph(kind: .lan, size: 15, color: m.lanUntil == nil ? Tone.quiet : Tone.warn).frame(width: 20)
            Text(L("LAN", "Mạng LAN"))
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 1)) { c in
                Text(m.lanUntil.map { u -> String in
                    let left = max(0, Int(u.timeIntervalSince(c.date)))
                    return "\(left / 60):\(String(format: "%02d", left % 60))"
                } ?? L("10 min", "10 phút"))
                .font(.system(size: 12)).foregroundStyle(m.lanUntil == nil ? Tone.quiet : Tone.warn).monospacedDigit()
            }
            toggle(m.lanUntil != nil, L("Let the LAN send to me", "Cho mạng LAN gửi tới")) { m.owner?.set(lan: m.lanUntil == nil) }
        }
        .hint(L("Opens for 10 minutes, then turns off by itself. Others on the LAN only see you while it is on.",
                "Mở 10 phút rồi tự tắt. Người khác trong LAN chỉ thấy bạn lúc đang mở."))
        if !m.myID.isEmpty {
            HStack(spacing: 10) {
                ShareGlyph(kind: .key, size: 15, color: Tone.ink).frame(width: 20)
                Text(L("This Mac", "Máy này"))
                Spacer(minLength: 0)
                Text(Self.code(m.myID)).font(.system(size: 13, weight: .semibold)).monospacedDigit().textSelection(.enabled)
            }
            .hint(L("Whoever you send to sees this code", "Người nhận thấy mã này khi bạn gửi"))
        }
        if m.known > 0 {
            Button { m.owner?.forgetKnown() } label: {
                Label(L("Forget \(m.known) LAN Macs", "Quên \(m.known) máy LAN"), systemImage: "arrow.counterclockwise")
                    .font(.system(size: 12)).foregroundStyle(Tone.accent)
            }
            .buttonStyle(.plain)
            .hint(L("They count as new Macs again next time", "Lần sau chúng lại là máy lạ"))
        }
    }
}

extension ShareSheet.File {
    /// A file or folder on this Mac.
    static func local(_ url: URL) -> ShareSheet.File {
        let folder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let size = folder ? 0 : Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return .init(name: url.lastPathComponent, size: size, folder: folder, icon: NSWorkspace.shared.icon(forFile: url.path))
    }
    /// A file offered by another Mac: only its kind's icon, nothing read from it.
    static func offered(_ o: ShareTalk.Offer) -> ShareSheet.File {
        let ext = (o.file as NSString).pathExtension
        return .init(name: o.file, size: o.size, folder: o.folder, icon: NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data))
    }
}
