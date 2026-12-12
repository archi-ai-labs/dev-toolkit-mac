import AppKit
import AVFoundation
import Carbon.HIToolbox

/// Floating result window near the mouse. Esc closes, ↩ or ⌘C copies the main result, 1–9 copy a decoded row.
final class TranslatePanelWindow: NSPanel {
    var onEscape: (() -> Void)?
    var onCopy: (() -> Void)?
    var onDigit: ((Int) -> Void)?
    var onLetter: ((Character) -> Bool)?   // true when the panel used the key (O, N open explorer links)
    var hasTextSelection: () -> Bool = { false }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            let command = event.modifierFlags.contains(.command)
            switch Int(event.keyCode) {
            case kVK_Escape:
                onEscape?(); return
            case kVK_Return, kVK_ANSI_KeypadEnter:
                onCopy?(); return
            case kVK_ANSI_C where command && !hasTextSelection():
                onCopy?(); return
            default:
                if !command, let ch = event.charactersIgnoringModifiers, let n = Int(ch), (1...9).contains(n) {
                    onDigit?(n); return
                }
                if !command, let c = event.charactersIgnoringModifiers?.lowercased().first, onLetter?(c) == true { return }
            }
        }
        super.sendEvent(event)
    }
}

/// Solid panel background that follows light and dark mode (a see-through panel let the page behind show through).
final class SolidPanelView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = TranslatePanel.Palette.body.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
    }
}

/// Coloured band at the top: teal when translating, indigo when decoding. It says what the panel is doing
/// before anything is read, and holds the panel-wide tools (engine switch, open in Dev Tools, pin, close).
/// The band is the drag handle: the window is borderless, so there is no title bar to grab.
final class PanelHeaderView: NSView {
    var colors: (NSColor, NSColor) = (.black, .black) { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: colors.0, ending: colors.1)?.draw(in: bounds, angle: 0)
    }

    /// Buttons and the engine switch keep their clicks. The title and the empty band move the window.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is NSButton || current is NSSegmentedControl { return hit }
            view = current.superview
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

/// A section of the panel: a card on the grey body. The main result's card gets a coloured border.
final class PanelCardView: NSView {
    var accent: NSColor?
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = TranslatePanel.Palette.card.cgColor
        layer?.cornerRadius = 10
        layer?.borderWidth = accent == nil ? 1 : 1.5
        layer?.borderColor = (accent ?? TranslatePanel.Palette.cardLine).cgColor
    }
}

/// One decoded line: label, value, copy icon. Click (or its number key) copies the value and shows a tick.
final class PanelRowView: NSView {
    let value: String
    var onCopy: ((String) -> Void)?
    private let icon = NSImageView()
    private var hover = false { didSet { needsDisplay = true; refreshIcon() } }
    private var justCopied = false
    private var tracking: NSTrackingArea?

    init(index: Int, label: String, value: String, width: CGFloat) {
        self.value = value
        super.init(frame: .zero)
        wantsLayer = true
        let key = TranslatePanel.label(label, size: 12, color: TranslatePanel.Palette.quiet)
        key.lineBreakMode = .byTruncatingTail
        key.toolTip = index <= 9 ? L("\(label) · press \(index) to copy", "\(label) · phím \(index) để chép") : label
        let val = TranslatePanel.wrapping(value, size: 13, mono: true, width: width - 112 - 16 - 46)
        val.isSelectable = false   // the whole row is the copy target: a click must not start a text selection
        icon.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        icon.contentTintColor = TranslatePanel.Palette.quiet
        icon.symbolConfiguration = .init(pointSize: 12, weight: .regular)
        icon.isHidden = true   // shown on hover: the row itself says it can be copied
        for v in [key, val, icon] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            key.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            key.widthAnchor.constraint(equalToConstant: 112),
            key.firstBaselineAnchor.constraint(equalTo: val.firstBaselineAnchor),
            val.leadingAnchor.constraint(equalTo: key.trailingAnchor, constant: 8),
            val.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            val.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            icon.leadingAnchor.constraint(greaterThanOrEqualTo: val.trailingAnchor, constant: 8),
            icon.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L("Copy \(label): \(value)", "Chép \(label): \(value)"))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); tracking = t
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 7
        layer?.backgroundColor = hover ? TranslatePanel.Palette.hover.cgColor : NSColor.clear.cgColor
    }
    override func mouseUp(with event: NSEvent) { copyNow() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    private func refreshIcon() { icon.isHidden = !(hover || justCopied) }
    override func accessibilityPerformPress() -> Bool { copyNow(); return true }

    /// Copies and shows a green tick for 1.2 s (copy-confirm), right where the user looked.
    func copyNow() {
        onCopy?(value)
        justCopied = true; refreshIcon()
        icon.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: L("Copied", "Đã chép"))
        icon.contentTintColor = TranslatePanel.Palette.ok
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            self.justCopied = false; self.refreshIcon()
            self.icon.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            self.icon.contentTintColor = TranslatePanel.Palette.quiet
        }
    }
}

/// Result window of ⌃⇧T T (option A of design-review/2026-12-09-translate-panel.html).
/// Translating: header band (engine switch, pin, close) and cards for the source, the translation (main, with Copy),
/// the Lạc Việt dictionary entry and Claude's notes on hard terms. Decoding: the source, the main value (Copy) and
/// one copyable row per other format. ↩ / ⌘C copy the main result; a selection inside the panel copies as usual.
/// The translation direction is always English → Vietnamese; only the labels follow the app language.
@MainActor
final class TranslatePanel: NSObject, NSWindowDelegate {
    private let panel: TranslatePanelWindow
    private let header = PanelHeaderView()
    private let headerIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let engineSwitch = NSSegmentedControl(labels: ["Apple", "Haiku", "OpenRouter"], trackingMode: .selectAny, target: nil, action: nil)
    private let openButton = NSButton()
    private let pinButton = NSButton()
    private let closeButton = NSButton()
    private let stack = NSStackView()
    private let scrollView = NSScrollView()
    private let hintLabel = NSTextField(labelWithString: "")
    private let speech = AVSpeechSynthesizer()

    private var source = ""
    private var chosen: [TranslateEngine] = [.apple]
    private var slots: [TranslateSlot] = []
    private var entry: DictEntry?
    private var error: String?
    private var direction = ""
    private var speechCode = "en-US"
    private var notice: String?
    private var decoded: Decoded?
    private var rows: [PanelRowView] = []
    private var pinned = false
    private var primaryActions: [ObjectIdentifier: () -> Void] = [:]
    private var suppressEngineChange = false

    var isShowing: Bool { panel.isVisible }
    var currentSource: String { source }

    /// Called with the text the user copies (main result, a row, the dictionary entry).
    var onCopy: ((String) -> Void)?
    /// The highlighted models changed. Translate the same text with that set.
    var onEngines: (([TranslateEngine], String) -> Void)?
    /// "Open in Dev Tools" on a decoded value; the button is hidden until this is set.
    var onOpen: ((Decoded, String) -> Void)?
    /// Whether "Open in Dev Tools" has a page for this kind.
    var canOpen: (Decoded) -> Bool = { _ in true }

    static let width: CGFloat = 560
    private static let maxBody: CGFloat = 470
    private static let maxSource = 2_000
    private static let headerHeight: CGFloat = 46
    private static let footerHeight: CGFloat = 30

    // MARK: Colours (dynamic: resolved when drawn, so light and dark mode both work)

    enum Palette {
        static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
            NSColor(name: nil) { a in
                let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
            }
        }
        static let body = dyn(0xF4F5F7, 0x1A1C20)
        static let card = dyn(0xFFFFFF, 0x25282D)
        static let cardLine = dyn(0xE3E6EA, 0x363A41)
        static let hover = dyn(0xF0F2F4, 0x2F3339)
        static let ink = dyn(0x17191C, 0xE8EAED)
        static let soft = dyn(0x3C4249, 0xCDD1D6)    // ≈ 10:1 on the card
        static let quiet = dyn(0x565F6B, 0xA2A9B2)   // ≥ 5:1 on the card
        static let ok = dyn(0x237040, 0x5CC487)
        static let warn = dyn(0x96590A, 0xE8A94A)
        static let teal = dyn(0x0B7A83, 0x3FB8C1)
        static let indigo = dyn(0x4A4FB0, 0x8E93EA)
        static let wordClass = teal
        // filled Copy buttons: the same deep tone in light and dark, so white text keeps ≥ 4.5:1 (5.1 and 6.6)
        static let tealFill = NSColor(srgbRed: 0x0B / 255, green: 0x7A / 255, blue: 0x83 / 255, alpha: 1)
        static let indigoFill = NSColor(srgbRed: 0x4A / 255, green: 0x4F / 255, blue: 0xB0 / 255, alpha: 1)
        // header bands: white text stays ≥ 4.5:1 across the whole gradient
        static let tealBand = (NSColor(srgbRed: 0x0A / 255, green: 0x66 / 255, blue: 0x6E / 255, alpha: 1),
                               NSColor(srgbRed: 0x0E / 255, green: 0x76 / 255, blue: 0x80 / 255, alpha: 1))
        static let indigoBand = (NSColor(srgbRed: 0x37 / 255, green: 0x3B / 255, blue: 0x90 / 255, alpha: 1),
                                 NSColor(srgbRed: 0x47 / 255, green: 0x4C / 255, blue: 0xAA / 255, alpha: 1))
    }

    override init() {
        panel = TranslatePanelWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: true)
        super.init()
        configure()
    }

    // MARK: Public

    func showSlots(source: String, slots: [TranslateSlot], entry: DictEntry?, direction: String, speech: String, notice: String?) {
        let place = !panel.isVisible || (!pinned && self.source != source)
        self.source = source
        self.slots = slots
        self.chosen = slots.map(\.engine)
        self.entry = entry
        self.direction = direction
        self.speechCode = speech
        self.notice = notice
        self.error = nil
        self.decoded = nil
        render(resetPosition: place)
    }

    /// A machine value (timestamp, JWT, Base64, JSON…) was selected: show it decoded instead of translated.
    /// `takeKeys: false` shows the panel without the keyboard (opened by a selection, not by the user): typing
    /// stays in their app, and `closeIfPassive()` drops it on their next click elsewhere.
    func showDecoded(source: String, _ d: Decoded, takeKeys: Bool = true) {
        self.source = source; entry = nil; slots = []; error = nil; notice = nil; decoded = d
        self.takeKeys = takeKeys
        render(resetPosition: !panel.isVisible || !pinned)
    }

    private var takeKeys = true

    func closeIfPassive() {
        if panel.isVisible, !panel.isKeyWindow, !pinned { close() }
    }

    func showError(_ message: String, source: String? = nil) {
        if let source { self.source = source } else if !panel.isVisible { self.source = ""; entry = nil }
        slots = []; error = message; notice = nil; decoded = nil
        render(resetPosition: !panel.isVisible)
    }

    func close() {
        speech.stopSpeaking(at: .immediate)
        panel.orderOut(nil)
    }

    // MARK: Content

    private func render(resetPosition: Bool) {
        defer { takeKeys = true }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = []; primaryActions = [:]
        if let d = decoded { renderDecoded(d) } else { renderTranslation() }
        present(resetPosition: resetPosition)
    }

    private var inner: CGFloat { Self.width - 24 - 24 }   // body inset 12, card inset 12

    private func seconds(_ t: TimeInterval) -> String {
        Lang.current == .vi ? String(format: "%.1f giây", t).replacingOccurrences(of: ".", with: ",") : String(format: "%.1f s", t)
    }

    private func renderTranslation() {
        header.colors = Palette.tealBand
        headerIcon.image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: nil)
        titleLabel.stringValue = direction.isEmpty ? L("Translate", "Dịch") : direction
        subtitleLabel.stringValue = L("Word by word. Other readings sit on each cloud model.", "Sát từng từ. Góc dịch khác nằm ở từng model cloud.")
        openButton.isHidden = true
        let ready = slots.contains { $0.text != nil }
        setHint(ready ? [(["↩", "⌘C"], L("copy the first translation", "chép bản dịch đầu")), (["Esc"], L("close", "đóng"))]
                      : [(["Esc"], L("close", "đóng"))])

        if !source.isEmpty {
            let words = source.split(whereSeparator: \.isWhitespace).count
            let shown = source.count > Self.maxSource ? String(source.prefix(Self.maxSource)) + "…" : source
            let speak = iconButton("speaker.wave.2", L("Listen", "Nghe câu gốc"), #selector(speakSource))
            addCard(title: L("Original · \(words) \(words == 1 ? "word" : "words")", "Gốc · \(words) từ"), tools: [speak],
                    body: [Self.wrapping(shown.trimmingCharacters(in: .whitespacesAndNewlines), size: 13, color: Palette.soft, width: inner)])
        }

        if let notice {
            addCard(title: nil, accent: Palette.teal, tools: [], body: [Self.wrapping(notice, size: 14, color: Palette.ink, width: inner)])
        } else if slots.isEmpty {
            let body = Self.wrapping("⚠︎ " + (error ?? L("Translating…", "Đang dịch…")), size: 13.5, color: error == nil ? Palette.quiet : Palette.warn, width: inner)
            addCard(title: nil, accent: error == nil ? Palette.teal : Palette.warn, tools: [], body: [body])
        } else {
            addEngineSwitch()
            for slot in slots { addModelCard(slot) }
        }

        if let entry {
            let copyEntry = iconButton("doc.on.doc", L("Copy dictionary entry", "Chép mục từ điển"), #selector(copyDictionary))
            addCard(title: L("Lạc Việt dictionary", "Từ điển Lạc Việt"), tools: [copyEntry], body: [dictionaryField(entry)])
        }
    }

    private func renderDecoded(_ d: Decoded) {
        header.colors = Palette.indigoBand
        headerIcon.image = NSImage(systemSymbolName: Self.symbol(for: d.kind), accessibilityDescription: nil)
        titleLabel.stringValue = L("Decode", "Giải mã")
        subtitleLabel.stringValue = d.kind
        engineSwitch.isHidden = true
        openButton.isHidden = onOpen == nil || !canOpen(d)   // only kinds with a page tool (time, JWT, JSON…)

        let shown = source.count > 400 ? String(source.prefix(400)) + "…" : source
        addCard(title: L("Original", "Gốc"), tools: [], body: [Self.wrapping(shown, size: 12.5, color: Palette.soft, mono: true, width: inner)])
        if let c = d.swatch, c.count == 4 { addSwatch(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])) }

        // The main card holds what ↩ copies: the first row when that is the copy target (a time), otherwise the
        // whole copy target (JWT payload, formatted JSON, decoded text) under its own name.
        guard let first = d.rows.first else { return }
        let isMain = first.value == d.copy || first.value.hasPrefix(d.copy + ",") || d.rows.count == 1
        let mainTitle = isMain ? first.label : d.copyLabel.prefix(1).uppercased() + d.copyLabel.dropFirst()
        let mainValue = isMain ? first.value : d.copy
        let long = mainValue.count > 80 || mainValue.contains("\n")
        let copy = primaryButton(L("Copy", "Chép"), accent: Palette.indigoFill) { [weak self] in self?.copyMain() }
        addCard(title: mainTitle, accent: Palette.indigo, tools: [copy],
                body: [Self.wrapping(mainValue, size: long ? 12.5 : 15, weight: long ? .regular : .semibold, color: Palette.ink, mono: true, width: inner)])
        if !d.links.isEmpty { addLinks(d.links, caution: d.caution) }
        let rest = isMain ? Array(d.rows.dropFirst()) : d.rows.filter { $0.value != d.copy }
        let n = min(rest.count, 9)
        var hint: [(keys: [String], text: String)] = [(["↩"], L("copy \(d.copyLabel)", "chép \(d.copyLabel)"))]
        for l in d.links { if let k = l.key { hint.append(([k], l.title.components(separatedBy: " · ")[0])) } }
        if n > 0 { hint.append((n > 1 ? ["1", "\(n)"] : ["1"], L("copy a row", "chép dòng"))) }
        hint.append((["Esc"], L("close", "đóng")))
        setHint(hint)
        guard !rest.isEmpty else { return }
        let list = NSStackView()
        list.orientation = .vertical; list.spacing = 0; list.alignment = .leading
        for (i, r) in rest.enumerated() {
            let row = PanelRowView(index: i + 1, label: r.label, value: r.value, width: Self.width - 32)
            row.onCopy = { [weak self] v in self?.onCopy?(v) }
            row.translatesAutoresizingMaskIntoConstraints = false
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: Self.width - 32).isActive = true
            rows.append(row)
        }
        addCard(title: nil, tools: [], body: [list], inset: 4)
    }

    /// Word class as the dictionary writes it (Vietnamese) → what the panel shows. The parsed value stays Vietnamese.
    private static func posLabel(_ pos: String) -> String {
        guard Lang.current == .en else { return pos }
        let names = ["ngoại động từ": "transitive verb", "nội động từ": "intransitive verb", "trợ động từ": "auxiliary verb",
                     "động từ": "verb", "danh từ": "noun", "tính từ": "adjective", "phó từ": "adverb", "giới từ": "preposition",
                     "liên từ": "conjunction", "thán từ": "interjection", "đại từ": "pronoun", "mạo từ": "article",
                     "từ hạn định": "determiner", "số từ": "numeral", "thành ngữ": "idiom", "tiền tố": "prefix",
                     "hậu tố": "suffix", "viết tắt": "abbreviation"]
        return names[pos] ?? pos
    }

    private func dictionaryField(_ e: DictEntry) -> NSTextField {
        let out = NSMutableAttributedString()
        out.append(Self.attr(e.head, size: 14, color: Palette.ink, weight: .semibold))
        if let ipa = e.ipa { out.append(Self.attr("   /\(ipa)/", size: 13, color: Palette.quiet)) }
        for g in e.groups {
            out.append(Self.attr("\n" + Self.posLabel(g.pos), size: 11.5, color: Palette.wordClass, weight: .semibold))
            for (i, sense) in g.senses.enumerated() {
                out.append(Self.attr("\n\(i + 1). ", size: 13, color: Palette.quiet))
                out.append(Self.attr(sense.text, size: 13, color: Palette.ink, indent: 16))
                if let ex = sense.example {
                    out.append(Self.attr("\n" + ex, size: 12, color: Palette.soft, italic: true, indent: 16, first: 16))
                }
            }
        }
        if let syn = e.synonyms {
            out.append(Self.attr(L("\nSynonyms: ", "\nĐồng nghĩa: "), size: 12, color: Palette.quiet))
            out.append(Self.attr(syn, size: 12, color: Palette.soft))
        }
        return Self.wrapping(out, width: inner)
    }

    /// Explorer links for the decoded value: one line per thing it could be, a full-width button per network.
    /// Opened in the browser only on click (or O / N); the app never fetches them.
    private func addLinks(_ links: [Decoded.Link], caution: String?) {
        var body: [NSView] = []
        var targets: [String] = []
        for l in links where !targets.contains(l.target) { targets.append(l.target) }
        for target in targets {
            let line = NSStackView()
            line.orientation = .horizontal; line.spacing = 8; line.alignment = .centerY
            line.distribution = .fill
            let name = Self.label(target, size: 13, weight: .semibold, color: Palette.ink)
            name.widthAnchor.constraint(equalToConstant: 104).isActive = true
            line.addArrangedSubview(name)
            let buttons = NSStackView()
            buttons.orientation = .horizontal; buttons.spacing = 8; buttons.distribution = .fillEqually
            for link in links where link.target == target {
                let title = link.title
                let b = NSButton(title: title, target: self, action: #selector(linkPressed(_:)))
                b.bezelStyle = .push
                b.controlSize = .large
                // [globe] Tronscan · mainnet ↗: a web page opens. Its key (O / N) is in the footer and the tooltip.
                let t = NSMutableAttributedString()
                t.append(Self.symbol(link.symbol, size: 12.5))
                t.append(NSAttributedString(string: "  " + title + "  ", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: Palette.ink]))
                t.append(Self.symbol("arrow.up.right", size: 10.5, color: Palette.quiet))
                b.attributedTitle = t
                b.toolTip = link.url.replacingOccurrences(of: "reveal:", with: "") + (link.key.map { L("\nKey: \($0)", "\nPhím \($0)") } ?? "")
                b.setAccessibilityLabel(L("Open \(target) with \(title)", "Mở \(target) bằng \(title)"))
                primaryActions[ObjectIdentifier(b)] = { [weak self] in self?.open(link) }
                buttons.addArrangedSubview(b)
            }
            line.addArrangedSubview(buttons)
            line.translatesAutoresizingMaskIntoConstraints = false
            line.widthAnchor.constraint(equalToConstant: inner).isActive = true
            body.append(line)
        }
        if let caution {
            let s = NSMutableAttributedString()
            s.append(Self.attr("⚠︎ ", size: 12.5, color: Palette.warn, weight: .semibold))
            s.append(Self.attr(caution, size: 12.5, color: Palette.warn))
            body.append(Self.wrapping(s, width: inner))
        }
        addCard(title: links.allSatisfy(\.isWeb) ? L("Open in the browser", "Mở trên trình duyệt") : L("Open", "Mở"), tools: [], body: body)
    }
    /// A sample of the decoded colour, on a checkerboard so transparency shows.
    private func addSwatch(_ color: NSColor) {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 8
        v.layer?.masksToBounds = true
        let checker = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            NSColor(white: 0.85, alpha: 1).setFill(); r.fill()
            NSColor(white: 1, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 6, height: 6).fill(); NSRect(x: 6, y: 6, width: 6, height: 6).fill()
            return true
        }
        v.layer?.backgroundColor = NSColor(patternImage: checker).cgColor
        let fill = CALayer()
        fill.backgroundColor = color.cgColor
        fill.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        fill.frame = NSRect(x: 0, y: 0, width: inner, height: 48)
        v.layer?.addSublayer(fill)
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: inner).isActive = true
        v.heightAnchor.constraint(equalToConstant: 48).isActive = true
        v.setAccessibilityElement(true)
        v.setAccessibilityLabel(L("Colour sample", "Ô màu mẫu"))
        addCard(title: nil, tools: [], body: [v])
    }

    /// The footer: each shortcut drawn as a key with a border, then what it does.
    private func setHint(_ items: [(keys: [String], text: String)]) {
        let out = NSMutableAttributedString()
        let text: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: Palette.quiet]
        for (i, item) in items.enumerated() {
            if i > 0 { out.append(NSAttributedString(string: "     ", attributes: text)) }
            for (k, key) in item.keys.enumerated() {
                if k > 0 { out.append(NSAttributedString(string: key.count == 1 && Int(key) != nil ? "–" : " ", attributes: text)) }
                let a = NSTextAttachment()
                a.image = Self.keycap(key)
                a.bounds = NSRect(x: 0, y: -4, width: a.image!.size.width, height: a.image!.size.height)
                out.append(NSAttributedString(attachment: a))
            }
            out.append(NSAttributedString(string: " " + item.text, attributes: text))
        }
        hintLabel.attributedStringValue = out
    }

    /// A key as on a keyboard: the label in a rounded square. Drawn when shown, so it follows light and dark mode.
    static func keycap(_ key: String, height: CGFloat = 16) -> NSImage {
        let font = NSFont.systemFont(ofSize: key.count > 1 ? 9.5 : 10.5, weight: .semibold)
        let label = NSAttributedString(string: key, attributes: [.font: font, .foregroundColor: Palette.soft])
        let width = max(height, ceil(label.size().width) + 8)
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { r in
            let box = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            Palette.card.setFill(); box.fill()
            Palette.quiet.withAlphaComponent(0.7).setStroke(); box.lineWidth = 1; box.stroke()
            let size = label.size()
            label.draw(at: NSPoint(x: (r.width - size.width) / 2, y: (r.height - size.height) / 2 + 0.5))
            return true
        }
    }

    private static func symbol(_ name: String, size: CGFloat, color: NSColor = Palette.ink) -> NSAttributedString {
        let a = NSTextAttachment()
        a.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(paletteColors: [color])))
        if let img = a.image { a.bounds = NSRect(x: 0, y: -2, width: img.size.width, height: img.size.height) }
        return NSAttributedString(attachment: a)
    }

    @objc private func linkPressed(_ sender: NSButton) { primaryActions[ObjectIdentifier(sender)]?() }

    private func open(_ link: Decoded.Link) {
        if link.url.hasPrefix("reveal:") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: String(link.url.dropFirst(7)))])
        } else if let url = URL(string: link.url) {
            NSWorkspace.shared.open(url)
        }
        if !pinned { close() }
    }

    static func symbol(for kind: String) -> String {
        let k = kind.lowercased()
        if k.hasPrefix("colour") || k.hasPrefix("màu") { return "paintpalette" }
        if k.contains("path") || k.contains("đường dẫn") { return "doc.text.magnifyingglass" }
        if k.hasPrefix("date") || k.hasPrefix("ngày giờ") { return "calendar" }
        if k.hasPrefix("object") { return "curlybraces" }
        if k.contains("block") { return "cube" }
        if k.contains("giao dịch") || k.contains("transaction") { return "arrow.left.arrow.right" }
        if kind.contains("TRON") { return "wallet.pass" }
        if kind.hasPrefix("Timestamp") || kind.hasPrefix("Mongo") { return "clock" }
        if kind.hasPrefix("JWT") { return "key" }
        if kind.contains("JSON") { return "curlybraces" }
        if kind.hasPrefix("Base64") { return "doc.text" }
        return "link"
    }

    // MARK: Building blocks

    /// The model row sits above the result cards. Original and Lạc Việt are separate and do not follow a model.
    private func addEngineSwitch() {
        engineSwitch.isHidden = onEngines == nil
        suppressEngineChange = true
        let on = Set(chosen)
        for i in 0..<engineSwitch.segmentCount {
            engineSwitch.setSelected(on.contains(TranslateEngine.from(segment: i)), forSegment: i)
        }
        suppressEngineChange = false
        engineSwitch.constraints.filter { $0.firstAttribute == .width }.forEach { $0.isActive = false }
        engineSwitch.widthAnchor.constraint(equalToConstant: inner).isActive = true
        let note = Self.label(L("Every highlighted model translates.", "Mỗi model đang bật đều được dịch."), size: 11, color: Palette.quiet)
        addCard(title: nil, tools: [], body: [note, engineSwitch])
    }

    private func addModelCard(_ slot: TranslateSlot) {
        let body: NSView
        let accent: NSColor
        if let message = slot.error {
            body = Self.wrapping("⚠︎ " + message, size: 13.5, color: Palette.warn, width: inner)
            accent = Palette.warn
        } else if let text = slot.text {
            body = Self.wrapping(text, size: 16, weight: .semibold, color: Palette.ink, width: inner)
            accent = Palette.teal
        } else {
            body = Self.wrapping(L("Translating…", "Đang dịch…"), size: 14, color: Palette.quiet, width: inner)
            accent = Palette.teal
        }
        var parts = [body]
        if !slot.terms.isEmpty {
            let s = NSMutableAttributedString()
            s.append(Self.attr(L("Other readings", "Góc dịch khác"), size: 11, color: Palette.quiet, weight: .semibold))
            for t in slot.terms {
                s.append(Self.attr("\n", size: 6, color: .clear))
                s.append(Self.attr(t.term, size: 13, color: Palette.ink, weight: .semibold))
                s.append(Self.attr("  " + t.meaning, size: 13, color: Palette.soft))
            }
            parts.append(Self.wrapping(s, width: inner))
        }
        let copy = slot.text.map { text in
            primaryButton(L("Copy", "Chép"), accent: Palette.tealFill) { [weak self] in self?.onCopy?(text) }
        }
        addCard(title: slot.engine.chip, accent: accent, tools: copy.map { [$0] } ?? [], body: parts)
    }

    private func addCard(title: String?, accent: NSColor? = nil, tools: [NSView], body: [NSView], inset: CGFloat = 12) {
        let card = PanelCardView()
        card.accent = accent
        card.wantsLayer = true
        card.translatesAutoresizingMaskIntoConstraints = false
        let col = NSStackView()
        col.orientation = .vertical; col.alignment = .leading; col.spacing = 6
        col.edgeInsets = NSEdgeInsets(top: inset == 12 ? 8 : 4, left: inset, bottom: inset == 12 ? 11 : 4, right: inset)
        col.translatesAutoresizingMaskIntoConstraints = false
        if let title {
            let head = NSStackView()
            head.orientation = .horizontal; head.spacing = 4; head.alignment = .centerY
            head.addArrangedSubview(Self.label(title, size: 11, weight: .semibold, color: Palette.quiet))
            let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            head.addArrangedSubview(spacer)
            tools.forEach { head.addArrangedSubview($0) }
            head.translatesAutoresizingMaskIntoConstraints = false
            col.addArrangedSubview(head)
            head.widthAnchor.constraint(equalToConstant: inner).isActive = true
            head.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        }
        body.forEach { col.addArrangedSubview($0) }
        card.addSubview(col)
        NSLayoutConstraint.activate([
            col.topAnchor.constraint(equalTo: card.topAnchor), col.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            col.leadingAnchor.constraint(equalTo: card.leadingAnchor), col.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalToConstant: Self.width - 24).isActive = true
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.isBordered = false
        b.bezelStyle = .regularSquare
        b.contentTintColor = Palette.quiet
        b.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        b.toolTip = tip
        b.setAccessibilityLabel(tip)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 26).isActive = true
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return b
    }

    private func primaryButton(_ title: String, accent: NSColor, _ action: @escaping () -> Void) -> NSButton {
        let b = NSButton(title: title, image: NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)!,
                         target: self, action: #selector(primaryPressed(_:)))
        b.bezelStyle = .push
        b.controlSize = .small
        b.bezelColor = accent
        b.imagePosition = .imageLeading
        b.toolTip = L("Copy (↩)", "Chép (↩)")
        primaryActions[ObjectIdentifier(b)] = action
        return b
    }
    @objc private func primaryPressed(_ sender: NSButton) { primaryActions[ObjectIdentifier(sender)]?() }

    static func label(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        return f
    }

    static func wrapping(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Palette.ink,
                         mono: Bool = false, width: CGFloat) -> NSTextField {
        wrapping(attr(s, size: size, color: color, weight: weight, mono: mono), width: width)
    }

    static func wrapping(_ s: NSAttributedString, width: CGFloat) -> NSTextField {
        let f = NSTextField(labelWithAttributedString: s)
        f.isSelectable = true
        f.allowsEditingTextAttributes = true   // keeps the styling when text is selected
        f.lineBreakMode = .byWordWrapping
        f.maximumNumberOfLines = 0
        f.cell?.wraps = true
        f.cell?.truncatesLastVisibleLine = false
        f.preferredMaxLayoutWidth = width
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    static func attr(_ s: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular, italic: Bool = false,
                     mono: Bool = false, indent: CGFloat = 0, first: CGFloat = 0) -> NSAttributedString {
        var font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        if italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 2
        p.headIndent = indent          // wrapped lines of a sense or an example line up under its text
        p.firstLineHeadIndent = first
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }

    // MARK: Actions

    private func copyMain() {
        if let decoded { onCopy?(decoded.copy) }
        else if let text = slots.first(where: { $0.text != nil })?.text { onCopy?(text) }
        else { return }
        if !pinned { close() }
    }

    @objc private func copyDictionary() {
        guard let e = entry else { return }
        var lines = [e.head + (e.ipa.map { " /\($0)/" } ?? "")]
        for g in e.groups {
            lines.append(Self.posLabel(g.pos))
            for (i, s) in g.senses.enumerated() { lines.append("\(i + 1). \(s.text)" + (s.example.map { " (\($0))" } ?? "")) }
        }
        onCopy?(lines.joined(separator: "\n"))
    }

    @objc private func speakSource() {
        if speech.isSpeaking { speech.stopSpeaking(at: .immediate); return }
        let u = AVSpeechUtterance(string: String(source.prefix(600)))
        u.voice = AVSpeechSynthesisVoice(language: speechCode)
        speech.speak(u)
    }

    @objc private func engineChanged() {
        if suppressEngineChange || source.isEmpty { return }
        var picked: [TranslateEngine] = []
        for i in 0..<engineSwitch.segmentCount where engineSwitch.isSelected(forSegment: i) {
            picked.append(TranslateEngine.from(segment: i))
        }
        if picked.isEmpty {
            suppressEngineChange = true
            let on = Set(chosen)
            for i in 0..<engineSwitch.segmentCount {
                engineSwitch.setSelected(on.contains(TranslateEngine.from(segment: i)), forSegment: i)
            }
            suppressEngineChange = false
            return
        }
        guard picked != chosen else { return }
        onEngines?(picked, source)
    }

    @objc private func openInDevTools() {
        guard let decoded else { return }
        onOpen?(decoded, source)
        if !pinned { close() }
    }

    @objc private func togglePin() {
        pinned.toggle()
        pinButton.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: nil)
        pinButton.toolTip = pinned ? L("Unpin (closes when you click elsewhere)", "Bỏ ghim (bảng tự đóng khi bấm ra ngoài)")
                                   : L("Pin (stays open)", "Ghim bảng (không tự đóng)")
        pinButton.setAccessibilityLabel(pinButton.toolTip)
    }

    @objc private func closePressed() { close() }

    // MARK: Layout

    private func configure() {
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.close() }
        panel.onCopy = { [weak self] in self?.copyMain() }
        panel.onLetter = { [weak self] c in
            guard let self, let d = self.decoded, !d.links.isEmpty else { return false }
            guard let link = d.links.first(where: { $0.key?.lowercased() == String(c) }) else { return false }
            self.open(link)
            return true
        }
        panel.onDigit = { [weak self] n in
            guard let self, n <= self.rows.count else { return }
            self.rows[n - 1].copyNow()
        }
        panel.hasTextSelection = { [weak self] in
            guard let self, let editor = self.panel.firstResponder as? NSTextView else { return false }
            return editor.selectedRange().length > 0
        }

        let root = SolidPanelView()
        root.wantsLayer = true
        panel.contentView = root

        // header band
        headerIcon.contentTintColor = .white
        headerIcon.symbolConfiguration = .init(pointSize: 14, weight: .semibold)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold); titleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: 12); subtitleLabel.textColor = NSColor.white.withAlphaComponent(0.88)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        engineSwitch.target = self; engineSwitch.action = #selector(engineChanged)
        engineSwitch.controlSize = .regular
        engineSwitch.segmentDistribution = .fillEqually
        engineSwitch.translatesAutoresizingMaskIntoConstraints = false
        engineSwitch.setContentHuggingPriority(.defaultLow, for: .horizontal)
        engineSwitch.setAccessibilityLabel(L("Translation models. Every highlighted model translates.", "Model dịch. Mỗi model đang bật đều được dịch."))
        engineSwitch.setToolTip(L("On or off. Every highlighted model translates.", "Bật hoặc tắt. Mỗi model đang bật đều được dịch."), forSegment: 0)
        engineSwitch.setToolTip(L("On or off. Every highlighted model translates.", "Bật hoặc tắt. Mỗi model đang bật đều được dịch."), forSegment: 1)
        engineSwitch.setToolTip(L("On or off. Every highlighted model translates.", "Bật hoặc tắt. Mỗi model đang bật đều được dịch."), forSegment: 2)
        let headerButtons: [(NSButton, String, String, Selector)] = [
            (openButton, "arrow.up.forward.square", L("Open in Dev Tools", "Mở trong Dev Tools"), #selector(openInDevTools)),
            (pinButton, "pin", L("Pin (stays open)", "Ghim bảng (không tự đóng)"), #selector(togglePin)),
            (closeButton, "xmark", L("Close (Esc)", "Đóng (Esc)"), #selector(closePressed)),
        ]
        for (b, sym, tip, sel) in headerButtons {
            b.image = NSImage(systemSymbolName: sym, accessibilityDescription: tip)
            b.isBordered = false; b.bezelStyle = .regularSquare
            b.contentTintColor = .white
            b.symbolConfiguration = .init(pointSize: 13, weight: .medium)
            b.target = self; b.action = sel
            b.toolTip = tip; b.setAccessibilityLabel(tip)
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        }
        let flex = NSView(); flex.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [headerIcon, titleLabel, subtitleLabel, flex, openButton, pinButton, closeButton])
        bar.orientation = .horizontal; bar.spacing = 7; bar.alignment = .centerY
        bar.setCustomSpacing(10, after: subtitleLabel)
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 8)
        bar.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(bar)

        // body
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        scrollView.documentView = doc
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        // footer
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = Palette.quiet
        let footLine = NSBox(); footLine.boxType = .separator

        for v in [header, scrollView, footLine, hintLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            bar.leadingAnchor.constraint(equalTo: header.leadingAnchor), bar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            bar.topAnchor.constraint(equalTo: header.topAnchor), bar.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footLine.topAnchor),

            doc.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            doc.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor), stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor), stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),

            footLine.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footLine.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footLine.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.footerHeight),
            hintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            hintLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.footerHeight / 2),
        ])
    }

    private func present(resetPosition: Bool) {
        stack.layoutSubtreeIfNeeded()
        let bodyHeight = ceil(stack.fittingSize.height)
        let clampedBody = min(max(bodyHeight, 60), Self.maxBody)
        let height = Self.headerHeight + clampedBody + Self.footerHeight + 1

        var frame = panel.frame
        frame.size = NSSize(width: Self.width, height: height)
        if resetPosition || !panel.isVisible {
            frame.origin = Self.originNearMouse(size: frame.size)
        } else {
            frame.origin.y += panel.frame.height - height // grow downwards, keep the top edge
        }
        panel.setFrame(frame, display: true)
        header.needsDisplay = true
        scrollView.documentView?.scroll(.zero)
        if takeKeys { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
    }

    private static func originNearMouse(size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: mouse.x - 40, y: mouse.y - size.height - 16)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        if origin.y < visible.minY + 8 { origin.y = min(mouse.y + 16, visible.maxY - size.height - 8) }
        return origin
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        if !pinned { close() } // clicked elsewhere; a pinned panel stays until Esc or ✕
    }

    #if DEBUG_PANEL
    /// Renders the panel with canned data into a PNG, to look at the layout without the hotkey.
    func snapshot(to url: URL) {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif
}

/// Top-down document view for the scrolling body.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
