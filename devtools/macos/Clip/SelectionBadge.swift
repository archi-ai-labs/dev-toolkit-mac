import AppKit
import ApplicationServices

/// The text selected in the focused element, read through Accessibility. Never sends ⌘C and never touches the
/// clipboard, so it can run after every selection.
/// Chrome and Electron apps (Cursor, VS Code, Slack…) build their accessibility tree only when asked: the first
/// read in such an app sets `AXManualAccessibility` on it, and web pages are read through text markers.
@MainActor
enum SelectedText {
    private static var askedApps: Set<pid_t> = []

    /// `retry` runs once more a moment later when the app has just been asked to build its tree.
    static func read(retry: @escaping (String?) -> Void) {
        guard Permissions.hands != .none, let front = NSWorkspace.shared.frontmostApplication else { return retry(nil) }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)   // a busy app must not freeze the menu bar app
        if let text = selection(in: app) { return retry(text) }
        guard !askedApps.contains(pid) else { return retry(nil) }
        askedApps.insert(pid)
        // Chromium and Electron honour this flag; other apps answer "unsupported" and nothing changes.
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { retry(selection(in: app)) }
    }

    private static func selection(in app: AXUIElement) -> String? {
        guard let element: AXUIElement = copy(app, kAXFocusedUIElementAttribute) else { return nil }
        if let subrole: String = copy(element, kAXSubroleAttribute), subrole == kAXSecureTextFieldSubrole as String { return nil }
        var text: String? = copy(element, kAXSelectedTextAttribute)
        if text?.isEmpty ?? true {
            // Web pages: the selection is a text-marker range on the web area, not plain selected text.
            if let range: CFTypeRef = copy(element, "AXSelectedTextMarkerRange") {
                var value: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(element, "AXStringForTextMarkerRange" as CFString, range, &value) == .success {
                    text = value as? String
                }
            }
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private static func copy<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(value) == AXUIElementGetTypeID() ? (value as! T) : nil }
        return value as? T
    }
}

/// Calls `onSelection` after the user selects text in another app: a mouse drag, or a double or triple click.
@MainActor
final class SelectionWatcher {
    var onSelection: ((String) -> Void)?
    /// Any click or key press elsewhere: the badge goes away.
    var onActivity: (() -> Void)?
    /// A click in another app (not a key press): closes a panel that opened by itself.
    var onMouseDown: (() -> Void)?
    private var monitors: [Any] = []
    private var downAt: NSPoint = .zero
    /// UsageClock time of the mouse-up that made the last selection (for the time-to-badge measure).
    private(set) var selectedAt: UInt64 = 0
    /// How the last selection was read: "ax" (Accessibility) or "copy" (⌘C fallback). For the usage log.
    private(set) var lastVia = "ax"
    static let maxLength = 5_000

    /// Apps whose text views do not give their selection to Accessibility. There, and only there, a selection
    /// is read the way ⌃⇧T T reads it: ⌘C, then the previous clipboard is put back and nothing reaches the
    /// clip history (SelectionGrabber). Elsewhere a selection never touches the clipboard.
    static let copyFallbackApps: Set<String> = ["ru.keepcoder.Telegram"]
    /// Reads the selection by ⌘C for `copyFallbackApps`; nil when nothing was selected.
    var readByCopy: (() async -> String?)?

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] e in
            self?.downAt = NSEvent.mouseLocation
            self?.onActivity?()
            self?.onMouseDown?()
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] e in
            self?.mouseUp(clicks: e.clickCount)
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] _ in
            self?.onActivity?()
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func mouseUp(clicks: Int) {
        let up = NSEvent.mouseLocation
        let dragged = hypot(up.x - downAt.x, up.y - downAt.y) > 4
        guard dragged || clicks >= 2 else { return }
        selectedAt = UsageClock.now()
        // The app updates its selection on mouse-up; ask a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return }
            let bundle = front.bundleIdentifier ?? ""
            SelectedText.read { [weak self] text in
                guard let self else { return }
                if let text {
                    guard text.count <= Self.maxLength else { return }
                    self.lastVia = "ax"
                    self.onSelection?(text)
                    return
                }
                guard Self.copyFallbackApps.contains(bundle), let readByCopy = self.readByCopy else { return }
                Task { @MainActor [weak self] in
                    guard let text = await readByCopy(), text.count <= Self.maxLength,
                          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle else { return }
                    self?.lastVia = "copy"
                    self?.onSelection?(text)
                }
            }
        }
    }
}

/// One clickable part of the pill: an icon and a word. Without `act` it only says something.
struct BadgePart {
    enum Look { case plain, accent, done, quiet }
    var icon: NSImage?
    var title: String
    var look: Look = .plain
    var chevron = false
    /// What VoiceOver reads, also the tooltip.
    var about: String
    /// How the badge ended when this part was pressed.
    var outcome: String
    /// Pressed, the badge stays: reading aloud, copying the result.
    var stays = false
    /// On a card: which line of buttons, from the top.
    var line = 0
    var act: (() -> Void)?

    static func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }
}

/// What a card says above its buttons: the thing copied, and under it what came of it, without a press.
struct BadgeNote {
    enum Result: Equatable { case none, loading(String), text(String), rows([Decoded.Row]) }
    /// What it is and how much, small above it.
    var what: CopyWhat
    /// The clearest thing on the card. Secrets are hidden in it already.
    var head: String
    /// Only these parts of it stand out; empty: all of it.
    var strong: [NSRange] = []
    var result: Result = .none
    /// Facts, not decoded text: larger, all of them, and a click on a value copies it.
    var facts = false
    /// How far it can be trusted, above the facts. With `busy` and no verdict yet, a spinner holds its place.
    var verdict: NetVerdict?
    /// The same width whatever comes, so that nothing moves.
    var steady = false
    /// What was asked for on the card, under the facts.
    var below: Result = .none
    /// A quiet line under the result.
    var aside: String?
    /// More is on its way: something turns before that line.
    var busy = false
    /// Said under it: it was corrected.
    var done: String?
    /// Said under it: something about it is wrong.
    var warn: String?
    /// A click on the text, or the pencil.
    var edit: (() -> Void)?
    /// With a result, both can be copied: a button right after each of the two.
    var copies: Copies?

    enum Side { case original, result }
    struct Copies {
        /// The last one pressed.
        var taken: Side?
        /// What the result copies: in a list, its button stands after this value.
        var value = ""
        /// The result is on the clipboard, not the original.
        var resultIsOn = false
        /// Of several values, the one pressed last, and what a press on one does.
        var takenValue: String?
        var takeValue: ((String) -> Void)?
        var take: (Side) -> Void
    }

    /// Long enough to read it.
    var stay: TimeInterval {
        switch result {
        case .none: SelectionBadge.copyLifetime
        case .loading: 15   // the result starts it again
        case .text(let t): min(25, max(8, 5 + Double(t.count) / 12))
        case .rows(let r): min(15, 8 + Double(r.count))
        }
    }
}

/// The app's one small pill next to the pointer. After a selection it shows the Dev Buddy logo and what the text decodes to; after
/// ⌘C pressed twice, one thing worth doing (Clip/CopyOffer.swift). Neutral card colours, like a system popover, so it does not shout
/// over the user's text. It never takes the keyboard: the next key still goes to their app. A click anywhere else lets the pill go, not a card.
/// It waits while the pointer is on it, then fades.
@MainActor
final class SelectionBadge {
    private final class BadgePanel: NSPanel {
        /// Only while the copied text is corrected on it, after a click.
        var typing = false
        override var canBecomeKey: Bool { typing }
        override var canBecomeMain: Bool { false }
    }

    /// The rounded card the parts sit in. It clips their hover fill to its corners, and knows when the pointer is on it.
    private final class CardView: NSView {
        var menuFor: (() -> NSMenu?)?
        override func menu(for event: NSEvent) -> NSMenu? { menuFor?() }
        var onHover: ((Bool) -> Void)?
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.cornerRadius = min(bounds.height / 2, 14)
            layer?.masksToBounds = true
            layer?.backgroundColor = TranslatePanel.Palette.card.cgColor
            layer?.borderColor = (BadgePlace.below ? .systemPurple : TranslatePanel.Palette.cardLine).cgColor
            layer?.borderWidth = BadgePlace.below ? 3 : 1   // told apart from the installed app's card at a glance
        }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }

    /// A text with its buttons right after the last word, on the next line when there is no room. A click on the text edits it.
    private final class FlowText: NSView {
        static let button = NSSize(width: 30, height: 24)
        private static let room: CGFloat = 3   // above and below, for buttons taller than a line
        private let storage = NSTextStorage(), layout = NSLayoutManager(), box: NSTextContainer
        private var tail = NSRect.zero
        private let onClick: (() -> Void)?
        private let first: CGFloat

        init(_ text: NSAttributedString, lines: Int, width: CGFloat, buttons: [NSView], onClick: (() -> Void)? = nil) {
            box = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
            box.lineFragmentPadding = 0
            self.onClick = onClick
            let font = text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 15) : .systemFont(ofSize: 15)
            first = Self.room + ceil(font.ascender)
            super.init(frame: .zero)
            storage.addLayoutManager(layout); layout.addTextContainer(box)
            let end = NSMutableAttributedString()
            if !buttons.isEmpty {   // the text system leaves the room for them and wraps it like a word
                let hole = NSTextAttachment(), wide = 6 + Self.button.width * CGFloat(buttons.count)
                hole.image = NSImage(size: NSSize(width: 1, height: 1))
                hole.bounds = NSRect(x: 0, y: font.descender, width: wide, height: font.ascender - font.descender)
                end.append(NSAttributedString(attachment: hole)); end.addAttribute(.font, value: font, range: NSRange(location: 0, length: 1))
            }
            func fits(_ n: Int) -> Bool {
                let s = NSMutableAttributedString(attributedString: n < text.length ? text.attributedSubstring(from: (text.string as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: 0, length: n))) : text)
                if n < text.length { s.append(NSAttributedString(string: "…", attributes: s.length > 0 ? s.attributes(at: s.length - 1, effectiveRange: nil) : [.font: font])) }
                s.append(end)
                storage.setAttributedString(s); layout.ensureLayout(for: box)
                var count = 0
                layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: box)) { _, _, _, _, _ in count += 1 }
                return count <= lines
            }
            if !fits(text.length) {
                var low = 1, high = text.length
                while high - low > 1 { let mid = (low + high) / 2; if fits(mid) { low = mid } else { high = mid } }
                _ = fits(low)
            }
            let said = storage.string.replacingOccurrences(of: "\u{FFFC}", with: "")
            func hole() -> NSRect {
                layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: storage.length - 1, length: 1), actualCharacterRange: nil), in: box)
            }
            // Alone on a line they belong to nothing: the last word comes with them.
            if !buttons.isEmpty, hole().minX < 1, let space = said.range(of: " ", options: .backwards), said.distance(from: space.upperBound, to: said.endIndex) < 20 {
                storage.replaceCharacters(in: NSRange(space, in: said), with: "\n")
                layout.ensureLayout(for: box)
            }
            let used = layout.usedRect(for: box)
            if !buttons.isEmpty {
                tail = hole().offsetBy(dx: 0, dy: Self.room)
                for (i, b) in buttons.enumerated() {
                    b.translatesAutoresizingMaskIntoConstraints = false
                    addSubview(b)
                    NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: leadingAnchor, constant: (tail.minX > 0 ? tail.minX + 6 : -6) + Self.button.width * CGFloat(i)),
                                                 b.centerYAnchor.constraint(equalTo: topAnchor, constant: tail.midY),
                                                 b.widthAnchor.constraint(equalToConstant: Self.button.width), b.heightAnchor.constraint(equalToConstant: Self.button.height)])
                }
            }
            translatesAutoresizingMaskIntoConstraints = false
            widthAnchor.constraint(equalToConstant: ceil(used.maxX)).isActive = true
            heightAnchor.constraint(equalToConstant: ceil(used.maxY) + 2 * Self.room).isActive = true
            setAccessibilityElement(true); setAccessibilityRole(.staticText)
            setAccessibilityValue(said)
        }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override var firstBaselineOffsetFromTop: CGFloat { first }
        override func draw(_ dirtyRect: NSRect) { layout.drawGlyphs(forGlyphRange: layout.glyphRange(for: box), at: NSPoint(x: 0, y: Self.room)) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() } }
        override func resetCursorRects() {
            guard onClick != nil else { return }
            guard tail != .zero else { return addCursorRect(bounds, cursor: .iBeam) }
            addCursorRect(NSRect(x: 0, y: 0, width: bounds.width, height: max(0, tail.minY - Self.room)), cursor: .iBeam)
            addCursorRect(NSRect(x: 0, y: tail.minY - Self.room, width: tail.minX, height: bounds.maxY - tail.minY + Self.room), cursor: .iBeam)
        }
    }

    /// The whole copied text. Return saves, ⇧Return is a new line, Esc leaves; while an input method is composing, all three are its own.
    final class EditView: NSTextView {
        var onSave: (() -> Void)?, onCancel: (() -> Void)?
        /// Around ⌘X and ⌘C, which write to the clipboard being corrected.
        var usesClipboard: ((() -> Void) -> Void)?
        private var composing = false
        /// Dots stand in it instead of the text: they are not edited, copied or replaced.
        var locked = false

        override func keyDown(with event: NSEvent) {
            composing = hasMarkedText()
            defer { composing = false }
            guard !composing, !locked else {
                if locked { if [36, 76].contains(event.keyCode) { onSave?() } else if event.keyCode == 53 { onCancel?() } else { NSSound.beep() } } else { super.keyDown(with: event) }
                return
            }
            switch event.keyCode {
            case 36, 76:   // Return, Enter
                if event.modifierFlags.isDisjoint(with: [.shift, .option]) { onSave?() } else { insertText("\n", replacementRange: selectedRange()) }
            case 53: onCancel?()
            default: super.keyDown(with: event)
            }
        }
        /// The Return or Esc that ended a composition did just that.
        override func doCommand(by selector: Selector) { if !composing || (selector != #selector(insertNewline(_:)) && selector != #selector(cancelOperation(_:))) { super.doCommand(by: selector) } }
        /// The app has no Edit menu in front while another app is active.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard window?.firstResponder === self, !hasMarkedText(), mods == .command || mods == [.command, .shift] else { return super.performKeyEquivalent(with: event) }
            if locked, ["x", "c", "v", "a", "z"].contains(event.charactersIgnoringModifiers?.lowercased()) { return true }
            switch (event.charactersIgnoringModifiers?.lowercased(), mods == .command) {
            case ("x", true): cut(nil)
            case ("c", true): copy(nil)
            case ("v", true): paste(nil)
            case ("a", true): selectAll(nil)
            case ("z", true): undoManager?.undo()
            case ("z", false): undoManager?.redo()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        override func cut(_ sender: Any?) { if locked { return }; if let usesClipboard { usesClipboard { super.cut(sender) } } else { super.cut(sender) } }
        override func copy(_ sender: Any?) { if locked { return }; if let usesClipboard { usesClipboard { super.copy(sender) } } else { super.copy(sender) } }
    }

    private final class PartView: NSView {
        let part: BadgePart
        var onClick: (() -> Void)?
        var menuFor: (() -> NSMenu?)?
        private var hover = false { didSet { needsDisplay = true } }

        /// `big`: on a card, which is read; the pill after a selection stays small.
        /// `small`: an icon in a text, with round corners of its own.
        init(_ part: BadgePart, big: Bool, small: Bool = false) {
            self.part = part
            super.init(frame: .zero)
            wantsLayer = true
            translatesAutoresizingMaskIntoConstraints = false
            let ink = part.look == .accent ? TranslatePanel.Palette.teal : part.look == .done ? TranslatePanel.Palette.ok : part.look == .quiet ? TranslatePanel.Palette.quiet : TranslatePanel.Palette.ink
            var views: [NSView] = []
            if let image = part.icon {
                let v = NSImageView(image: image)
                if image.isTemplate {
                    v.contentTintColor = part.look == .plain ? TranslatePanel.Palette.teal : ink
                    v.symbolConfiguration = .init(pointSize: big ? 14 : 12, weight: .semibold)
                } else {   // the app's logo
                    v.imageScaling = .scaleProportionallyUpOrDown
                    v.widthAnchor.constraint(equalToConstant: 18).isActive = true
                    v.heightAnchor.constraint(equalToConstant: 18).isActive = true
                }
                views.append(v)
            }
            let title = NSTextField(labelWithString: part.title)
            title.textColor = ink
            title.font = .systemFont(ofSize: big ? 14 : 12.5, weight: .semibold)
            if !part.title.isEmpty { views.append(title) }
            if part.chevron, let image = BadgePart.symbol("chevron.right") {
                let v = NSImageView(image: image)
                v.contentTintColor = TranslatePanel.Palette.quiet
                v.symbolConfiguration = .init(pointSize: 10, weight: .bold)
                views.append(v)
            }
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal; stack.spacing = 6; stack.alignment = .centerY
            stack.edgeInsets = NSEdgeInsets(top: 0, left: part.icon?.isTemplate == false ? 6 : big ? 14 : 10, bottom: 0, right: part.chevron ? 10 : big ? 14 : 12)
            if small { (views.first as? NSImageView)?.symbolConfiguration = .init(pointSize: 13, weight: .semibold); stack.edgeInsets = NSEdgeInsets(); stack.alignment = .centerY; layer?.cornerRadius = 6 }
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            NSLayoutConstraint.activate(small ? [stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor)] : [
                stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            toolTip = part.about
            setAccessibilityElement(true)
            setAccessibilityRole(part.act == nil ? .staticText : .button)
            setAccessibilityLabel(part.about)
        }
        required init?(coder: NSCoder) { fatalError() }

        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.backgroundColor = (hover && part.act != nil ? TranslatePanel.Palette.hover : NSColor.clear).cgColor
        }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { hover = true }
        override func mouseExited(with event: NSEvent) { hover = false }
        /// The app is never in front when the badge shows: without this the first click would only be swallowed.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() } }
        override func menu(for event: NSEvent) -> NSMenu? { menuFor?() }
        override func resetCursorRects() { if part.act != nil { addCursorRect(bounds, cursor: .pointingHand) } }
        override func accessibilityPerformPress() -> Bool { onClick?(); return part.act != nil }
    }

    /// A fact that is copied by a click on it. The sign for it shows under the pointer; ✓ stays once it is copied.
    private final class ValueView: NSView {
        private let sign = NSImageView(), done: Bool, value: NSTextField, act: () -> Void
        init(_ value: NSTextField, done: Bool, act: @escaping () -> Void) {
            self.value = value; self.done = done; self.act = act
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            sign.image = BadgePart.symbol(done ? "checkmark" : "doc.on.doc")
            sign.contentTintColor = done ? TranslatePanel.Palette.ok : TranslatePanel.Palette.teal
            sign.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
            sign.isHidden = !done
            for v in [value, sign] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
            NSLayoutConstraint.activate([value.leadingAnchor.constraint(equalTo: leadingAnchor), value.topAnchor.constraint(equalTo: topAnchor), value.bottomAnchor.constraint(equalTo: bottomAnchor),
                                         sign.leadingAnchor.constraint(equalTo: value.trailingAnchor, constant: 6), sign.centerYAnchor.constraint(equalTo: value.centerYAnchor),
                                         sign.widthAnchor.constraint(equalToConstant: 18), sign.trailingAnchor.constraint(equalTo: trailingAnchor)])
            toolTip = L("Click to copy", "Bấm để chép")
            setAccessibilityElement(true); setAccessibilityRole(.button)
            setAccessibilityLabel(value.stringValue); setAccessibilityHelp(done ? L("Copied", "Đã chép") : toolTip)
        }
        required init?(coder: NSCoder) { fatalError() }
        override var firstBaselineOffsetFromTop: CGFloat { value.firstBaselineOffsetFromTop }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { sign.isHidden = false }
        override func mouseExited(with event: NSEvent) { sign.isHidden = !done }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { act() } }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func accessibilityPerformPress() -> Bool { act(); return true }
    }

    private let panel = BadgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let card = CardView()
    private let column = NSStackView()
    private lazy var steadyWidth = column.widthAnchor.constraint(equalToConstant: Self.width)
    private var hovering = false, pointer = NSPoint.zero, menu: (() -> NSMenu?)?
    /// It is a card about a copy, not the pill after a selection.
    private(set) var note: BadgeNote?
    /// The field, while the copied text is corrected; `foot` is what stands under it.
    private var editor: EditView?, editorHeight: NSLayoutConstraint?, foot = NSStackView()
    var isEditing: Bool { editor != nil }
    /// The text while the field hides it: it is not in the field then, for VoiceOver neither.
    private var kept: String?
    var edited: String? { kept ?? editor?.string }
    /// nil: nothing is being corrected.
    var isHidden: Bool? { editor == nil ? nil : kept != nil }
    func hideText(_ on: Bool) {
        guard let editor, on != (kept != nil) else { return }
        let text = edited ?? ""
        kept = on ? text : nil
        editor.undoManager?.removeAllActions()   // it would bring the text back into a hidden field
        editor.locked = on; editor.isEditable = !on
        editor.string = on ? CopySecret.dots + CopySecret.dots : text
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        fitEditor()
        panel.makeFirstResponder(editor)
    }
    private var hideTimer: Timer?, until: TimeInterval = 0
    private var clicks: Any?
    private var onEnd: ((String, Int) -> Void)?
    private var shownAt: UInt64?
    private var leaving = false, pressed = false   // pressed: a part that lets it stay was used
    /// The text it is about, while it is up: the same selection again does not start it over.
    private(set) var shownText: String?

    static let height: CGFloat = 28, cardHeight: CGFloat = 38
    /// After a selection.
    static let lifetime: TimeInterval = 6
    /// After a copy; and once the pointer has left it.
    static let copyLifetime: TimeInterval = 5, afterHover: TimeInterval = 2.5
    /// A card with something to press.
    static let pressLifetime: TimeInterval = 9
    /// VoiceOver needs the time to get there.
    static let voiceOverLifetime: TimeInterval = 30

    var isShowing: Bool { panel.isVisible }
    func isIts(_ window: NSWindow) -> Bool { window === panel }

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        card.wantsLayer = true
        card.onHover = { [weak self] on in self?.hover(on) }
        column.orientation = .vertical; column.spacing = 0; column.alignment = .leading
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        card.menuFor = { [weak self] in self?.openMenu() }
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor), column.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            column.topAnchor.constraint(equalTo: card.topAnchor), column.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        panel.contentView = card
    }

    // MARK: After a selection

    /// Shows `label` (what was recognised) next to the pointer; `onOpen` runs when it is clicked.
    /// With `onTranslate`, a Translate part sits beside it. `selectedAt` (UsageClock) is when the
    /// selection was made, for the time-to-badge measure.
    /// Usage log: `badge.shown` when it appears, `badge.outcome` when it goes (decode, translate, timeout,
    /// dismissed, replaced) with how long it was up. Never the text.
    func show(text: String, label: String, selectedAt: UInt64? = nil, onTranslate: (() -> Void)? = nil, onOpen: @escaping () -> Void) {
        guard !isEditing else { return }
        var parts = [BadgePart(icon: NSApp.applicationIconImage, title: label, chevron: true, about: L("Decode: \(label)", "Giải mã: \(label)"), outcome: "decode", act: onOpen)]
        if let onTranslate {
            parts.append(BadgePart(icon: BadgePart.symbol("translate"), title: L("Translate", "Dịch"), look: .accent, about: L("Translate this text", "Dịch đoạn này"),
                                   outcome: "translate", act: onTranslate))
        }
        show(parts, about: text, stay: Self.lifetime) { outcome, ms in
            UsageLog.shared.log("badge.outcome", ["outcome": outcome, "kind": label, "ms": ms])
        }
        var props: [String: Any] = ["kind": label, "translate": onTranslate != nil]
        if let selectedAt { props["ms"] = UsageClock.ms(since: selectedAt) }
        UsageLog.shared.log("badge.shown", props)
    }

    // MARK: Any badge

    /// `menu`: on a right click. `keepPlace`: where the last one stood, when this one answers a click on it.
    /// `onEnd`: once, with the pressed part's outcome or timeout, dismissed or replaced, and how long it was up.
    func show(_ parts: [BadgePart], note: BadgeNote? = nil, about text: String?, stay: TimeInterval, keepPlace: Bool = false, menu: (() -> NSMenu?)? = nil, onEnd: @escaping (String, Int) -> Void) {
        guard !isEditing else { return }   // nothing takes the place of a text somebody is correcting
        let place = panel.frame
        finish("replaced")
        shownText = text
        self.onEnd = onEnd
        self.menu = menu
        if !keepPlace { pointer = NSEvent.mouseLocation; hovering = false }
        lay(parts, note)
        put(keepPlace ? place : nil)
        panel.alphaValue = keepPlace || Self.still ? 1 : 0
        panel.orderFrontRegardless()
        if panel.alphaValue < 1 { fade(to: 1, 0.12) }
        shownAt = UsageClock.now()
        // A card stays its time: people copy and click on at once, and it would be gone before it was read.
        if note == nil { clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.finish("dismissed") } }   // clicks need no permission
        wait(NSWorkspace.shared.isVoiceOverEnabled ? Self.voiceOverLifetime : stay)
        if hovering { hideTimer?.invalidate() }
    }

    /// The result came: the card grows where it is and its time starts again.
    func update(_ parts: [BadgePart], note: BadgeNote) {
        guard shownAt != nil, !isEditing else { return }
        let place = panel.frame
        lay(parts, note)
        put(hovering || note.steady ? place : nil)
        hovering = hovering && panel.frame.contains(NSEvent.mouseLocation)   // smaller now, it may have left the pointer
        if leaving { leaving = false; fade(to: 1, 0.1) }
        wait(NSWorkspace.shared.isVoiceOverEnabled ? Self.voiceOverLifetime : note.stay)
        if hovering { hideTimer?.invalidate() }
    }

    /// `kept`: the place it had. Its top edge stays there, so that what is being read does not move.
    private func put(_ kept: NSRect?) {
        let size = NSSize(width: ceil(card.fittingSize.width), height: ceil(card.fittingSize.height))
        let at = kept.map { NSPoint(x: $0.minX, y: $0.maxY) } ?? pointer
        let area = (NSScreen.screens.first { NSMouseInRect(at, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = BadgePlace.origin(size, pointer: pointer, in: area)
        if let kept { origin = NSPoint(x: min(kept.minX, area.maxX - size.width - 4), y: max(kept.maxY - size.height, area.minY + 4)) }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        card.needsDisplay = true
        panel.invalidateShadow()
    }

    private func openMenu() -> NSMenu? {
        guard !isEditing, let m = menu?() else { return nil }
        hideTimer?.invalidate()
        DispatchQueue.main.async { [weak self] in self?.wait(Self.afterHover, atLeast: true) }   // runs once the menu is closed
        return m
    }

    static let width: CGFloat = 440

    // MARK: Correcting it

    /// The card turns into a field with the whole text and takes the keyboard. It stays until `endEdit`.
    func edit(_ text: String, hidden: Bool, hint: String?, _ parts: [BadgePart], usesClipboard: @escaping (() -> Void) -> Void, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        guard shownAt != nil, !isEditing else { return }
        let place = panel.frame
        hideTimer?.invalidate()
        if leaving { leaving = false; fade(to: 1, 0.1) }
        layEditor(text, hint, parts, hidden: hidden)
        editor?.usesClipboard = usesClipboard
        editor?.onSave = { [weak self] in if let s = self?.edited { save(s) } }
        editor?.onCancel = cancel
        editor?.delegate = grow
        grow.changed = { [weak self] in guard let self else { return }; self.fitEditor(); self.put(self.panel.frame) }
        put(place)
        panel.typing = true
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
    }
    /// Something to know or to choose, under the field.
    func tell(_ words: String?, _ parts: [BadgePart], quiet: Bool = false) {
        guard isEditing else { return }
        layFoot(words, quiet ? TranslatePanel.Palette.quiet : TranslatePanel.Palette.warn, parts)
        put(panel.frame)
        guard let words, !quiet else { return }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    /// The keyboard goes back to the app the person is in: it was in front all the time.
    func endEdit(_ outcome: String) { finish(outcome) }

    private final class Grow: NSObject, NSTextViewDelegate {
        var changed: (() -> Void)?
        func textDidChange(_ notification: Notification) { changed?() }
    }
    private let grow = Grow()

    private func fitEditor() {
        guard let editor, let box = editor.textContainer, let layout = editor.layoutManager else { return }
        layout.ensureLayout(for: box)
        editorHeight?.constant = min(260, max(56, ceil(layout.usedRect(for: box).height) + 2 * editor.textContainerInset.height))
    }

    private func layEditor(_ text: String, _ hint: String?, _ parts: [BadgePart], hidden: Bool = false) {
        let width = Self.width - 28
        let e = EditView(frame: NSRect(x: 0, y: 0, width: width, height: 56))
        e.isRichText = false; e.importsGraphics = false; e.allowsUndo = true
        e.isAutomaticQuoteSubstitutionEnabled = false; e.isAutomaticDashSubstitutionEnabled = false; e.isAutomaticTextReplacementEnabled = false
        e.isAutomaticSpellingCorrectionEnabled = false; e.isAutomaticLinkDetectionEnabled = false; e.smartInsertDeleteEnabled = false
        e.font = .systemFont(ofSize: 16); e.textColor = TranslatePanel.Palette.ink; e.insertionPointColor = TranslatePanel.Palette.teal
        e.drawsBackground = false
        e.textContainerInset = NSSize(width: 4, height: 7)
        e.isVerticallyResizable = true; e.autoresizingMask = .width
        e.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        if hidden, #available(macOS 14, *) { e.inlinePredictionType = .no }
        e.string = hidden ? "" : text   // a secret never gets into the field before Show
        kept = nil
        e.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        e.setAccessibilityLabel(L("The copied text", "Đoạn vừa chép"))
        let scroll = NSScrollView(frame: e.frame)
        scroll.documentView = e
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        let frame = NSBox()
        frame.boxType = .custom; frame.titlePosition = .noTitle; frame.cornerRadius = 8; frame.contentViewMargins = .zero
        frame.borderWidth = 1.5; frame.borderColor = TranslatePanel.Palette.teal; frame.fillColor = TranslatePanel.Palette.body
        frame.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([frame.widthAnchor.constraint(equalToConstant: width),
                                     scroll.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: 2), scroll.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -2),
                                     scroll.topAnchor.constraint(equalTo: frame.topAnchor, constant: 2), scroll.bottomAnchor.constraint(equalTo: frame.bottomAnchor, constant: -2)])
        let height = scroll.heightAnchor.constraint(equalToConstant: 56)
        height.isActive = true
        editor = e; editorHeight = height
        if hidden { kept = text; e.locked = true; e.isEditable = false; e.string = CopySecret.dots + CopySecret.dots }
        fitEditor()

        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let box = NSStackView(views: [frame])
        box.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 10, right: 14)
        column.addArrangedSubview(box)
        foot = NSStackView()
        foot.orientation = .vertical; foot.spacing = 0; foot.alignment = .leading
        column.addArrangedSubview(foot)
        foot.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        layFoot(hint, TranslatePanel.Palette.quiet, parts)
        e.scrollRangeToVisible(e.selectedRange())
    }

    private func layFoot(_ words: String?, _ color: NSColor, _ parts: [BadgePart]) {
        foot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let words {
            foot.addArrangedSubview(Self.inset(Self.words(words, .systemFont(ofSize: 13), color, lines: 2, width: Self.width - 36), left: 18, bottom: 11))
        }
        addEdge(to: foot)
        foot.addArrangedSubview(buttons(parts))
        card.layoutSubtreeIfNeeded()
    }

    private func addEdge(to stack: NSStackView) {
        let edge = Self.line()
        stack.addArrangedSubview(edge)
        edge.heightAnchor.constraint(equalToConstant: 1).isActive = true
        edge.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private static func words(_ s: String, _ font: NSFont, _ color: NSColor, lines: Int, width: CGFloat) -> NSTextField {
        let v = NSTextField(wrappingLabelWithString: s)
        v.font = font; v.textColor = color; v.isSelectable = false
        v.maximumNumberOfLines = lines; v.cell?.truncatesLastVisibleLine = true
        v.preferredMaxLayoutWidth = min(width, ceil((s as NSString).size(withAttributes: [.font: font]).width) + 4)
        v.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        return v
    }

    /// Words for something that is waited for, with the system's spinner before them: words alone do not say that anything goes on.
    private static func turning(_ s: String) -> NSView {
        let wheel = NSProgressIndicator()
        wheel.style = .spinning; wheel.controlSize = .small; wheel.isIndeterminate = true
        wheel.setAccessibilityLabel(s)
        wheel.startAnimation(nil)
        let line = NSStackView(views: [wheel, words(s, .systemFont(ofSize: 15), TranslatePanel.Palette.soft, lines: 1, width: width - 60)])
        line.orientation = .horizontal; line.spacing = 9; line.alignment = .centerY
        return line
    }

    /// The copied thing with its icon and the way to close it; under it the result.
    private func lay(_ note: BadgeNote) {
        let icon = NSImageView(image: BadgePart.symbol(note.what.symbol) ?? NSImage())
        icon.contentTintColor = TranslatePanel.Palette.quiet
        icon.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let about = Self.words((BadgePlace.below ? L("NEW, TRIAL · ", "THẺ MỚI, BẢN THỬ · ") : "") + (note.copies?.resultIsOn == true ? note.what.original : note.what.line), .systemFont(ofSize: 13, weight: BadgePlace.below ? .bold : .regular),
                               BadgePlace.below ? .systemPurple : TranslatePanel.Palette.quiet, lines: 1, width: Self.width - 86)
        about.identifier = .init("what")
        let close = PartView(BadgePart(icon: BadgePart.symbol("xmark"), title: "", look: .quiet, about: L("Close", "Đóng"), outcome: "closed", act: {}), big: true)
        close.onClick = { [weak self] in self?.finish("closed") }
        close.widthAnchor.constraint(equalToConstant: 42).isActive = true
        close.heightAnchor.constraint(equalToConstant: Self.cardHeight).isActive = true
        let top = NSStackView(views: [icon, about, NSView(), close])
        top.orientation = .horizontal; top.spacing = 9; top.alignment = .centerY
        top.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 0)
        column.addArrangedSubview(top)
        top.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        // The same whatever came of it.
        let head = NSMutableAttributedString(string: note.head, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: note.strong.isEmpty ? .medium : .regular),
                                                                             .foregroundColor: note.strong.isEmpty ? TranslatePanel.Palette.ink : TranslatePanel.Palette.quiet])
        for r in note.strong { head.addAttributes([.font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: TranslatePanel.Palette.ink], range: r) }
        var after: [NSView] = []
        if let copies = note.copies { after.append(copyButton(.original, copies)) }
        if let edit = note.edit {
            after.append(inText(BadgePart(icon: BadgePart.symbol("pencil"), title: "", look: .quiet, about: L("Edit before pasting", "Sửa trước khi dán"), outcome: "used", act: edit), edit))
        }
        column.addArrangedSubview(Self.inset(FlowText(head, lines: 5, width: Self.width - 32, buttons: after, onClick: note.edit), left: 16, bottom: 9))
        for (words, symbol, color) in [(note.done, "checkmark", TranslatePanel.Palette.ok), (note.warn, "exclamationmark.triangle", TranslatePanel.Palette.warn)] {
            guard let words else { continue }
            let tick = NSImageView(image: BadgePart.symbol(symbol) ?? NSImage())
            tick.contentTintColor = color
            tick.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
            tick.widthAnchor.constraint(equalToConstant: 20).isActive = true
            let line = NSStackView(views: [tick, Self.words(words, .systemFont(ofSize: 13, weight: .medium), color, lines: 2, width: Self.width - 60)])
            line.spacing = 9
            column.addArrangedSubview(Self.inset(line, left: 14, bottom: 10))
        }

        var under: [NSView] = []
        switch note.result {
        case .none: break
        case .loading(let s): under = [Self.turning(s)]
        case .text(let s): under = [FlowText(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: TranslatePanel.Palette.soft]), lines: 12, width: Self.width - 32,
                                       buttons: note.copies.map { [copyButton(.result, $0)] } ?? [])]
        case .rows(let rows) where note.facts: under = factLines(rows, beside: note.below, note)
        case .rows(let rows):
            // "Your time, Asia/Ho_Chi_Minh": the panel has the whole label.
            let small = NSFont.systemFont(ofSize: 13), rows = rows.prefix(4).map { Decoded.Row(label: String($0.label.prefix { $0 != "," }), value: $0.value) }
            let side = min(150, rows.map { ceil(($0.label as NSString).size(withAttributes: [.font: small]).width) + 5 }.max() ?? 0)
            let main = rows.firstIndex { $0.value == note.copies?.value } ?? rows.count - 1   // the one its button copies
            under = rows.enumerated().map { i, r in
                let label = Self.words(r.label, small, TranslatePanel.Palette.quiet, lines: 1, width: side)
                label.widthAnchor.constraint(equalToConstant: side).isActive = true
                let mono = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), lines = rows.count == 1 ? 6 : 2, width = Self.width - 42 - side
                let value: NSView = if let copies = note.copies, i == main {
                    FlowText(NSAttributedString(string: r.value, attributes: [.font: mono, .foregroundColor: TranslatePanel.Palette.soft]), lines: lines, width: width, buttons: [copyButton(.result, copies)])
                } else { Self.words(r.value, mono, TranslatePanel.Palette.soft, lines: lines, width: width) }
                let line = NSStackView(views: [label, value])
                line.orientation = .horizontal; line.spacing = 8; line.alignment = .firstBaseline
                return line
            }
        }
        if note.verdict != nil || note.busy && note.facts { under.insert(Self.verdict(note.verdict), at: 0) }
        if let aside = note.aside { under.append(note.busy && !note.facts ? Self.turning(aside) : Self.words(aside, .systemFont(ofSize: 13), TranslatePanel.Palette.quiet, lines: 2, width: Self.width - 32)) }
        guard !under.isEmpty else { return }
        addEdge(to: column)
        let box = NSStackView(views: under)
        box.orientation = .vertical; box.alignment = .leading; box.spacing = note.facts ? 8 : 6
        box.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 11, right: 16)
        column.addArrangedSubview(box)
        under.forEach { $0.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -16).isActive = true }
        if note.verdict != nil || note.busy, note.facts, let first = under.first { box.setCustomSpacing(12, after: first) }
        steadyWidth.isActive = note.steady
        let extra: [NSView] = switch note.below {
        case .loading(let s): [Self.turning(s)]
        case .rows(let rows): factLines(rows, beside: note.result, note)
        case .none, .text: []
        }
        guard !extra.isEmpty else { return }
        addEdge(to: column)
        let more = NSStackView(views: extra)
        more.orientation = .vertical; more.alignment = .leading; more.spacing = 8
        more.edgeInsets = box.edgeInsets
        column.addArrangedSubview(more)
        extra.forEach { $0.trailingAnchor.constraint(lessThanOrEqualTo: more.trailingAnchor, constant: -16).isActive = true }
    }

    /// Facts by name, one under the other; `beside`: the other list on the card, whose names are as wide.
    private func factLines(_ rows: [Decoded.Row], beside: BadgeNote.Result, _ note: BadgeNote) -> [NSView] {
        let small = NSFont.systemFont(ofSize: 13)
        var all = rows
        if case .rows(let others) = beside { all += others }
        let side = min(170, all.map { ceil(($0.label as NSString).size(withAttributes: [.font: small]).width) + 5 }.max() ?? 0)
        // Judged already while the rest is on its way: the spinner stands where the first answer will.
        let first = note.busy && note.verdict != nil ? rows.firstIndex { $0.value == NetCard.later } : nil
        return rows.enumerated().map { i, r in
            let label = Self.words(r.label, small, TranslatePanel.Palette.quiet, lines: 1, width: side)
            label.widthAnchor.constraint(equalToConstant: side).isActive = true
            let value = Self.words(r.value, .systemFont(ofSize: 15), r.words ? TranslatePanel.Palette.quiet : TranslatePanel.Palette.soft, lines: note.steady && !r.words ? 2 : 3, width: Self.width - 72 - side)
            let shown: NSView = i == first ? Self.turning(L("Looking up…", "Đang tra cứu…"))
                : r.words ? value : ValueView(value, done: note.copies?.takenValue == r.value) { [weak self] in self?.pressed = true; note.copies?.takeValue?(r.value) }
            let line = NSStackView(views: [label, shown])
            line.orientation = .horizontal; line.spacing = 12; line.alignment = i == first ? .centerY : .firstBaseline
            return line
        }
    }

    /// A sign, a few words and the reasons under them. Colour only for danger and caution, and never colour alone.
    private static func verdict(_ v: NetVerdict?) -> NSView {
        let (symbol, color) = switch v?.level {
        case .danger: ("xmark.octagon.fill", TranslatePanel.Palette.danger)
        case .caution: ("exclamationmark.triangle.fill", TranslatePanel.Palette.warn)
        case .fine: ("checkmark.circle", TranslatePanel.Palette.quiet)
        case .unsure, nil: ("questionmark.circle", TranslatePanel.Palette.quiet)
        }
        let title: NSView
        if let v {
            let sign = NSImageView(image: BadgePart.symbol(symbol) ?? NSImage())
            sign.contentTintColor = color; sign.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
            sign.widthAnchor.constraint(equalToConstant: 20).isActive = true
            let line = NSStackView(views: [sign, words(v.title, .systemFont(ofSize: 15, weight: .semibold), v.level == .danger || v.level == .caution ? color : TranslatePanel.Palette.ink, lines: 1, width: width - 62)])
            line.spacing = 8; line.alignment = .centerY
            title = line
        } else { title = turning(L("Looking up…", "Đang tra cứu…")) }
        title.heightAnchor.constraint(equalToConstant: 20).isActive = true
        // The line of reasons is there from the start, empty until they come.
        let why = words(v?.line ?? " ", .systemFont(ofSize: 13), TranslatePanel.Palette.soft, lines: 3, width: width - 60)
        let box = NSStackView(views: [title, inset(why, left: 28, bottom: 0)])
        box.orientation = .vertical; box.alignment = .leading; box.spacing = 3
        if let v { box.setAccessibilityElement(true); box.setAccessibilityRole(.staticText); box.setAccessibilityLabel(v.title + ". " + v.line) }
        return box
    }

    /// Copies one of the two. Pressed it says so and the card stays, so that the other can be taken after it.
    private func copyButton(_ side: BadgeNote.Side, _ copies: BadgeNote.Copies) -> NSView {
        let about = side == .original ? L("Copy the original", "Chép bản gốc") : L("Copy the result", "Chép kết quả")
        let done = copies.taken == side
        return inText(BadgePart(icon: BadgePart.symbol(done ? "checkmark" : "doc.on.doc"), title: "", look: done ? .done : .plain, about: done ? L("Copied", "Đã chép") : about, outcome: "used", act: {})) { [weak self] in
            self?.pressed = true; copies.take(side)
        }
    }
    private func inText(_ part: BadgePart, _ act: @escaping () -> Void) -> NSView {
        let v = PartView(part, big: true, small: true)
        v.onClick = act
        v.menuFor = { [weak self] in self?.openMenu() }
        return v
    }

    /// A line of its own with room under it.
    private static func inset(_ view: NSView, left: CGFloat, bottom: CGFloat) -> NSStackView {
        let box = NSStackView(views: [view])
        box.orientation = .vertical; box.alignment = .leading
        box.edgeInsets = NSEdgeInsets(top: 0, left: left, bottom: bottom, right: left)
        view.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -left).isActive = true
        return box
    }

    private static func line() -> NSBox {
        let b = NSBox()
        b.boxType = .custom; b.borderWidth = 0; b.fillColor = TranslatePanel.Palette.cardLine
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    private func lay(_ parts: [BadgePart], _ note: BadgeNote?) {
        self.note = note
        steadyWidth.isActive = false
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let note { lay(note) }
        for line in Set(parts.map(\.line)).sorted() {
            if note != nil { addEdge(to: column) }
            column.addArrangedSubview(buttons(parts.filter { $0.line == line }))
        }
        card.layoutSubtreeIfNeeded()
    }

    private func buttons(_ parts: [BadgePart]) -> NSStackView {
        let row = NSStackView()
        row.orientation = .horizontal; row.spacing = 0; row.alignment = .centerY
        row.heightAnchor.constraint(equalToConstant: note == nil ? Self.height : Self.cardHeight).isActive = true
        for (i, part) in parts.enumerated() {
            if i > 0 {
                let line = Self.line()
                row.addArrangedSubview(line)
                line.widthAnchor.constraint(equalToConstant: 1).isActive = true
                line.heightAnchor.constraint(equalToConstant: 18).isActive = true
            }
            let v = PartView(part, big: note != nil)
            v.onClick = { [weak self] in
                guard let act = part.act else { return }
                if part.stays { self?.pressed = true; act() } else { self?.finish(part.outcome, then: act) }
            }
            v.menuFor = { [weak self] in self?.openMenu() }
            row.addArrangedSubview(v)
            v.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true
        }
        if note != nil {   // side by side, however wide the card is
            let rest = NSView()
            rest.setContentHuggingPriority(.init(1), for: .horizontal)
            row.addArrangedSubview(rest)
        }
        return row
    }

    private static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func fade(to alpha: CGFloat, _ seconds: TimeInterval, then: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = seconds
            c.timingFunction = CAMediaTimingFunction(name: alpha > 0 ? .easeOut : .easeIn)
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { then?() } })
    }

    /// `atLeast`: the time it was given still counts. A pointer that only crosses the badge must not shorten it.
    private func wait(_ seconds: TimeInterval, atLeast: Bool = false) {
        hideTimer?.invalidate()
        guard shownAt != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime, seconds = atLeast ? max(seconds, until - now) : seconds
        until = now + seconds
        hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.leave() }
        }
    }

    private func leave() {
        guard !Self.still else { return finish("timeout") }
        leaving = true
        fade(to: 0, 0.25) { [weak self] in if let self, self.leaving { self.finish("timeout") } }
    }

    private func hover(_ on: Bool) {
        hovering = on
        guard shownAt != nil, !isEditing else { return }
        if on {
            hideTimer?.invalidate()
            if leaving { leaving = false; fade(to: 1, 0.1) }
        } else if !leaving { wait(Self.afterHover, atLeast: true) }
    }

    /// Hidden by a click or a key press elsewhere.
    func hide() { finish("dismissed") }
    /// A click or a key somewhere else.
    func activity() { if note == nil { hide() } }

    private func finish(_ outcome: String, then act: (() -> Void)? = nil) {
        guard let shownAt else { return }
        let ended = onEnd, outcome = pressed && !isEditing && outcome != "replaced" ? "used" : outcome
        pressed = false; note = nil; hovering = false
        editor = nil; editorHeight = nil; kept = nil; panel.typing = false
        self.shownAt = nil
        onEnd = nil; shownText = nil; leaving = false
        hideTimer?.invalidate(); hideTimer = nil
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        panel.orderOut(nil)
        ended?(outcome, UsageClock.ms(since: shownAt))
        act?()
    }

    /// The field as it is drawn, without showing it.
    func picture(editing text: String, hint: String?, _ parts: [BadgePart], asks: String? = nil, hidden: Bool = false) -> NSView {
        note = BadgeNote(what: CopyWhat(name: "", symbol: ""), head: "")
        layEditor(text, asks == nil ? hint : nil, parts, hidden: hidden)
        if let asks { layFoot(asks, TranslatePanel.Palette.warn, parts) }
        card.setFrameSize(NSSize(width: ceil(card.fittingSize.width), height: ceil(card.fittingSize.height)))
        card.layoutSubtreeIfNeeded()
        return card
    }

    /// The badge as it is drawn, without showing it (Tests/Copy/run.sh draws it into a file).
    func picture(_ parts: [BadgePart], note: BadgeNote? = nil) -> NSView {
        lay(parts, note)
        card.setFrameSize(NSSize(width: ceil(card.fittingSize.width), height: ceil(card.fittingSize.height)))
        card.layoutSubtreeIfNeeded()
        return card
    }
}
