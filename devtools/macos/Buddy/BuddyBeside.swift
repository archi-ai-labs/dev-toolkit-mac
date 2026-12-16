import AppKit
import SwiftUI

// The two small windows that keep the buddy company: the strip of numbers and the speech bubble.

/// Never takes the keyboard, follows the buddy to every Space, stays out of screen captures.
final class BesidePanel<Content: View>: NSPanel {
    /// Buttons answer the first click although Dev Tools is not the active app.
    private final class Host: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    init(_ content: Content, shadow: Bool) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = shadow
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        sharingType = .none
        becomesKeyOnlyIfNeeded = true
        let host = Host(rootView: content)
        host.sizingOptions = []   // the controller sizes the window, so it can keep it beside the buddy
        contentView = host
    }
    override var canBecomeKey: Bool { false }
    func show(_ content: Content) -> CGSize {
        guard let host = contentView as? Host else { return .zero }
        host.rootView = content
        host.sizingOptions = [.intrinsicContentSize]
        let s = host.fittingSize
        host.sizingOptions = []
        return CGSize(width: s.width.rounded(.up), height: s.height.rounded(.up))
    }
}

// MARK: The strip

struct InfoStrip: View {
    var rows: [InfoRow], style: InfoStyle
    var open: (InfoItem) -> Void

    var body: some View {
        Group {
            switch style {
            case .line: line(rows)
            case .card: card
            case .big: big
            }
        }
        .font(.system(size: 12)).foregroundStyle(Tone.ink).monospacedDigit()
        .background(Tone.card, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Tone.line))
        .fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(L("Information", "Thông tin"))
    }

    private func button(_ r: InfoRow, @ViewBuilder _ label: () -> some View) -> some View {
        Button { open(r.item) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain).help(r.item.hint)
            .accessibilityLabel("\(r.label): \(r.value)" + (r.tone == .warn ? L(", needs attention", ", cần chú ý") : ""))
    }

    private func value(_ r: InfoRow) -> some View {
        HStack(spacing: 3) {
            if r.tone == .warn { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)) }
            Text(r.value).fontWeight(.semibold)
        }
        .foregroundStyle(r.tone == .warn ? Tone.warn : r.tone == .dim ? Tone.quiet : Tone.ink)
    }

    private func line(_ rows: [InfoRow]) -> some View {
        HStack(spacing: 0) {
            ForEach(rows) { r in
                if r.id != rows.first?.id { Tone.line.frame(width: 1, height: 12) }
                button(r) {
                    HStack(spacing: 4) {
                        // The time says what it is; every other number needs its name.
                        if r.item != .clock { Text(r.label).foregroundStyle(Tone.quiet) }
                        value(r)
                    }
                    .padding(.horizontal, 8).frame(minHeight: 26)
                }
            }
        }
        .lineLimit(1)
    }

    private var card: some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                button(r) {
                    VStack(spacing: 3) {
                        HStack(spacing: 10) {
                            Text(r.label).foregroundStyle(Tone.quiet)
                            Spacer(minLength: 0)
                            value(r)
                            if let more = r.more { Text(more).foregroundStyle(Tone.quiet) }
                        }
                        if let share = r.share { bar(share, r.tone) }
                    }
                    .padding(.horizontal, 10).frame(minHeight: 26)
                }
            }
        }
        .lineLimit(1).padding(.vertical, 4).frame(width: rows.contains { $0.more != nil } ? 244 : 176)
    }

    private var big: some View {
        VStack(spacing: 0) {
            if let first = rows.first {
                button(first) {
                    VStack(spacing: 0) {
                        HStack(spacing: 5) {
                            if first.tone == .warn { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)) }
                            Text(first.value).font(.system(size: 26, weight: .semibold))
                        }
                        .foregroundStyle(first.tone == .warn ? Tone.warn : first.tone == .dim ? Tone.quiet : Tone.ink)
                        Text(first.label).font(.system(size: 11)).foregroundStyle(Tone.quiet)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                }
            }
            if rows.count > 1 { Tone.line.frame(height: 1); line(Array(rows.dropFirst())) }
        }
        .fixedSize()
    }

    private func bar(_ share: Double, _ tone: InfoRow.Tone) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.pill)
                Capsule().fill(tone == .warn ? Tone.warn : Tone.accent).frame(width: max(3, g.size.width * share))
            }
        }
        .frame(height: 3).accessibilityHidden(true)
    }
}

extension InfoItem {
    var hint: String {
        switch self {
        case .clock: L("Open Calendar", "Mở Lịch")
        case .cpu, .ram, .battery, .network, .disk: L("Open the System tab", "Mở tab Hệ thống")
        case .quota: L("Open Claude quota", "Mở hạn mức Claude")
        case .sessions: L("Open Claude sessions", "Mở trang Phiên Claude")
        }
    }
}

// MARK: What the buddy says by itself

/// The words and the two buttons. In the bubble, and at the top of the chat when that is open.
struct NoticeView: View {
    var notice: BuddyNotice, act: () -> Void, close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                Text(notice.title).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                Spacer(minLength: 0)
                IconButton("xmark", L("Dismiss", "Bỏ qua"), action: close)
            }
            if !notice.detail.isEmpty { Text(notice.detail).font(.system(size: 13)).foregroundStyle(Tone.quiet).lineLimit(4).fixedSize(horizontal: false, vertical: true).padding(.trailing, 8) }
            Choice(notice.button, main: true, action: act)
        }
        .foregroundStyle(Tone.ink)
    }
}

struct Bubble: View {
    static let width: CGFloat = 272, tailHeight: CGFloat = 9
    var notice: BuddyNotice
    /// From the left edge to the tip of the tail. nil: the bubble stands beside the buddy and needs none.
    var tail: CGFloat?
    var act: () -> Void, close: () -> Void, hover: (Bool) -> Void

    var body: some View {
        NoticeView(notice: notice, act: act, close: close)
            .padding(.leading, 12).padding(.trailing, 6).padding(.top, 6).padding(.bottom, 12)
            .frame(width: Self.width, alignment: .leading)
            .padding(.bottom, Self.tailHeight)
            .background { Shape(tail: tail).fill(Tone.card); Shape(tail: tail).stroke(Tone.line, lineWidth: 1) }
            .onHover(perform: hover)
            .accessibilityElement(children: .contain).accessibilityLabel(L("Buddy says", "Bạn nhỏ nhắn"))
    }

    /// One outline for the box and its tail, so the border runs around both.
    private struct Shape: SwiftUI.Shape {
        var tail: CGFloat?
        func path(in r: CGRect) -> Path {
            let box = CGRect(x: r.minX + 0.5, y: r.minY + 0.5, width: r.width - 1, height: r.height - Bubble.tailHeight - 1)
            let body = Path(roundedRect: box, cornerRadius: 12)
            guard let tail else { return body }
            var t = Path()
            t.move(to: CGPoint(x: tail - 8, y: box.maxY - 1)); t.addLine(to: CGPoint(x: tail, y: r.maxY - 1)); t.addLine(to: CGPoint(x: tail + 8, y: box.maxY - 1)); t.closeSubpath()
            return body.union(t)
        }
    }
}
