import AppKit

// Tests for the fill-in form (Clip/FormRules.swift, FormSheet.swift) and for who steps aside for a popup
// (Tools/PopupRoom.swift). The form is built but never shown; made-up values, a pretend clipboard, no Keychain.
// `run-form-tests --shots DIR` draws the form in every theme instead, to look at.

var failures = 0, checks = 0
Lang.override = .vi
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    if let i = CommandLine.arguments.firstIndex(of: "--shots") { shots(CommandLine.arguments[i + 1]); exit(0) }
    levels(); rules(); looks(); form()
}
print(failures == 0 ? "OK — \(checks) checks passed" : "\(failures)/\(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)

func levels() {
    let panel = NSWindow.Level.statusBar.rawValue, menu = NSWindow.Level.popUpMenu.rawValue, alert = NSWindow.Level.modalPanel.rawValue
    for level in [panel, menu] {
        guard let l = PopupLevels.stepDown(level) else { check(false, "level \(level) steps down"); continue }
        check(l < alert && l > NSWindow.Level.normal.rawValue, "under the alert, still over other apps: \(l)")
    }
    check(PopupLevels.stepDown(NSWindow.Level.floating.rawValue) == nil && PopupLevels.stepDown(0) == nil, "a window already below stays")
    check(PopupLevels.raise(0) == alert, "a file picker that is not modal comes up over the chat")
    check(PopupLevels.raise(alert) == nil && PopupLevels.raise(menu) == nil, "a popup high enough stays")
    check(PanelFront.of(bundle: "com.apple.LocalAuthentication.UIAgent", regular: false) == .prompt, "Touch ID is a prompt")
    check(PanelFront.of(bundle: "com.apple.SecurityAgent", regular: false) == .prompt, "a password prompt too")
    check(PanelFront.of(bundle: "com.example.editor", regular: true) == .app && PanelFront.of(bundle: nil, regular: false) == .helper, "apps and helpers")
}

func rules() {
    let add = FormSpec(kind: .secret), edit = FormSpec(kind: .secret, editing: "GITHUB_TOKEN")
    let open = FormSpec(kind: .open), key = FormSpec(kind: .apiKey)
    check(FormRules.missing(FormDraft(), add) == [.name, .value], "a new secret needs both")
    check(FormRules.missing(FormDraft(), edit).isEmpty, "editing a secret: an empty value keeps the old one")
    check(FormRules.missing(FormDraft(), FormSpec(kind: .open, editing: "A")) == [.value], "a public value can't be emptied")
    check(FormRules.missing(FormDraft(typed: " \n "), key) == [.value], "blank is empty")
    check(FormRules.missingLine([.name, .value], add) == "Còn thiếu: tên và giá trị" && FormRules.missingLine([], add) == nil, "missing line")

    check(FormDraft(typed: "  abc \n").value == "abc", "typed: trimmed")
    check(FormDraft(pasted: "\n  a\n  b \n").value == "  a\n  b ", "pasted: line breaks and spaces inside kept")
    check(FormDraft(typed: "", pasted: "  \n ").value == nil, "a blank clipboard is no value")
    check(FormDraft.kept("\n  a\r\n\n b \n\n").value == "\n  a\r\n\n b \n\n", "from the history: letter for letter, ends too")
    check(FormDraft.kept(" \n ").value == nil, "a blank history item is no value")
    check(FormRules.missing(.kept("x"), FormSpec(kind: .open)) == [.name], "from the history: only the name is missing")

    check(FormRules.wrong(FormDraft(name: "github token", typed: "x"), add).isEmpty, "a name is put in shape")
    check(FormRules.wrong(FormDraft(name: "9X", typed: "x"), add)[.name]?.contains("số") == true, "a bad name says why")
    check(FormRules.wrong(FormDraft(name: "a_b", typed: "x"), add, open: ["A_B"])[.name] != nil, "a name on the public side is taken")
    check(FormRules.wrong(FormDraft(name: "a_b", typed: "x"), open, secrets: ["A_B"])[.name] != nil, "a name on the secret side is taken")
    check(FormRules.wrong(FormDraft(name: "a_b", typed: "x"), add, secrets: ["A_B"]).isEmpty, "the same side is asked about, not refused")
    check(FormRules.wrong(FormDraft(typed: "sk-ant a"), key)[.value] != nil && FormRules.wrong(FormDraft(typed: " sk-ant-a "), key).isEmpty, "a key has no space inside")
    check(FormRules.wrong(FormDraft(pasted: "sk\nant"), key)[.value] != nil, "nor a line break")

    check(FormRules.nameHint("github-token") == "Sẽ lưu là GITHUB_TOKEN" && FormRules.nameHint("GITHUB_TOKEN") == nil, "name hint")
    check(FormRules.nameHint(String(repeating: "A", count: 60)) == "Còn 4 ký tự", "characters left")
    check(FormRules.kindHint(FormDraft(name: "db url"), add) == "theo tên: Kết nối", "kind hint")
    check(FormRules.lines("a\r\nb\nc\n") == 3 && FormRules.lines("a\n") == 1, "lines")
    for l in [Lang.en, .vi] {
        Lang.override = l
        for s in [add, edit, open, key] { check(!s.lead.isEmpty && s.lead.count < 100 && !s.title.isEmpty, "\(l) one short line") }
    }
    Lang.override = .vi
}

/// Words 4.5:1, edges 3:1, in every theme, light and dark.
@MainActor func looks() {
    for theme in [nil, "smoke", "graphite", "dial", "paper", "phosphor"] {
        for dark in [false, true] {
            let l = FormLook(.of(theme: theme), dark: dark), at = "\(theme ?? "plain") \(dark ? "dark" : "light")"
            for (n, c) in [("ink", l.ink), ("quiet", l.quiet), ("bad", l.bad), ("warn", l.warn)] {
                check(FormLook.contrast(c, l.ground) >= 4.5, "\(at) \(n) \(FormLook.contrast(c, l.ground))")
            }
            check(FormLook.contrast(l.quiet, l.field) >= 4.5, "\(at) example text \(FormLook.contrast(l.quiet, l.field))")
            check(FormLook.contrast(l.quiet, FormLook.mix(l.quiet, into: l.ground, 0.12)) >= 4.5, "\(at) save while something is missing \(FormLook.contrast(l.quiet, FormLook.mix(l.quiet, into: l.ground, 0.12)))")
            check(FormLook.contrast(l.onAccent, l.accent) >= 4.5, "\(at) save")
            for (n, c) in [("edge", l.edge), ("focus", l.accent)] { check(FormLook.contrast(c, l.ground) >= 3, "\(at) \(n) \(FormLook.contrast(c, l.ground))") }
        }
    }
}

@MainActor func form() {
    let look = FormLook(.of(theme: nil), dark: false)
    var asked: [FormDraft] = [], answer = FormVerdict.stay
    func make(_ s: FormSpec, _ d: FormDraft = FormDraft()) -> FormSheet { asked = []; return FormSheet(s, d, look) { asked.append($0); return answer } }
    func type(_ f: FormSheet, _ field: NSTextField, _ s: String) {
        field.stringValue = s
        f.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }

    var f = make(FormSpec(kind: .secret))
    check(f.save.dimmed && f.save.toolTip == "Còn thiếu: tên và giá trị", "save says what is missing")
    f.submit()
    check(asked.isEmpty && f.nameRow?.tone == .warn && f.valueRow.tone == .warn, "nothing is saved, both fields are marked")
    type(f, f.nameField, "9 bad")
    check(f.nameRow?.tone == .quiet && f.valueRow.tone == .warn, "typing clears that field's mark only")
    f.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: f.nameField))
    check(f.nameRow?.tone == .bad, "leaving a bad name says so")
    type(f, f.nameField, "deploy key"); type(f, f.hidden, "sample-value"); type(f, f.noteField, " note ")
    f.chips?.chips[4].flip()
    check(!f.save.dimmed && f.save.toolTip == nil, "all there")
    answer = .wrong([.name: "taken", .form: "disk"])
    f.submit()
    check(asked.count == 1 && asked[0].value == "sample-value" && asked[0].cleanNote == "note" && asked[0].kinds == [.privateKey], "what was typed reaches the check")
    check(f.nameRow?.words == "taken" && f.nameField.stringValue == "deploy key" && f.hidden.stringValue == "sample-value" && f.noteField.stringValue == " note ", "an error keeps everything")

    // The clipboard: line breaks survive, though the hidden field can't show them.
    f.clipboard = { "-----BEGIN SAMPLE-----\nabc\n-----END SAMPLE-----\n" }
    f.takeClipboard()
    check(f.hidden.isHidden && f.draft.value == "-----BEGIN SAMPLE-----\nabc\n-----END SAMPLE-----", "a certificate is taken whole")
    f.clipboard = { "one-line" }
    f.takeClipboard()
    check(!f.hidden.isHidden && f.hidden.stringValue == "one-line" && f.draft.value == "one-line", "one line goes into the field")
    f.clipboard = { " " }
    f.takeClipboard()
    check(f.valueRow.tone == .bad && f.draft.value == "one-line", "an empty clipboard is said, the value stays")

    f = make(FormSpec(kind: .secret, editing: "GITHUB_TOKEN"), FormDraft(note: "old", kinds: [.token]))
    answer = .done
    f.submit()
    check(f.nameRow == nil && asked.count == 1 && asked[0].value == nil && asked[0].kinds == [.token], "editing with no value keeps the old one")

    f = make(FormSpec(kind: .open), FormDraft(typed: "line 1\nline 2"))
    check(f.long?.text.string == "line 1\nline 2" && f.chips == nil, "public: the value is shown whole, no kinds")
    f.clipboard = { "a\n\nb\n" }
    f.takeClipboard()
    check(f.long?.text.string == "a\n\nb\n" && f.draft.value == "a\n\nb", "public: the clipboard replaces it")

    // From the clipboard history: the value is there, the name has the keyboard, and saving sends it untouched.
    let item = "\nline 1\r\n\tline 2 \n\n"
    f = make(FormSpec(kind: .open), .kept(item))
    f.focusFirst()
    check((f.firstResponder as? NSView)?.isDescendant(of: f.nameField) == true, "history: the cursor is in the name")
    check(f.save.toolTip == "Còn thiếu: tên", "history: only the name is asked for")
    type(f, f.nameField, "review prompt"); type(f, f.noteField, "n")
    answer = .stay
    f.submit()
    check(asked.count == 1 && asked[0].value == item, "history: saved letter for letter")
    f.clipboard = { "b\n" }
    f.takeClipboard()
    check(f.draft.value == "b", "history: Paste replaces it by the usual rule")

    f = make(FormSpec(kind: .apiKey))
    check(f.nameRow == nil && f.noteRow == nil && f.chips == nil, "API key: one field")

    // Return in a field saves.
    f = make(FormSpec(kind: .apiKey), FormDraft(typed: "sample"))
    answer = .stay
    check(f.control(f.hidden, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))) && asked.count == 1, "Return saves")

    // Tab goes round every control once.
    f = make(FormSpec(kind: .secret))
    var seen: [NSView] = [], v: NSView = f.nameField
    repeat { seen.append(v); v = v.nextKeyView! } while v !== f.nameField && seen.count < 20
    check(seen.count == 7, "Tab: 7 stops, got \(seen.count)")
    check(f.initialFirstResponder === f.nameField && seen[1] === f.hidden && seen[2] === f.paste, "in the order of the form, and kept when it shows")
    check(f.hidden.accessibilityLabel() == "Giá trị" && f.nameField.accessibilityLabel() == "Tên" && f.save.accessibilityLabel() == "Lưu", "VoiceOver names")
    check(f.chips?.chips.allSatisfy { $0.accessibilityRole() == .checkBox && $0.accessibilityLabel()?.isEmpty == false } == true, "kinds are check boxes to VoiceOver")

    let area = NSRect(x: 0, y: 0, width: 1440, height: 870), size = NSSize(width: 440, height: 420)
    check(FormSheet.origin(size, over: NSRect(x: 300, y: 200, width: 900, height: 600), in: area) == NSPoint(x: 530, y: 290), "in the middle of the panel")
    let edge = FormSheet.origin(size, over: NSRect(x: 1300, y: 700, width: 300, height: 300), in: area)
    check(area.contains(NSRect(origin: edge, size: size)), "whole on the screen")
}

/// Every look and state, drawn on a plain ground in one sheet per theme. Sample data only.
@MainActor func shots(_ dir: String) {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let long = "Bạn là người viết tài liệu. Đọc kỹ yêu cầu rồi trả lời ngắn gọn, đúng trọng tâm.\n\n" + String(repeating: "Giữ nguyên tên hàm và đường dẫn file. ", count: 14)
    let states: [(FormSpec, FormDraft, (FormSheet) -> Void)] = [
        (FormSpec(kind: .secret), FormDraft(), { $0.focusFirst() }),
        (FormSpec(kind: .secret), FormDraft(name: "github token", note: L("sample note", "ghi chú mẫu"), kinds: [.token, .apiKey], typed: "sample-value"), { $0.focus(.note) }),
        (FormSpec(kind: .secret), FormDraft(name: "9 token"), { $0.submit(); $0.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: $0.nameField)); $0.focus(.value) }),
        (FormSpec(kind: .secret, editing: "PRODUCTION_PAYMENT_GATEWAY_WEBHOOK_SIGNING_PRIVATE_KEY_2026_EU"), FormDraft(note: "note", kinds: [.privateKey], pasted: "a\nb\nc\nd"), { $0.focus(.value) }),
        (FormSpec(kind: .open), .kept("TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t"), { $0.focusFirst() }),
        (FormSpec(kind: .open, editing: "REVIEW_PROMPT"), FormDraft(note: "prompt", typed: long), { $0.submit() }),
        (FormSpec(kind: .apiKey), FormDraft(), { $0.submit() }),
        (FormSpec(kind: .apiKey), FormDraft(typed: "sk-ant sample"), { $0.submit() }),
    ]
    for lang in [Lang.vi, .en] {
        Lang.override = lang
        for (theme, dark) in [("smoke", true), ("plain", false), ("plain", true), ("paper", false), ("phosphor", true), ("graphite", true), ("dial", true)] where lang == .vi || theme == "smoke" || theme == "plain" {
            let look = FormLook(.of(theme: theme), dark: dark)
            var x: CGFloat = 20, tall: CGFloat = 0, rowY: CGFloat = 20
            var pictures: [(NSImage, NSPoint)] = []
            for (i, (spec, draft, act)) in states.enumerated() {
                if i == 4 { x = 20; rowY += tall + 20; tall = 0 }
                let f = FormSheet(spec, draft, look) { FormRules.wrong($0, spec).isEmpty ? (spec.kind == .open ? .wrong([.form: L("Couldn't write the file.", "Không ghi được file.")]) : .done) : .wrong(FormRules.wrong($0, spec)) }
                act(f)
                f.contentView!.layoutSubtreeIfNeeded()
                let v = f.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
                v.cacheDisplay(in: v.bounds, to: rep)
                let image = NSImage(size: v.bounds.size); image.addRepresentation(rep)
                pictures.append((image, NSPoint(x: x, y: rowY)))
                x += v.bounds.width + 20; tall = max(tall, v.bounds.height)
            }
            let size = NSSize(width: 4 * (FormSheet.width + 20) + 20, height: rowY + tall + 20)
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor(srgbRed: 0.5, green: 0.55, blue: 0.6, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
            for (p, at) in pictures { p.draw(in: NSRect(x: at.x, y: size.height - at.y - p.size.height, width: p.size.width, height: p.size.height)) }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/form-\(theme)-\(dark ? "dark" : "light")-\(lang.rawValue).png"))
        }
    }
}
