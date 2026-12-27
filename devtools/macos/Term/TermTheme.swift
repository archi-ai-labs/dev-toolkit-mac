import AppKit

/// The window's colours: Dev Buddy's own, or one of two made for a terminal.
enum TermTheme: String, CaseIterable {
    case app, nord, paper
    private static let key = "terminalTheme"
    static var saved: TermTheme {
        get { UserDefaults.standard.string(forKey: key).flatMap(TermTheme.init) ?? .app }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
    var title: String {
        switch self {
        case .app: L("Dev Buddy", "Dev Buddy")
        case .nord: L("Nord, dark", "Nord, tối")
        case .paper: L("Paper, light", "Giấy, sáng")
        }
    }
    private var colours: (ground: String, ink: String, quiet: String, accent: String, onAccent: String, warn: String, bad: String)? {
        switch self {
        case .app: nil
        case .nord: ("#2e3440", "#e1e6ee", "#a9b3c4", "#88c0d0", "#232831", "#ebcb8b", "#e8929a")
        case .paper: ("#f8f4ea", "#352e24", "#6a6052", "#7a4a1e", "#fffaf0", "#875200", "#a83226")
        }
    }
    var palette: [Int]? {
        switch self {
        case .app: nil
        case .nord: [0x4C566A, 0xE08790, 0xA3BE8C, 0xEBCB8B, 0x8FB0D3, 0xC8A2C1, 0x88C0D0, 0xE5E9F0, 0x8E9AAF, 0xEE9CA4, 0xB9D3A3, 0xF3DAA5, 0xA6C3E2, 0xD7B8D1, 0xA2D3E0, 0xFFFFFF]
        case .paper: [0x2C261E, 0xA83226, 0x3F6B22, 0x875200, 0x2B5C93, 0x80407F, 0x1E6A6A, 0x6A6052, 0x72685A, 0xB53A2C, 0x46752A, 0x8D5A0C, 0x31659E, 0x8B4A8A, 0x267272, 0x1E1912]
        }
    }
    /// `app`: how Dev Buddy looks now.
    func look(_ app: FormLook) -> FormLook {
        guard let c = colours else { return app }
        var l = app
        l.dark = self == .nord; l.glass = false; l.serif = false; l.mono = false; l.corner = 16; l.small = 8
        l.ground = FormLook.colour(c.ground); l.ink = FormLook.colour(c.ink); l.quiet = FormLook.colour(c.quiet)
        l.accent = FormLook.colour(c.accent); l.onAccent = FormLook.colour(c.onAccent); l.warn = FormLook.colour(c.warn); l.bad = FormLook.colour(c.bad)
        l.field = FormLook.mix(l.ink, into: l.ground, l.dark ? 0.06 : 0.03)
        l.edge = FormLook.mix(l.quiet, into: l.ground, l.dark ? 0.62 : 0.68)
        return l
    }
    func terminal(_ l: FormLook) -> TermColours { TermColours(ground: l.ground, ink: l.ink, quiet: l.quiet, accent: l.accent, dark: l.dark, palette: palette) }
}

extension FormLook {
    /// For what lies round the page (lists, tabs, the line at the bottom): one shade back, so the page stands out.
    var behind: FormLook {
        var l = on(dark ? Self.mix(.black.usingColorSpace(.sRGB)!, into: ground, 0.42) : Self.mix(ink, into: ground, 0.1))
        l.page = ground
        return l
    }
    /// For a panel that lies over the page: one shade nearer.
    var raised: FormLook { on(dark ? Self.mix(ink, into: ground, 0.05) : Self.mix(.white.usingColorSpace(.sRGB)!, into: ground, 0.6)) }
    private func on(_ ground: NSColor) -> FormLook {
        var l = self
        l.ground = ground
        // Small grey words stay readable on it.
        var part: CGFloat = 0
        while Self.contrast(l.quiet, l.ground) < 4.6, part < 1 { part += 0.1; l.quiet = Self.mix(ink, into: quiet, part) }
        l.field = Self.mix(ink, into: l.ground, dark ? 0.06 : 0.03)
        l.edge = Self.mix(l.quiet, into: l.ground, dark ? 0.62 : 0.68)
        return l
    }
    /// For what opens over everything, wherever it was opened from.
    var front: FormLook {
        guard let page else { return self }
        var l = self
        l.ground = page; l.page = nil
        return l
    }
    /// A page's own shape: its corners and a thin edge.
    func frame(_ v: NSView) {
        v.wantsLayer = true
        v.layer?.backgroundColor = ground.cgColor; v.layer?.masksToBounds = true
        v.layer?.cornerRadius = min(corner, 10); v.layer?.borderWidth = 1; v.layer?.borderColor = shade(dark ? 0.13 : 0.16).cgColor
    }
}

/// Moves a view to its new place as a picture, so what is in it is laid out once and not at every step.
@MainActor
enum TermMotion {
    static var isOff: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let time = 0.24
    private static let ease = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)

    /// `was`: where it was seen last, in the same parent. nil: it is new, and comes in.
    static func glide(_ v: NSView, from was: NSRect?, scales: Bool = true) {
        guard !isOff, v.window != nil, let layer = v.layer, v.frame.width > 0, v.frame.height > 0 else { return }
        let to = v.frame
        guard let was else {
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0
            return add(a, to: layer, "come")
        }
        guard was != to, was.width > 0, was.height > 0 else { return }
        // About the layer's own corner, whichever that is.
        let anchor = layer.anchorPoint
        let sx = scales ? was.width / to.width : 1, sy = scales ? was.height / to.height : 1
        func spot(_ r: NSRect) -> NSPoint { NSPoint(x: r.minX + r.width * anchor.x, y: r.minY + r.height * anchor.y) }
        let a0 = spot(was), a1 = spot(to)
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = CATransform3DConcat(CATransform3DMakeScale(sx, sy, 1), CATransform3DMakeTranslation(a0.x - a1.x, a0.y - a1.y, 0))
        a.toValue = CATransform3DIdentity
        add(a, to: layer, "glide")
    }
    /// A short dip under the pointer: the press was taken.
    static func tap(_ v: NSView) {
        guard !isOff, let layer = v.layer, v.bounds.width > 0 else { return }
        let k: CGFloat = max(0.94, 1 - 6 / max(v.bounds.width, v.bounds.height)), x = v.bounds.width * (0.5 - layer.anchorPoint.x), y = v.bounds.height * (0.5 - layer.anchorPoint.y)
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = CATransform3DConcat(CATransform3DMakeScale(k, k, 1), CATransform3DMakeTranslation(x * (1 - k), y * (1 - k), 0))
        a.toValue = CATransform3DIdentity
        a.duration = 0.16; a.timingFunction = ease
        layer.add(a, forKey: "tap")
    }
    /// Another page in the same place.
    static func turn(_ v: NSView) {
        guard !isOff, let layer = v.layer else { return }
        let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0.3; a.duration = 0.14; a.timingFunction = ease
        layer.add(a, forKey: "turn")
    }
    /// The next page comes from the right, the one before from the left.
    static func push(_ v: NSView, forward: Bool) {
        guard !isOff, v.window != nil, let layer = v.layer else { return }
        let a = CABasicAnimation(keyPath: "transform.translation.x"), o = CABasicAnimation(keyPath: "opacity")
        a.fromValue = forward ? 36 : -36; o.fromValue = 0
        add(a, to: layer, "push"); add(o, to: layer, "come")
    }
    /// Out to the right, and then hidden. It can be called back on its way.
    static func leave(_ v: NSView, by dx: CGFloat) {
        guard !isOff, v.window != nil, let layer = v.layer else { v.isHidden = true; return }
        let a = CABasicAnimation(keyPath: "transform.translation.x")
        a.toValue = dx; a.fillMode = .forwards; a.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { if layer.animation(forKey: "leave") != nil { v.isHidden = true; layer.removeAnimation(forKey: "leave") } } }
        add(a, to: layer, "leave")
        CATransaction.commit()
    }
    private static func add(_ a: CABasicAnimation, to l: CALayer, _ key: String) { a.duration = time; a.timingFunction = ease; l.add(a, forKey: key) }
    /// Where it is on the display at this moment, in the middle of a move too.
    static func seen(_ v: NSView) -> NSRect {
        guard let p = v.layer?.presentation(), v.layer?.animation(forKey: "glide") != nil else { return v.frame }
        let t = p.transform, f = v.frame
        return NSRect(x: f.minX + t.m41, y: f.minY + t.m42, width: f.width * t.m11, height: f.height * t.m22)
    }
}
