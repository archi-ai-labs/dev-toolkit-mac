import AppKit

// The app's fill-in form: a small window in the panel's theme, over whatever window it was opened from. The Vault's
// add/edit and the Claude API key use it. Plain yes/no questions stay system alerts.

/// The form's colours and letters, from the panel's theme.
struct FormLook {
    var ground, field, edge, ink, quiet, accent, onAccent, warn, bad: NSColor
    var glass = false
    var dark: Bool
    var serif = false, mono = false
    var corner: CGFloat, small: CGFloat
    /// For a part that stands back: the colour of the page in front of it.
    var page: NSColor?

    /// `dark`: how the Mac is set; a theme with one look ignores it.
    init(_ layout: PanelLayout, dark macDark: Bool) {
        let look = layout.colours.map { PanelLayout.HabitLook(dark: $0) } ?? layout.habits
        dark = look.light == nil || (macDark && look.dark != nil)
        let c = (dark ? look.dark : look.light) ?? look.light!
        glass = layout.clear
        ground = glass ? SmokedGlass.tint : Self.colour(c.surface)
        ink = Self.colour(c.ink); quiet = Self.colour(c.quiet)
        field = Self.mix(ink, into: ground, dark ? 0.06 : 0.03)
        // Strong enough to see where a field is (3:1), still lighter than its text.
        edge = Self.mix(quiet, into: ground, dark ? 0.62 : 0.68)
        accent = Self.colour(c.accent); onAccent = Self.colour(c.onAccent)
        warn = Self.colour(c.warn); bad = Self.colour(c.bad)
        serif = look.font.contains("Iowan"); mono = look.font.contains("mono")
        corner = glass ? 22 : CGFloat(look.radii[2]); small = CGFloat(look.radii[0])
    }

    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        if mono { return .monospacedSystemFont(ofSize: size, weight: weight) }
        if serif, let f = NSFont(name: weight.rawValue >= NSFont.Weight.medium.rawValue ? "IowanOldStyle-Bold" : "IowanOldStyle-Roman", size: size + 1) { return f }
        return .systemFont(ofSize: size, weight: weight)
    }

    static func colour(_ hex: String) -> NSColor {
        let n = UInt32(hex.dropFirst().prefix(6), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }
    static func mix(_ a: NSColor, into b: NSColor, _ part: CGFloat) -> NSColor {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x * part + y * (1 - part) }
        return NSColor(srgbRed: m(a.redComponent, b.redComponent), green: m(a.greenComponent, b.greenComponent), blue: m(a.blueComponent, b.blueComponent), alpha: 1)
    }
    /// WCAG contrast of two solid colours.
    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        func light(_ c: NSColor) -> CGFloat {
            func f(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.redComponent) + 0.7152 * f(c.greenComponent) + 0.0722 * f(c.blueComponent)
        }
        let x = light(a), y = light(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// What saving answered.
enum FormVerdict {
    case done
    /// Said something in its own dialog, or was told no: the form stays as it is.
    case stay
    /// Shown beside the field; `.form` shows above the buttons.
    case wrong([FormField: String])
}

@MainActor
final class FormSheet: NSWindow, PopupWindow, NSTextFieldDelegate, NSTextViewDelegate {
    static let width: CGFloat = 440, margin: CGFloat = 22

    /// The panel's theme, set at launch.
    static var theme: () -> String? = { nil }

    /// Shows the form over the window in use and waits. nil when it was cancelled.
    /// `check` runs on Save, with every required field filled; the form stays open, with all that was typed, until it says done.
    static func ask(_ spec: FormSpec, _ draft: FormDraft = FormDraft(), look: FormLook? = nil,
                    check: @escaping (FormDraft) -> FormVerdict) -> FormDraft? {
        let from = NSApp.keyWindow
        NSApp.activate(ignoringOtherApps: true)
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let form = FormSheet(spec, draft, look ?? FormLook(.of(theme: theme()), dark: dark), check: check)
        let under = from.flatMap { $0.isVisible ? $0 : nil }
        let screen = under?.screen ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        form.setFrameOrigin(origin(form.frame.size, over: under?.frame ?? area, in: area))
        form.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0
        form.makeKeyAndOrderFront(nil)
        if form.alphaValue < 1 {
            NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; form.animator().alphaValue = 1 }
        }
        form.focusFirst()
        let answer = NSApp.runModal(for: form)
        form.orderOut(nil)
        return answer == .OK ? form.draft : nil
    }

    /// In the middle of the window it was opened from, whole on the screen.
    nonisolated static func origin(_ size: NSSize, over: NSRect, in area: NSRect) -> NSPoint {
        let x = min(max(over.midX - size.width / 2, area.minX + 8), max(area.minX + 8, area.maxX - size.width - 8))
        let y = min(max(over.midY - size.height / 2, area.minY + 8), max(area.minY + 8, area.maxY - size.height - 8))
        return NSPoint(x: x.rounded(), y: y.rounded())
    }

    private(set) var draft: FormDraft
    private let spec: FormSpec, look: FormLook, check: (FormDraft) -> FormVerdict
    private(set) var nameRow: FormRow?, valueRow: FormRow!, noteRow: FormRow?
    let nameField = NSTextField(), hidden = NSSecureTextField(), noteField = NSTextField()
    private(set) var long: LongValueBox?
    private var pill: NSView?
    private let pillText = NSTextField(labelWithString: "")
    private(set) var chips: FormChips?
    private let kindHint = NSTextField(labelWithString: "")
    private let problem = FormHint()
    private(set) var save: FormButton!, cancel: FormButton!, paste: FormButton!
    private let stack = NSStackView()
    private var focusWatch: NSKeyValueObservation?
    private var busy = false
    /// The clipboard, replaced in tests.
    var clipboard: () -> String = { NSPasteboard.general.string(forType: .string) ?? "" }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(_ spec: FormSpec, _ draft: FormDraft, _ look: FormLook, check: @escaping (FormDraft) -> FormVerdict) {
        self.spec = spec; self.draft = draft; self.look = look; self.check = check
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .modalPanel
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        animationBehavior = .none
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        title = spec.title
        setAccessibilitySubrole(.dialog)
        build()
        show(draft)
        focusWatch = observe(\.firstResponder) { [weak self] _, _ in MainActor.assumeIsolated { self?.drawFocus() } }
    }

    // MARK: Parts

    private func build() {
        let ground = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 300))
        let back: NSView
        if look.glass { back = SmokedGlass(ground.bounds, radius: look.corner) } else {
            back = NSView(frame: ground.bounds)
            back.wantsLayer = true
            back.layer?.backgroundColor = look.ground.cgColor
            back.layer?.cornerRadius = look.corner
            back.layer?.borderWidth = 1
            back.layer?.borderColor = FormLook.mix(look.quiet, into: look.ground, 0.3).cgColor
        }
        back.autoresizingMask = [.width, .height]
        ground.addSubview(back)
        contentView = ground

        let head = NSTextField(wrappingLabelWithString: spec.title)
        head.font = look.font(17, .semibold); head.textColor = look.ink
        head.maximumNumberOfLines = 3;   // the longest name, whole in every theme's letters
        head.lineBreakMode = .byCharWrapping
        let lead = NSTextField(wrappingLabelWithString: spec.lead)
        lead.font = look.font(12); lead.textColor = look.quiet
        for t in [head, lead] { t.isSelectable = false; t.preferredMaxLayoutWidth = Self.width - Self.margin * 2 }

        paste = FormButton(L("Paste", "Dán"), .link, look, icon: "doc.on.clipboard") { [weak self] in self?.takeClipboard() }
        paste.toolTip = L("Take the value from the clipboard, line breaks kept", "Lấy giá trị từ clipboard, giữ nguyên xuống dòng")
        paste.setAccessibilityLabel(L("Paste the value from the clipboard", "Dán giá trị từ clipboard"))

        var rows: [NSView] = [head, lead]
        if spec.asksName {
            dress(nameField, spec.nameExample, L("Name", "Tên"), required: true, code: true)
            let r = FormRow(L("Name", "Tên"), required: true, FormBox(nameField, look), look)
            nameRow = r; rows.append(r)
        }
        let box: FormBox
        if spec.longValue {
            let b = LongValueBox(look: look, label: spec.valueLabel, example: spec.valueExample)
            b.text.delegate = self
            b.text.setAccessibilityRequired(true)
            long = b
            box = FormBox(b, look, inset: 1)
        } else {
            dress(hidden, spec.valueExample, spec.valueLabel, required: spec.valueRequired, code: false)
            box = FormBox(hidden, look)
            let p = makePill()
            p.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(p)
            NSLayoutConstraint.activate([p.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10), p.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -4),
                                         p.centerYAnchor.constraint(equalTo: box.centerYAnchor)])
            pill = p
        }
        valueRow = FormRow(spec.valueLabel, required: spec.valueRequired, box, look, trailing: paste)
        rows.append(valueRow)
        if spec.asksKinds {
            let c = FormChips(look) { [weak self] in self?.draft.kinds = $0; self?.refresh() }
            chips = c
            kindHint.font = look.font(11.5); kindHint.textColor = look.quiet
            let r = FormRow(L("Kind", "Loại"), required: false, c, look, trailing: kindHint, hint: false)
            rows.append(r)
        }
        if spec.asksNote {
            dress(noteField, spec.noteExample, L("Note, optional", "Ghi chú, không bắt buộc"), required: false, code: false)
            let r = FormRow(L("Note", "Ghi chú"), required: false, FormBox(noteField, look), look, hint: false)
            noteRow = r; rows.append(r)
        }
        problem.set(nil, .bad, look)
        rows.append(problem)

        save = FormButton(L("Save", "Lưu"), .primary, look) { [weak self] in self?.submit() }
        save.keyEquivalent = "\r"
        cancel = FormButton(L("Cancel", "Huỷ"), .plain, look) { [weak self] in self?.end(.cancel) }
        cancel.keyEquivalent = "\u{1b}"
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [gap, cancel, save])
        foot.spacing = 8
        rows.append(foot)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        rows.forEach(stack.addArrangedSubview)
        stack.setCustomSpacing(4, after: head)
        stack.setCustomSpacing(18, after: lead)
        if let last = rows.dropLast(2).last { stack.setCustomSpacing(18, after: last) }
        if let chips { stack.setCustomSpacing(16, after: chips.superview ?? chips) }
        stack.setCustomSpacing(14, after: problem)
        stack.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: Self.margin),
            stack.widthAnchor.constraint(equalToConstant: Self.width - Self.margin * 2),
            stack.topAnchor.constraint(equalTo: ground.topAnchor, constant: 20),
        ])
        for r in rows { r.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }

        // Tab goes down the form and round again, whatever the Mac's keyboard navigation setting is.
        autorecalculatesKeyViewLoop = false
        let loop: [NSView] = [spec.asksName ? nameField : nil, long?.text ?? hidden, paste, chips, spec.asksNote ? noteField : nil, cancel, save].compactMap { $0 }
        for (a, b) in zip(loop, loop.dropFirst() + [loop[0]]) { a.nextKeyView = b }
        initialFirstResponder = loop[0]   // without one, macOS makes its own Tab order when the window first shows
    }

    private func dress(_ f: NSTextField, _ example: String, _ label: String, required: Bool, code: Bool) {
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = code ? .monospacedSystemFont(ofSize: 13, weight: .regular) : look.font(13)
        f.textColor = look.ink
        f.placeholderAttributedString = NSAttributedString(string: example, attributes: [.font: f.font!, .foregroundColor: look.quiet])
        f.cell?.isScrollable = true; f.cell?.wraps = false; f.cell?.usesSingleLineMode = true
        f.isAutomaticTextCompletionEnabled = false
        f.delegate = self
        f.setAccessibilityLabel(label)
        f.setAccessibilityRequired(required)
    }

    /// Stands in for the hidden field when the value has line breaks, which that field can't hold.
    private func makePill() -> NSView {
        pillText.font = look.font(13); pillText.textColor = look.ink
        let icon = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = look.quiet
        icon.setAccessibilityElement(false)
        let clear = FormButton("", .link, look, icon: "xmark") { [weak self] in
            guard let self else { return }
            self.draft.pasted = nil; self.draft.typed = ""
            self.show(self.draft); self.focus(.value)
        }
        clear.toolTip = L("Remove the pasted value", "Bỏ giá trị đã dán")
        clear.setAccessibilityLabel(clear.toolTip)
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [icon, pillText, gap, clear])
        row.spacing = 6
        return row
    }

    // MARK: State

    private func show(_ d: FormDraft) {
        nameField.stringValue = d.name
        noteField.stringValue = d.note
        let many = d.pasted.map { FormRules.lines($0) > 1 } ?? false
        if let long { long.text.string = d.pasted ?? d.typed } else {
            hidden.stringValue = many ? "" : d.pasted ?? d.typed
            hidden.isHidden = many
            pill?.isHidden = !many
            if many, let p = d.pasted { pillText.stringValue = FormRules.pastedLine(p) }
        }
        chips?.picked = d.kinds
        refresh()
    }

    /// Hints and the save button for what is in the form now.
    private func refresh() {
        let missing = FormRules.missing(draft, spec)
        save.dimmed = !missing.isEmpty
        save.toolTip = FormRules.missingLine(missing, spec) ?? (spec.longValue ? L("⌘Return saves", "⌘Return để lưu") : nil)
        save.setAccessibilityHelp(save.toolTip)
        kindHint.stringValue = FormRules.kindHint(draft, spec)
        if let r = nameRow, r.tone != .bad, r.tone != .warn { r.say(FormRules.nameHint(draft.name), .quiet) }
        fit()
    }

    /// As tall as what is in it; the top edge stays where it is.
    private func fit() {
        guard let ground = contentView else { return }
        ground.layoutSubtreeIfNeeded()
        let h = (stack.fittingSize.height + 40).rounded(.up)
        guard abs(h - frame.height) > 0.5 else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - h, width: Self.width, height: h), display: true)
        invalidateShadow()
    }

    private func row(_ f: FormField) -> FormRow? { f == .name ? nameRow : f == .value ? valueRow : nil }

    func focus(_ f: FormField) {
        let pillUp = pill?.isHidden == false
        makeFirstResponder(f == .name ? nameField : f == .note ? noteField : long?.text ?? (pillUp ? paste : hidden))
    }
    func focusFirst() { focus(spec.asksName ? .name : .value) }

    private func drawFocus() {
        let at = firstResponder as? NSView
        for r in [nameRow, valueRow, noteRow] { r?.box?.focused = at.map { v in r?.box.map(v.isDescendant(of:)) ?? false } ?? false }
    }

    private func mark(_ problems: [FormField: String], _ tone: FormHint.Tone) {
        for (f, text) in problems {
            if let r = row(f) { r.say(text, tone) } else { problem.set(text, tone, look) }
        }
        fit()
        guard let first = [FormField.name, .value, .form].first(where: { problems[$0] != nil }) else { return }
        if first != .form { focus(first) }
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: (tone == .bad ? L("Error: ", "Lỗi: ") : "") + problems[first]!, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func clear(_ f: FormField) {
        row(f)?.say(nil, .quiet)
        problem.set(nil, .bad, look)
    }

    // MARK: Actions

    func submit() {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let missing = FormRules.missing(draft, spec)
        guard missing.isEmpty else {
            return mark(Dictionary(uniqueKeysWithValues: missing.map { ($0, FormRules.missingHint($0, spec)) }), .warn)
        }
        problem.set(nil, .bad, look)
        switch check(draft) {
        case .done: end(.OK)
        case .stay: break
        case .wrong(let w): mark(w, .bad)
        }
    }

    private func end(_ r: NSApplication.ModalResponse) {
        guard NSApp.modalWindow === self else { return }
        NSApp.stopModal(withCode: r)
    }

    /// The whole value from the clipboard, in place of what was there.
    func takeClipboard() {
        let text = clipboard()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return mark([.value: FormRules.clipboardHint], .bad) }
        clear(.value)
        draft.pasted = text; draft.typed = ""; draft.whole = false
        if let t = long?.text {
            t.insertText(text, replacementRange: NSRange(location: 0, length: (t.string as NSString).length))   // ⌘Z brings the old text back
            draft.pasted = text
            refresh()
        } else { show(draft) }
        focus(.value)
    }

    /// ⌘V in the hidden field drops line breaks; a value that has them is taken whole instead.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
        if mods == .command, e.charactersIgnoringModifiers?.lowercased() == "v", long == nil,
           let editor = firstResponder as? NSTextView, editor.isDescendant(of: hidden), FormRules.lines(clipboard()) > 1 {
            takeClipboard()
            return true
        }
        if mods == .command, e.keyCode == 36 { submit(); return true }   // ⌘Return, for the box where Return starts a line
        return super.performKeyEquivalent(with: e)
    }

    // MARK: Typing

    func controlTextDidChange(_ n: Notification) {
        guard let f = n.object as? NSTextField else { return }
        if f === nameField { draft.name = f.stringValue; clear(.name) }
        else if f === noteField { draft.note = f.stringValue }
        else { draft.typed = f.stringValue; draft.pasted = nil; clear(.value) }
        refresh()
    }
    func controlTextDidEndEditing(_ n: Notification) {
        // Leaving the name: say what is wrong with it now, not at the end.
        guard n.object as? NSTextField === nameField, let p = FormRules.wrong(draft, spec)[.name] else { return }
        nameRow?.say(p, .bad)
        fit()
    }
    /// Return saves and Esc leaves, as in any dialog. An input method that is composing a word takes its Return first.
    func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): submit(); return true
        case #selector(NSResponder.cancelOperation(_:)): end(.cancel); return true
        default: return false
        }
    }
    func textDidChange(_ n: Notification) {
        guard let t = long?.text else { return }
        draft.typed = t.string; draft.pasted = nil
        clear(.value)
        refresh()
    }
    func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertTab(_:)): selectNextKeyView(nil); return true
        case #selector(NSResponder.insertBacktab(_:)): selectPreviousKeyView(nil); return true
        case #selector(NSResponder.cancelOperation(_:)): end(.cancel); return true
        default: return false
        }
    }
    override func cancelOperation(_ sender: Any?) { end(.cancel) }
}

// MARK: - Parts of the form

/// The line under a field: a hint, or what to fix. Its icon tells the two apart without colour.
final class FormHint: NSStackView {
    enum Tone { case quiet, warn, bad }
    private let icon = NSImageView(), text = NSTextField(wrappingLabelWithString: "")
    private(set) var tone = Tone.quiet
    var words: String { text.stringValue }

    init() {
        super.init(frame: .zero)
        spacing = 4
        alignment = .firstBaseline
        text.isSelectable = false
        text.preferredMaxLayoutWidth = FormSheet.width - FormSheet.margin * 2 - 18
        addArrangedSubview(icon); addArrangedSubview(text)
        icon.setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }

    func set(_ words: String?, _ tone: Tone, _ look: FormLook) {
        self.tone = words == nil ? .quiet : tone
        isHidden = words == nil
        text.stringValue = words ?? ""
        text.font = look.font(11.5)
        text.textColor = tone == .bad ? look.bad : tone == .warn ? look.warn : look.quiet
        icon.isHidden = tone == .quiet
        icon.image = NSImage(systemSymbolName: tone == .bad ? "exclamationmark.triangle.fill" : "exclamationmark.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10.5, weight: .medium))
        icon.contentTintColor = text.textColor
        setAccessibilityElement(false)
    }
}

/// Label above, control, hint below. The hint's line is always there, so an error moves nothing.
final class FormRow: NSStackView {
    private(set) var box: FormBox?
    private let hint = FormHint(), look: FormLook
    private let control: NSView
    var tone: FormHint.Tone { hint.tone }
    var words: String { hint.words }

    init(_ label: String, required: Bool, _ control: NSView, _ look: FormLook, trailing: NSView? = nil, hint hinted: Bool = true) {
        self.look = look; self.control = control
        super.init(frame: .zero)
        box = control as? FormBox
        orientation = .vertical
        alignment = .leading
        spacing = 4
        let name = NSTextField(labelWithString: label + (required ? " *" : ""))
        name.font = look.font(12, .medium); name.textColor = look.ink
        name.setAccessibilityElement(false)   // the field says it
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let top = NSStackView(views: [name, gap] + (trailing.map { [$0] } ?? []))
        top.spacing = 6
        addArrangedSubview(top); addArrangedSubview(control)
        for v in [top, control] { v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
        if hinted {
            let slot = NSView()
            hint.translatesAutoresizingMaskIntoConstraints = false
            slot.addSubview(hint)
            NSLayoutConstraint.activate([hint.leadingAnchor.constraint(equalTo: slot.leadingAnchor), hint.topAnchor.constraint(equalTo: slot.topAnchor),
                                         slot.heightAnchor.constraint(greaterThanOrEqualTo: hint.heightAnchor), slot.heightAnchor.constraint(greaterThanOrEqualToConstant: 16),
                                         slot.heightAnchor.constraint(equalToConstant: 16).lowered])
            addArrangedSubview(slot)
            slot.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
        hint.set(nil, .quiet, look)
    }
    required init?(coder: NSCoder) { nil }

    func say(_ words: String?, _ tone: FormHint.Tone) {
        hint.set(words, tone, look)
        box?.tone = hint.tone
        let said = words.map { (tone == .bad ? L("Error: ", "Lỗi: ") : "") + $0 }
        (box?.inner as? LongValueBox)?.text.setAccessibilityHelp(said)
        (box?.inner as? NSTextField)?.setAccessibilityHelp(said)
    }
}

private extension NSLayoutConstraint {
    var lowered: NSLayoutConstraint { priority = .defaultLow; return self }
}

/// The frame of a field: its edge, thicker and in the accent colour while it has the keyboard, red or amber when it needs something.
final class FormBox: NSView {
    let inner: NSView
    private let look: FormLook
    var focused = false { didSet { if focused != oldValue { draw() } } }
    var tone = FormHint.Tone.quiet { didSet { draw() } }

    init(_ inner: NSView, _ look: FormLook, inset: CGFloat = 10) {
        self.inner = inner; self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = look.small
        layer?.backgroundColor = look.field.cgColor
        inner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(inner)
        NSLayoutConstraint.activate([inner.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset), inner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
                                     inner.centerYAnchor.constraint(equalTo: centerYAnchor)])
        if inner is LongValueBox { heightAnchor.constraint(equalToConstant: LongValueBox.height).isActive = true; inner.heightAnchor.constraint(equalTo: heightAnchor, constant: -2).isActive = true }
        else { heightAnchor.constraint(equalToConstant: 34).isActive = true }
        draw()
    }
    required init?(coder: NSCoder) { nil }

    private func draw() {
        let edge = tone == .bad ? look.bad : tone == .warn ? look.warn : focused ? look.accent : look.edge
        layer?.borderColor = edge.cgColor
        layer?.borderWidth = focused ? 2 : 1
    }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder((inner as? LongValueBox)?.text ?? inner) }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// A button in the form's colours. Reached with Tab whatever the Mac's keyboard navigation setting is.
final class FormButton: NSButton {
    enum Style { case primary, plain, link }
    private let style: Style, look: FormLook, run: () -> Void
    /// Something is still missing. It can be pressed, and then shows what.
    var dimmed = false { didSet { if dimmed != oldValue { needsDisplay = true } } }
    private var hovering = false { didSet { needsDisplay = true } }

    init(_ title: String, _ style: Style, _ look: FormLook, icon: String? = nil, run: @escaping () -> Void) {
        self.style = style; self.look = look; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        focusRingType = .none
        font = look.font(style == .link ? 12 : 13, style == .primary ? .semibold : .medium)
        if let icon {
            image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        target = self
        action = #selector(pressed)
        setAccessibilityLabel(title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    @objc private func pressed() { run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    /// Return on a button that has the keyboard presses that button, not Save.
    override func keyDown(with e: NSEvent) {
        if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    private var label: NSAttributedString {
        let c = style == .primary ? (dimmed ? look.quiet : look.onAccent) : look.ink
        return NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: c])
    }
    override var intrinsicContentSize: NSSize {
        let t = label.size(), i = image?.size.width ?? 0
        switch style {
        case .link: return NSSize(width: (t.width + i + (title.isEmpty ? 0 : 5) + 12).rounded(.up), height: 24)
        case .plain, .primary: return NSSize(width: max(76, t.width + 32).rounded(.up), height: 32)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, bounds.height / 2)
        func shape(_ inset: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: max(0, r - inset), yRadius: max(0, r - inset)) }
        let press = isHighlighted ? 0.16 : hovering ? 0.08 : 0
        switch style {
        case .primary:
            (dimmed ? FormLook.mix(look.quiet, into: look.ground, 0.12) : FormLook.mix(look.ground, into: look.accent, press)).setFill()
            shape(0).fill()
        case .plain, .link:
            if press > 0 { look.ink.withAlphaComponent(press).setFill(); shape(0).fill() }
            if style == .plain { look.edge.setStroke(); let p = shape(0.5); p.lineWidth = 1; p.stroke() }
        }
        let t = label, size = t.size(), i = image?.size ?? .zero
        let gap: CGFloat = image == nil || title.isEmpty ? 0 : 5
        var x = ((bounds.width - size.width - i.width - gap) / 2).rounded()
        if let image {
            let tinted = NSImage(size: i, flipped: false) { [look] rect in
                image.draw(in: rect); look.ink.set(); rect.fill(using: .sourceAtop); return true
            }
            tinted.draw(in: NSRect(x: x, y: ((bounds.height - i.height) / 2).rounded(), width: i.width, height: i.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += i.width + gap
        }
        t.draw(at: NSPoint(x: x, y: ((bounds.height - size.height) / 2).rounded()))
        if window?.firstResponder === self {
            (style == .primary && !dimmed ? look.onAccent : look.accent).setStroke()
            let p = shape(style == .primary ? 3 : 1); p.lineWidth = 2; p.stroke()
        }
    }
}

/// The kinds, several allowed. One Tab stop: the arrows move between them, Space picks.
final class FormChips: NSView {
    private(set) var chips: [Chip] = []
    private let look: FormLook, changed: (Set<VaultKind>) -> Void
    private var at = 0
    private static let height: CGFloat = 28, gap: CGFloat = 6
    var picked: Set<VaultKind> {
        get { Set(zip(VaultKind.allCases, chips).filter { $0.1.on }.map(\.0)) }
        set { for (k, c) in zip(VaultKind.allCases, chips) { c.on = newValue.contains(k) }; needsLayout = true; invalidateIntrinsicContentSize() }
    }

    init(_ look: FormLook, changed: @escaping (Set<VaultKind>) -> Void) {
        self.look = look; self.changed = changed
        super.init(frame: .zero)
        chips = VaultKind.allCases.enumerated().map { i, k in
            Chip(k, look) { [weak self] in
                guard let self else { return }
                self.at = i
                self.invalidateIntrinsicContentSize(); self.needsLayout = true
                self.changed(self.picked)
            }
        }
        chips.forEach(addSubview)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("Kind, several allowed", "Loại, chọn được nhiều"))
        setAccessibilityChildren(chips)
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func becomeFirstResponder() -> Bool { focus(true); return true }
    override func resignFirstResponder() -> Bool { focus(false); return true }
    private func focus(_ on: Bool) { for (i, c) in chips.enumerated() { c.focused = on && i == at } }
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 123, 126: at = max(0, at - 1); focus(true)
        case 124, 125: at = min(chips.count - 1, at + 1); focus(true)
        case 49: chips[at].flip()
        case 36, 76: (window as? FormSheet)?.submit()
        case 48: e.modifierFlags.contains(.shift) ? window?.selectPreviousKeyView(nil) : window?.selectNextKeyView(nil)
        default: super.keyDown(with: e)
        }
    }

    /// Rows of chips in this width.
    private func place(_ width: CGFloat) -> [NSRect] {
        var x: CGFloat = 0, y: CGFloat = 0
        return chips.map { c in
            let w = c.width
            if x > 0, x + w > width { x = 0; y += Self.height + Self.gap }
            defer { x += w + Self.gap }
            return NSRect(x: x, y: y, width: w, height: Self.height)
        }
    }
    override var intrinsicContentSize: NSSize {
        let w = FormSheet.width - FormSheet.margin * 2
        return NSSize(width: w, height: place(w).last?.maxY ?? Self.height)
    }
    override func layout() {
        super.layout()
        for (c, r) in zip(chips, place(bounds.width)) { c.frame = r }
    }

    final class Chip: NSView {
        let kind: VaultKind
        private let look: FormLook, changed: () -> Void
        var on = false { didSet { needsDisplay = true } }
        var focused = false { didSet { needsDisplay = true } }

        init(_ kind: VaultKind, _ look: FormLook, changed: @escaping () -> Void) {
            self.kind = kind; self.look = look; self.changed = changed
            super.init(frame: .zero)
            toolTip = kind.menuTitle
            setAccessibilityElement(true)
            setAccessibilityRole(.checkBox)
            setAccessibilityLabel(kind.menuTitle)
        }
        required init?(coder: NSCoder) { nil }

        /// Room for the tick is always kept, so a chip does not move the others when picked.
        var width: CGFloat { (words.size().width + 32).rounded(.up) }
        private var words: NSAttributedString {
            NSAttributedString(string: kind.label, attributes: [.font: look.font(12, .medium), .foregroundColor: look.ink])
        }
        func flip() { on.toggle(); changed(); NSAccessibility.post(element: self, notification: .valueChanged) }
        override func accessibilityValue() -> Any? { on ? 1 : 0 }
        override func accessibilityPerformPress() -> Bool { flip(); return true }
        override func mouseDown(with event: NSEvent) { flip() }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func draw(_ dirtyRect: NSRect) {
            let r = min(look.small == 0 ? 0 : bounds.height / 2, bounds.height / 2)
            let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
            if on { FormLook.mix(look.ink, into: look.ground, 0.16).setFill(); p.fill() }
            (focused ? look.accent : on ? look.ink : look.edge).setStroke()
            p.lineWidth = focused ? 2 : 1
            p.stroke()
            let t = words, s = t.size()
            let tick: CGFloat = on ? 14 : 0
            var x = ((bounds.width - s.width - tick) / 2).rounded()
            if on {
                let c = NSBezierPath()
                c.move(to: NSPoint(x: x, y: bounds.midY)); c.line(to: NSPoint(x: x + 3, y: bounds.midY - 3)); c.line(to: NSPoint(x: x + 9, y: bounds.midY + 4))
                c.lineWidth = 1.6; c.lineCapStyle = .round; c.lineJoinStyle = .round
                look.ink.setStroke(); c.stroke()
                x += tick
            }
            t.draw(at: NSPoint(x: x, y: ((bounds.height - s.height) / 2).rounded()))
        }
    }
}

/// The value box for public items: plain text of any length, wrapped, scrolling inside a fixed height.
/// Return starts a new line; Tab and Shift-Tab move between the fields, as in the one-line ones.
final class LongValueBox: NSScrollView {
    static let height: CGFloat = 150
    let text = ExampleTextView()

    init(look: FormLook, label: String, example: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: FormSheet.width - FormSheet.margin * 2 - 2, height: Self.height - 2))
        borderType = .noBorder
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        text.frame = NSRect(origin: .zero, size: contentSize)
        text.minSize = NSSize(width: 0, height: contentSize.height)
        text.autoresizingMask = .width
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 5, height: 8)
        text.drawsBackground = false
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.textColor = look.ink
        text.insertionPointColor = look.ink
        text.isRichText = false
        text.allowsUndo = true
        // A key or a prompt is kept letter for letter.
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isContinuousSpellCheckingEnabled = false
        text.setAccessibilityLabel(label)
        text.setAccessibilityPlaceholderValue(example)
        text.example = NSAttributedString(string: example, attributes: [.font: text.font!, .foregroundColor: look.quiet])
        documentView = text
    }
    required init?(coder: NSCoder) { nil }
}

/// A text view with an example while it is empty.
final class ExampleTextView: NSTextView {
    var example = NSAttributedString()
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }
        example.draw(at: NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 5), y: textContainerInset.height))
    }
    override func didChangeText() { super.didChangeText(); needsDisplay = true }
}
