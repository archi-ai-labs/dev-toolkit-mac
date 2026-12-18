import AppKit
import SwiftUI

// The three looks of the buddy's windows: the chat, the strip, the bubble and the right-click panel. The person picks one
// in Settings › Experimental; every window is drawn anew when it changes.

enum BuddyTheme: String, CaseIterable {
    case glass, compact, warm

    var name: String {
        switch self {
        case .glass: L("Glass", "Kính lỏng")
        case .compact: L("Compact", "Gọn")
        case .warm: L("Companion", "Bạn đồng hành")
        }
    }
    var about: String {
        switch self {
        case .glass: L("see-through, like macOS 26", "trong suốt, theo kiểu macOS 26")
        case .compact: L("dark and dense, keyboard first", "tối, gọn, dùng bàn phím là chính")
        case .warm: L("light and warm, the buddy beside each answer", "sáng, ấm, nhân vật đứng cạnh từng câu trả lời")
        }
    }

    /// The one in use. Set by the controller before any window is drawn.
    @MainActor static var now = BuddyTheme.glass

    var dark: Bool { self != .warm }
    var appearance: NSAppearance? { NSAppearance(named: dark ? .darkAqua : .aqua) }
    var scheme: ColorScheme { dark ? .dark : .light }

    /// Corner of the windows, of the cards inside them, and of buttons.
    var radius: CGFloat { switch self { case .glass: 28; case .compact: 14; case .warm: 26 } }
    var inner: CGFloat { switch self { case .glass: 18; case .compact: 8; case .warm: 16 } }
    var button: CGFloat { switch self { case .glass: 15; case .compact: 6; case .warm: 12 } }
    /// The buddy's words: without a box, in a log, or in a speech bubble.
    var answers: Answers { switch self { case .glass: .plain; case .compact: .log; case .warm: .bubbles } }
    enum Answers { case plain, log, bubbles }
    /// Numbers set in a fixed-width face, so columns of them line up.
    var mono: Bool { self == .compact }

    var palette: Palette {
        switch self {
        case .glass: Palette(
            surface: Color(red: 0.10, green: 0.11, blue: 0.15).opacity(0.38), card: .white.opacity(0.10), body: .black.opacity(0.22), pill: .white.opacity(0.09),
            line: .white.opacity(0.15), ink: Color(white: 0.96), quiet: .white.opacity(0.64), warn: Color(red: 1, green: 0.82, blue: 0.40),
            ok: Color(red: 0.19, green: 0.82, blue: 0.35), accent: Color(red: 0.39, green: 0.66, blue: 1), fill: Color(red: 0.04, green: 0.42, blue: 0.85),
            mine: Color(red: 0.04, green: 0.42, blue: 0.85), mineInk: .white, theirs: nil, name: Color(white: 0.96), solid: Color(red: 0.14, green: 0.15, blue: 0.19))
        case .compact: Palette(
            surface: Color(red: 0.094, green: 0.094, blue: 0.106), card: Color(red: 0.137, green: 0.137, blue: 0.153), body: Color(red: 0.067, green: 0.067, blue: 0.075),
            pill: Color(red: 0.149, green: 0.149, blue: 0.165), line: Color(red: 0.173, green: 0.173, blue: 0.192), ink: Color(red: 0.906, green: 0.906, blue: 0.918),
            quiet: Color(red: 0.557, green: 0.557, blue: 0.588), warn: Color(red: 0.961, green: 0.620, blue: 0.043), ok: Color(red: 0.133, green: 0.773, blue: 0.369),
            accent: Color(red: 0.376, green: 0.584, blue: 0.976), fill: Color(red: 0.145, green: 0.388, blue: 0.922),
            mine: nil, mineInk: Color(red: 0.906, green: 0.906, blue: 0.918), theirs: nil, name: Color(red: 0.376, green: 0.584, blue: 0.976), solid: Color(red: 0.137, green: 0.137, blue: 0.153))
        case .warm: Palette(
            surface: Color(red: 1, green: 0.98, blue: 0.953), card: .white, body: Color(red: 0.984, green: 0.957, blue: 0.918), pill: Color(red: 0.957, green: 0.922, blue: 0.871),
            line: Color(red: 0.937, green: 0.890, blue: 0.824), ink: Color(red: 0.227, green: 0.165, blue: 0.125), quiet: Color(red: 0.49, green: 0.39, blue: 0.32),
            warn: Color(red: 0.54, green: 0.35, blue: 0), ok: Color(red: 0.13, green: 0.50, blue: 0.33), accent: Color(red: 0.73, green: 0.29, blue: 0.14),
            fill: Color(red: 0.76, green: 0.32, blue: 0.17), mine: Color(red: 0.76, green: 0.32, blue: 0.17), mineInk: .white,
            theirs: Color(red: 0.957, green: 0.922, blue: 0.871), name: Color(red: 0.227, green: 0.165, blue: 0.125), solid: .white)
        }
    }

    struct Palette {
        /// The ground of a window; see-through in the glass look.
        var surface: Color
        /// Raised on the ground: a key to pick, a copy button.
        var card: Color
        /// Sunk into the ground: the text box, code.
        var body: Color
        /// Soft fills: chips, a selected tile, the bar under a number.
        var pill: Color
        var line: Color, ink: Color, quiet: Color, warn: Color, ok: Color
        /// Links and focus.
        var accent: Color
        /// The main button, with white words on it.
        var fill: Color
        /// The person's words: fill and ink. nil: no box (the log).
        var mine: Color?, mineInk: Color
        /// The buddy's words in a bubble. nil: no box.
        var theirs: Color?
        /// The buddy's name in the log.
        var name: Color
        /// Never see-through: what covers other words, and the bubble, which has no blur behind its tail.
        var solid: Color
    }
}

/// The colours of the theme in use, under the names the views already know.
@MainActor enum Tone {
    private static var p: BuddyTheme.Palette { BuddyTheme.now.palette }
    static var surface: Color { p.surface }
    static var body: Color { p.body }
    static var card: Color { p.card }
    static var line: Color { p.line }
    static var ink: Color { p.ink }
    static var quiet: Color { p.quiet }
    static var warn: Color { p.warn }
    /// A number past its line, bright in every look: orange when high, red when the Mac is close to trouble.
    static func alarm(_ urgent: Bool) -> Color { urgent ? Color(red: 0.93, green: 0.27, blue: 0.22) : Color(red: 0.98, green: 0.56, blue: 0.12) }
    static var ok: Color { p.ok }
    static var fill: Color { p.fill }
    static var pill: Color { p.pill }
    static var accent: Color { p.accent }
    static var solid: Color { p.solid }
}

/// macOS's own blur of what lies behind the window, cut to rounded corners.
struct Frosted: NSViewRepresentable {
    var radius: CGFloat
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
        v.maskImage = Self.mask(radius)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.maskImage = Self.mask(radius) }

    /// A rounded rectangle that stretches in the middle: the corners keep their radius at any size.
    static func mask(_ r: CGFloat) -> NSImage {
        let side = r * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill(); NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill(); return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

extension View {
    /// The ground of one of the buddy's windows, in the theme in use: blur and tint, or a plain colour, with its outline.
    @MainActor func buddySurface(radius: CGFloat? = nil) -> some View {
        let t = BuddyTheme.now, r = radius ?? t.radius
        return self
            .background {
                ZStack {
                    if t == .glass { Frosted(radius: r) }
                    RoundedRectangle(cornerRadius: r, style: .continuous).fill(Tone.surface)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Tone.line))
            .environment(\.colorScheme, t.scheme)
    }
}
