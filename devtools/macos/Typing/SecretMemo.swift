import AppKit

/// What was found in the clips now held, so each is read once. In memory only, and gone with the clips (at most `ClipStore`'s number).
final class SecretMemo: @unchecked Sendable {
    private let gate = NSLock()
    private var known: [String: [SecretScan.Finding]] = [:]

    func findings(_ text: String) -> [SecretScan.Finding] {
        gate.lock(); let had = known[text]; gate.unlock()
        if let had { return had }
        let f = SecretScan.find(text)
        gate.lock(); known[text] = f; gate.unlock()
        return f
    }

    /// Reads a new clip off the main thread, before anybody opens the stack.
    func prepare(_ text: String) { DispatchQueue.global(qos: .utility).async { _ = self.findings(text) } }

    func keep(only items: [String]) {
        gate.lock(); defer { gate.unlock() }
        let held = Set(items)
        known = known.filter { held.contains($0.key) }
    }
}

/// How the stack shows and pastes one clip with a secret in it.
struct ClipMask {
    var masked: String
    var kinds: [SecretScan.Kind]
    var count: Int
    var place: PasteMask.Place
    var appName: String

    /// "2 secret", "API key".
    var what: String { count == 1 ? kinds[0].label : L("\(count) secrets", "\(count) secret") }

    /// Why this one of the two is chosen first.
    var why: String {
        switch place {
        case .chat: L("\(appName) is a chat", "\(appName) là chat")
        case .terminal: L("a command needs the real one", "lệnh cần bản thật")
        case .browser: L("a form may need the real one", "ô nhập có thể cần bản thật")
        case .other: ""
        }
    }
}

/// Two buttons in the stack: paste masked, or real. Clicking or M changes it; nothing is pasted by it.
final class MaskSwitch: NSStackView {
    var onPick: ((Bool) -> Void)?
    private let veiled = MaskPill(symbol: "eye.slash", title: L("Masked", "Bản che"))
    private let real = MaskPill(symbol: "key", title: L("Real", "Bản thật"))
    private let why = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        orientation = .horizontal; spacing = 6; alignment = .centerY
        why.font = .systemFont(ofSize: 12)
        why.textColor = .secondaryLabelColor
        why.lineBreakMode = .byTruncatingTail
        why.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for v in [veiled, real, why] { addArrangedSubview(v) }
        setCustomSpacing(10, after: real)
        veiled.onPress = { [weak self] in self?.onPick?(true) }
        real.onPress = { [weak self] in self?.onPick?(false) }
    }
    required init(coder: NSCoder) { fatalError() }

    func show(masked: Bool, why text: String) {
        veiled.chosen = masked; real.chosen = !masked
        why.stringValue = text
    }
}

/// The chosen one is light with dark letters, like a chosen Vault row in the same box.
private final class MaskPill: NSView {
    var onPress: (() -> Void)?
    var chosen = false { didSet { paint() } }
    private let icon = NSImageView(), title = NSTextField(labelWithString: "")
    private var hovered = false { didSet { paint() } }

    init(symbol: String, title text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 11, weight: .medium)
        icon.setAccessibilityElement(false)
        title.stringValue = text
        title.font = .systemFont(ofSize: 12, weight: .medium)
        let row = NSStackView(views: [icon, title])
        row.spacing = 5; row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            row.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 26),
        ])
        paint()
    }
    required init?(coder: NSCoder) { nil }

    private func paint() {
        let ink = chosen ? NSColor(srgbRed: 0.102, green: 0.114, blue: 0.129, alpha: 1) : .labelColor
        layer?.backgroundColor = (chosen ? NSColor(srgbRed: 0.949, green: 0.953, blue: 0.961, alpha: 1) : NSColor.white.withAlphaComponent(hovered ? 0.18 : 0.08)).cgColor
        title.textColor = ink; icon.contentTintColor = ink
    }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { onPress?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }
    override func accessibilityLabel() -> String? { title.stringValue }
    override func accessibilityValue() -> Any? { chosen }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }
}

/// A small line at the top of the screen after a masked paste: what was hidden, and the real one a click away.
/// Never takes the keyboard; goes by itself, and stays while the pointer is on it.
@MainActor
final class MaskNotice {
    static let shared = MaskNotice()
    static let lifetime: TimeInterval = 6
    private final class Panel: NSPanel { override var canBecomeKey: Bool { false } }
    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var timer: Timer?
    private var onReal: (() -> Void)?

    private init() {
        panel.level = .popUpMenu
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    func show(_ mask: ClipMask, pasted: Bool, onReal: @escaping () -> Void) {
        self.onReal = onReal
        let view = Self.view(mask, pasted: pasted, target: self, action: #selector(copyReal))
        panel.contentView = view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize, mouse = NSEvent.mouseLocation
        let room = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: room.midX - size.width / 2, y: room.maxY - size.height - 12, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        wait()
    }

    static func view(_ mask: ClipMask, pasted: Bool, target: AnyObject? = nil, action: Selector? = nil) -> NSView {
        let box = NSVisualEffectView()
        box.material = .hudWindow; box.state = .active; box.appearance = NSAppearance(named: .vibrantDark)
        box.wantsLayer = true; box.layer?.cornerRadius = 12; box.layer?.masksToBounds = true
        let icon = NSImageView(image: NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)!)
        icon.contentTintColor = .labelColor
        let line = NSTextField(labelWithString: pasted ? L("Pasted with \(mask.what) masked", "Đã dán, che \(mask.what)") : L("Copied with \(mask.what) masked", "Đã chép, che \(mask.what)"))
        line.font = .systemFont(ofSize: 13, weight: .medium); line.textColor = .labelColor
        let button = NSButton(title: L("Copy the real one", "Chép bản thật"), target: target, action: action)
        button.bezelStyle = .rounded; button.controlSize = .regular
        let row = NSStackView(views: [icon, line, button])
        row.spacing = 9; row.alignment = .centerY
        row.setCustomSpacing(14, after: line)
        row.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 10)
        row.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo: box.leadingAnchor), row.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                                     row.topAnchor.constraint(equalTo: box.topAnchor), row.bottomAnchor.constraint(equalTo: box.bottomAnchor)])
        return box
    }

    private func wait() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.lifetime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if NSMouseInRect(NSEvent.mouseLocation, self.panel.frame, false) { self.wait() } else { self.hide() }
            }
        }
    }
    func hide() { timer?.invalidate(); timer = nil; onReal = nil; panel.orderOut(nil) }
    @objc private func copyReal() { let act = onReal; hide(); act?() }
}
