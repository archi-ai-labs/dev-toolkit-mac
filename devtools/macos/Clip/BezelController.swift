import AppKit
import Carbon.HIToolbox

/// Borderless, non-activating panel: takes keyboard focus without activating
/// the app, so the app you were typing in stays frontmost for the paste.
final class BezelPanel: NSPanel {
    var onKeyDown: ((NSEvent) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        onKeyDown?(event) // all keys handled here: no system beep
    }
}

/// The Jumpcut-style bezel: hold the hotkey modifiers, tap V to walk down the stack, release to paste.
/// The Vault strip at the bottom is a click, not a key release: the pointer on it stops the release
/// from pasting, a click opens the names, and a click on a name chooses it.
final class BezelController: NSObject, NSWindowDelegate {
    private enum Mode {
        case held    // hotkey modifiers still held: releasing them commits the clipboard item
        case sticky  // modifiers already released: wait for ↩ / ⎋ / click
        case vault   // a Vault name is on screen: releasing the modifiers commits nothing
    }

    private var holdModifiers: NSEvent.ModifierFlags
    private var holdSymbol: String
    private let store: ClipStore
    /// Receives the exact text that was on screen (the stack may shift while the bezel is open), and whether to paste it masked.
    private let onCommit: (String, Bool) -> Void
    /// The masked side of a clip with a secret in it; nil for every other clip (Typing/SecretMemo.swift).
    var maskFor: (String) -> ClipMask? = { _ in nil }
    var onDelete: () -> Void = {}
    /// Asked on each render: true when choosing a clip will also paste it.
    var willAutoPaste: () -> Bool = { false }
    /// Starred names and kind labels only. Values stay in the keychain until a name is chosen.
    var vaultRows: () -> [(name: String, kind: String, kindId: String)] = { [] }
    /// A Vault name was clicked. The second value is whether to paste it into the front app.
    var onVaultPick: (String, Bool) -> Void = { _, _ in }
    /// No starred name: open the Vault tab instead of an empty list.
    var onOpenVault: () -> Void = {}
    /// True when the keychain has at least one Vault entry, starred or not.
    var hasVault: () -> Bool = { false }

    private let panel: BezelPanel
    private let clipboardBox = NSView()
    private let counterLabel = NSTextField(labelWithString: "")
    private let textLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(wrappingLabelWithString: "")
    private let maskSwitch = MaskSwitch()
    private var maskSpace: NSLayoutConstraint!
    /// For the clip shown: what it holds, and which of the two was picked. A pick lasts for that clip only.
    private var mask: ClipMask?
    private var picksMasked: Bool?
    private let strip = VaultStrip()
    private let vaultBox = NSView()
    private let vaultTitle = NSTextField(labelWithString: "")
    private let vaultScroll = NSScrollView()
    private let vaultDoc = FlippedView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")

    private var index = 0
    private var shownText: String?
    private var mode: Mode = .held
    /// Usage log (`hotkey.clip`): when this opening started, how, how many extra presses, and how it ended.
    private var openedAt: UInt64?
    private var openedMode = ""
    private var steps = 0
    private var outcome = "cancel"
    private var modifierTimer: Timer?
    private var pointerOnStrip = false
    private var vaultFocus = 0
    private var vaultPicked = false
    private var vaultRowViews: [VaultPickRow] = []
    private var layingOutVault = false
    private(set) var isVisible = false
    /// Empty history: a silent line, then it goes away. No beep.
    private var showingNotice = false
    private var noticeTimer: Timer?
    private let noticeLabel = NSTextField(labelWithString: "")

    init(store: ClipStore,
         holdModifiers: NSEvent.ModifierFlags,
         holdSymbol: String,
         onCommit: @escaping (String, Bool) -> Void) {
        self.store = store
        self.holdModifiers = holdModifiers
        self.holdSymbol = holdSymbol
        self.onCommit = onCommit
        self.panel = BezelPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 294),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered,
                                defer: true)
        super.init()
        configurePanel()
    }

    /// The clipboard shortcut changed. The modifiers that must stay down, and the glyphs in the hint, follow it.
    func setHold(modifiers: NSEvent.ModifierFlags, symbol: String) {
        holdModifiers = modifiers
        holdSymbol = symbol
        if isVisible, mode != .vault { render() }
    }

    // MARK: Public

    /// Called by the global hotkey.
    func trigger() {
        if isVisible {
            if showingNotice || mode == .vault { return }
            steps += 1
            step(+1)
            return
        }
        openedAt = UsageClock.now(); steps = 0; outcome = "cancel"
        if store.isEmpty {
            let rows = vaultRows()
            if !rows.isEmpty {
                mode = .vault
                openedMode = "vault"
                show()
                showVaultList(rows)
                return
            }
            if hasVault() {
                openedMode = "openVault"
                logOpening(outcome: "openVault")
                onOpenVault()
                return
            }
            openedMode = "empty"
            logOpening(outcome: "empty")
            showNothing()
            return
        }
        index = 0
        mode = NSEvent.modifierFlags.isSuperset(of: holdModifiers) ? .held : .sticky
        openedMode = mode == .held ? "held" : "sticky"
        show()
    }

    /// One `hotkey.clip` event per opening. Never the clip text or the Vault name.
    private func logOpening(outcome: String) {
        guard let openedAt else { return }
        UsageLog.shared.log("hotkey.clip", ["mode": openedMode, "outcome": outcome, "steps": steps, "ms": UsageClock.ms(since: openedAt)])
        self.openedAt = nil
    }

    func cancel() {
        hide()
    }

    // MARK: Panel

    private func configurePanel() {
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.worksWhenModal = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        panel.onKeyDown = { [weak self] event in self?.handleKey(event) }

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .vibrantDark)
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        panel.contentView = effect

        counterLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        counterLabel.textColor = .secondaryLabelColor

        textLabel.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textLabel.textColor = .labelColor
        textLabel.maximumNumberOfLines = 9
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.cell?.truncatesLastVisibleLine = true
        textLabel.isSelectable = false

        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.isSelectable = false

        clipboardBox.translatesAutoresizingMaskIntoConstraints = false
        for view in [counterLabel, textLabel, hintLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            clipboardBox.addSubview(view)
        }
        let clipClick = NSClickGestureRecognizer(target: self, action: #selector(clickedClipboard))
        clipboardBox.addGestureRecognizer(clipClick)

        strip.onArm = { [weak self] inside in self?.stripArmed(inside) }
        strip.onPress = { [weak self] in self?.enterVault() }

        vaultTitle.stringValue = L("Vault", "Két")
        vaultTitle.font = .systemFont(ofSize: 13, weight: .medium)
        vaultTitle.textColor = .labelColor
        emptyLabel.stringValue = L("The vault is empty.", "Két chưa có mục nào.")
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        vaultScroll.drawsBackground = false
        vaultScroll.hasVerticalScroller = true
        vaultScroll.autohidesScrollers = true
        vaultScroll.borderType = .noBorder
        vaultScroll.documentView = vaultDoc
        vaultScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(vaultClipResized),
                                               name: NSView.boundsDidChangeNotification, object: vaultScroll.contentView)
        vaultBox.isHidden = true

        noticeLabel.font = .systemFont(ofSize: 13, weight: .medium)
        noticeLabel.textColor = .labelColor
        noticeLabel.alignment = .center
        noticeLabel.isHidden = true

        maskSwitch.onPick = { [weak self] masked in self?.picksMasked = masked; self?.render() }
        maskSpace = textLabel.bottomAnchor.constraint(lessThanOrEqualTo: hintLabel.topAnchor, constant: -10)
        for view in [clipboardBox, maskSwitch, strip, vaultBox, noticeLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(view)
        }
        for view in [vaultTitle, vaultScroll, emptyLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            vaultBox.addSubview(view)
        }

        NSLayoutConstraint.activate([
            clipboardBox.topAnchor.constraint(equalTo: effect.topAnchor),
            clipboardBox.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            clipboardBox.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            clipboardBox.bottomAnchor.constraint(equalTo: strip.topAnchor),

            counterLabel.topAnchor.constraint(equalTo: clipboardBox.topAnchor, constant: 14),
            counterLabel.leadingAnchor.constraint(equalTo: clipboardBox.leadingAnchor, constant: 18),
            counterLabel.trailingAnchor.constraint(lessThanOrEqualTo: clipboardBox.trailingAnchor, constant: -18),

            textLabel.topAnchor.constraint(equalTo: counterLabel.bottomAnchor, constant: 10),
            textLabel.leadingAnchor.constraint(equalTo: clipboardBox.leadingAnchor, constant: 18),
            textLabel.trailingAnchor.constraint(equalTo: clipboardBox.trailingAnchor, constant: -18),
            maskSpace,
            maskSwitch.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 18),
            maskSwitch.trailingAnchor.constraint(lessThanOrEqualTo: effect.trailingAnchor, constant: -18),
            maskSwitch.bottomAnchor.constraint(equalTo: hintLabel.topAnchor, constant: -10),

            hintLabel.leadingAnchor.constraint(equalTo: clipboardBox.leadingAnchor, constant: 18),
            hintLabel.trailingAnchor.constraint(equalTo: clipboardBox.trailingAnchor, constant: -18),
            hintLabel.bottomAnchor.constraint(equalTo: clipboardBox.bottomAnchor, constant: -12),

            strip.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            strip.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            strip.heightAnchor.constraint(equalToConstant: 44),

            vaultBox.topAnchor.constraint(equalTo: effect.topAnchor),
            vaultBox.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            vaultBox.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            vaultBox.bottomAnchor.constraint(equalTo: effect.bottomAnchor),

            vaultTitle.topAnchor.constraint(equalTo: vaultBox.topAnchor, constant: 14),
            vaultTitle.leadingAnchor.constraint(equalTo: vaultBox.leadingAnchor, constant: 18),
            vaultTitle.trailingAnchor.constraint(lessThanOrEqualTo: vaultBox.trailingAnchor, constant: -18),

            vaultScroll.topAnchor.constraint(equalTo: vaultTitle.bottomAnchor, constant: 8),
            vaultScroll.leadingAnchor.constraint(equalTo: vaultBox.leadingAnchor),
            vaultScroll.trailingAnchor.constraint(equalTo: vaultBox.trailingAnchor),
            vaultScroll.bottomAnchor.constraint(equalTo: vaultBox.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: vaultBox.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: vaultBox.centerYAnchor, constant: 10),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: vaultBox.leadingAnchor, constant: 18),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: vaultBox.trailingAnchor, constant: -18),

            noticeLabel.centerXAnchor.constraint(equalTo: effect.centerXAnchor),
            noticeLabel.centerYAnchor.constraint(equalTo: effect.centerYAnchor),
            noticeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: effect.leadingAnchor, constant: 18),
            noticeLabel.trailingAnchor.constraint(lessThanOrEqualTo: effect.trailingAnchor, constant: -18),
        ])
    }

    private func show() {
        dismissNotice()
        vaultBox.isHidden = true
        clipboardBox.isHidden = false
        strip.isHidden = false
        render()
        positionOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
        isVisible = true
        if mode == .held { startModifierWatch() }
    }

    /// Nothing copied yet, and no Vault to open. Shown without taking keyboard focus, so the
    /// front app keeps its keys, and without watching the modifiers, so releasing them pastes nothing.
    private func showNothing() {
        dismissNotice()
        shownText = nil
        showingNotice = true
        mode = .sticky
        stopModifierWatch()
        vaultBox.isHidden = true
        clipboardBox.isHidden = true
        maskSwitch.isHidden = true
        strip.isHidden = true
        noticeLabel.stringValue = L("Nothing to go back to", "Chưa có gì để lùi")
        noticeLabel.isHidden = false
        positionOnActiveScreen()
        panel.orderFrontRegardless()
        isVisible = true
        let timer = Timer(timeInterval: 0.8, repeats: false) { [weak self] _ in
            self?.hide()
        }
        RunLoop.main.add(timer, forMode: .common)
        noticeTimer = timer
    }

    private func dismissNotice() {
        noticeTimer?.invalidate()
        noticeTimer = nil
        showingNotice = false
        noticeLabel.isHidden = true
    }

    private func hide() {
        dismissNotice()
        stopModifierWatch()
        shownText = nil
        mask = nil; picksMasked = nil
        pointerOnStrip = false
        vaultPicked = false
        mode = .held
        clearVaultRows()
        clipboardBox.isHidden = false
        strip.isHidden = false
        guard isVisible else { return }
        isVisible = false
        panel.orderOut(nil)
        logOpening(outcome: outcome)
    }

    private func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let origin = NSPoint(x: visible.midX - size.width / 2,
                             y: visible.midY - size.height / 2 + visible.height * 0.12)
        panel.setFrameOrigin(origin)
    }

    private func render() {
        maskSwitch.isHidden = true
        guard mode != .vault, let text = store.item(at: index) else { return }
        if shownText != text { picksMasked = nil; mask = maskFor(text) }
        shownText = text
        counterLabel.stringValue = L("\(index + 1) / \(store.count)   ·   \(text.count) \(text.count == 1 ? "character" : "characters")", "\(index + 1) / \(store.count)   ·   \(text.count) ký tự")
        if let mask {
            counterLabel.stringValue += "   ·   " + mask.what
            maskSwitch.show(masked: masksNow, why: picksMasked == nil ? mask.why : "")
            maskSwitch.isHidden = false
        }
        maskSpace.constant = mask == nil ? -10 : -46
        textLabel.maximumNumberOfLines = mask == nil ? 9 : 7
        textLabel.stringValue = ClipFormat.preview(mask?.masked ?? text)
        hintLabel.stringValue = hintText()
    }

    private var masksNow: Bool { mask.map { picksMasked ?? PasteMask.masksFirst($0.place) } ?? false }

    /// The box as it is drawn for `text`, without showing it (Tests/Typing/run.sh draws it into a file).
    func picture(_ text: String) -> NSView? {
        index = store.items.firstIndex(of: text) ?? 0
        mode = .sticky
        render()
        return panel.contentView
    }

    private func hintText() -> String {
        (mask == nil || pointerOnStrip ? "" : L("M masked or real · ", "M che hoặc thật · ")) + keysText()
    }

    private func keysText() -> String {
        if pointerOnStrip {
            if vaultRows().isEmpty {
                return L("Click to open the Vault · ⎋ cancel", "Bấm để mở Két · ⎋ huỷ")
            }
            return L("Click Vault to choose · ⎋ cancel", "Bấm Két để chọn · ⎋ huỷ")
        }
        let action = willAutoPaste() ? L("paste", "dán") : L("copy (then ⌘V to paste)", "chép (rồi ⌘V để dán)")
        switch mode {
        case .held:
            return L("Hold \(holdSymbol) and press V to go back · ↑ forward · release to \(action) · ⎋ cancel", "Giữ \(holdSymbol) + nhấn V để lùi · ↑ quay lại · thả phím để \(action) · ⎋ huỷ")
        case .sticky:
            return L("V/↓ next · ↑ back · 1–9 quick pick · ↩ \(action) · ⌫ delete item · ⎋ cancel", "V/↓ tiếp · ↑ lùi · 1–9 chọn nhanh · ↩ \(action) · ⌫ xoá mục · ⎋ huỷ")
        case .vault:
            return ""
        }
    }

    // MARK: Input

    private func handleKey(_ event: NSEvent) {
        if mode == .vault {
            switch Int(event.keyCode) {
            case kVK_Escape: cancel()
            case kVK_UpArrow: moveVault(-1)
            case kVK_DownArrow: moveVault(1)
            case kVK_Return, kVK_ANSI_KeypadEnter: pickFocusedVault()
            default: break
            }
            return
        }
        let shift = event.modifierFlags.contains(.shift)
        switch Int(event.keyCode) {
        case kVK_ANSI_V, kVK_DownArrow, kVK_RightArrow:
            step(+1) // V may arrive with ⇧ held (⌘⇧V hotkey): always "older"
        case kVK_Tab:
            step(shift ? -1 : +1)
        case kVK_UpArrow, kVK_LeftArrow:
            step(-1)
        case kVK_Home:
            index = 0
            render()
        case kVK_End:
            index = max(store.count - 1, 0)
            render()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            commit()
        case kVK_Escape:
            cancel()
        case kVK_Delete, kVK_ForwardDelete:
            deleteCurrent()
        case kVK_ANSI_M where mask != nil:
            picksMasked = !masksNow
            render()
        default:
            if let chars = event.charactersIgnoringModifiers,
               let number = Int(chars), (1...9).contains(number), number <= store.count {
                index = number - 1
                render()
            }
        }
    }

    @objc private func clickedClipboard() {
        if mode != .vault { commit() }
    }

    private func step(_ delta: Int) {
        guard store.count > 0 else { return }
        // Like Jumpcut (wraparound off): stop at the newest / oldest clip.
        index = min(max(index + delta, 0), store.count - 1)
        render()
    }

    private func deleteCurrent() {
        if let shownText, let position = store.items.firstIndex(of: shownText) {
            store.remove(at: position)
            onDelete()
        }
        if store.isEmpty {
            hide()
            return
        }
        index = min(index, store.count - 1)
        render()
    }

    private func commit() {
        guard isVisible, mode != .vault, let chosen = shownText else { return }
        outcome = "clip"
        let masked = masksNow
        hide()
        onCommit(chosen, masked)
    }

    // MARK: Vault

    /// The pointer entered or left the strip. While it is on the strip, releasing the modifiers must not paste.
    /// Leaving the strip after the modifiers are already up stays open (sticky) instead of pasting.
    private func stripArmed(_ inside: Bool) {
        pointerOnStrip = inside
        guard mode != .vault else { return }
        if inside {
            stopModifierWatch()
            render()
            return
        }
        if NSEvent.modifierFlags.isSuperset(of: holdModifiers) {
            mode = .held
            startModifierWatch()
        } else {
            mode = .sticky
            stopModifierWatch()
        }
        render()
    }

    private func enterVault() {
        guard isVisible, mode != .vault else { return }
        let entries = vaultRows()
        if entries.isEmpty {
            hide()
            onOpenVault()
            return
        }
        mode = .vault
        stopModifierWatch()
        showVaultList(entries)
    }

    private func showVaultList(_ entries: [(name: String, kind: String, kindId: String)]) {
        clearVaultRows()
        vaultRowViews = entries.enumerated().map { offset, entry in
            let row = VaultPickRow(name: entry.name, kind: entry.kind, kindId: entry.kindId)
            row.onPick = { [weak self] name in self?.commitVault(name) }
            vaultDoc.addSubview(row)
            row.showsFocus = offset == 0
            return row
        }
        vaultFocus = 0
        let empty = vaultRowViews.isEmpty
        emptyLabel.isHidden = !empty
        vaultScroll.isHidden = empty
        clipboardBox.isHidden = true
        maskSwitch.isHidden = true
        strip.isHidden = true
        vaultBox.isHidden = false
        panel.contentView?.layoutSubtreeIfNeeded()
        layoutVaultRows()
    }

    @objc private func vaultClipResized() {
        layoutVaultRows()
    }

    private func clearVaultRows() {
        vaultRowViews.forEach { $0.removeFromSuperview() }
        vaultRowViews = []
    }

    private func layoutVaultRows() {
        guard !layingOutVault else { return }
        let width = vaultScroll.contentSize.width
        guard width > 1 else { return }
        layingOutVault = true
        defer { layingOutVault = false }
        var y: CGFloat = 0
        for row in vaultRowViews {
            row.frame = NSRect(x: 0, y: y, width: width, height: 44)
            y += 44
        }
        vaultDoc.frame = NSRect(x: 0, y: 0, width: width, height: max(y, 1))
    }

    private func moveVault(_ delta: Int) {
        guard !vaultRowViews.isEmpty else { return }
        vaultFocus = min(max(vaultFocus + delta, 0), vaultRowViews.count - 1)
        for (offset, row) in vaultRowViews.enumerated() {
            row.showsFocus = offset == vaultFocus
        }
        vaultRowViews[vaultFocus].scrollToVisible(vaultRowViews[vaultFocus].bounds)
    }

    private func pickFocusedVault() {
        guard vaultRowViews.indices.contains(vaultFocus) else { return }
        commitVault(vaultRowViews[vaultFocus].entryName)
    }

    private func commitVault(_ name: String) {
        guard isVisible, mode == .vault, !vaultPicked else { return }
        vaultPicked = true
        let paste = willAutoPaste()
        outcome = "vault"
        hide()
        onVaultPick(name, paste)
    }

    // MARK: Modifier release (polling the global modifier state needs no permission)

    private func startModifierWatch() {
        stopModifierWatch()
        guard mode == .held else { return }
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self, self.isVisible, self.mode == .held else { return }
            if !NSEvent.modifierFlags.isSuperset(of: self.holdModifiers) {
                if self.pointerOnStrip {
                    self.mode = .sticky
                    self.stopModifierWatch()
                    self.render()
                    return
                }
                self.commit()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        modifierTimer = timer
    }

    private func stopModifierWatch() {
        modifierTimer?.invalidate()
        modifierTimer = nil
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Clicked elsewhere / switched app: cancel without pasting.
        if isVisible { cancel() }
    }

    func windowDidResize(_ notification: Notification) {
        layoutVaultRows()
    }
}

/// The bottom strip. mouseDown opens the Vault; the pointer on it is reported so a key release does not paste.
private final class VaultStrip: NSView {
    var onArm: ((Bool) -> Void)?
    var onPress: (() -> Void)?
    private var hovered = false
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = false
        title.stringValue = L("Vault", "Két")
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = .labelColor
        icon.image = NSImage(systemSymbolName: "key", accessibilityDescription: nil)
        icon.contentTintColor = .labelColor
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        icon.imageScaling = .scaleProportionallyDown
        let stack = NSStackView(views: [icon, title])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(hovered ? 0.42 : 0.28).setFill()
        bounds.fill()
        NSColor.white.withAlphaComponent(0.14).setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        setNeedsDisplay(bounds)
        onArm?(true)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        setNeedsDisplay(bounds)
        onArm?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onArm?(true)
        onPress?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { L("Vault", "Két") }
    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// One Vault name. A click chooses it; the light fill is the chosen state. The ring is only keyboard focus.
private final class VaultPickRow: NSView {
    let entryName: String
    private let kindId: String
    var onPick: ((String) -> Void)?
    var showsFocus = false { didSet { needsDisplay = true } }
    private let icon = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let kindField = NSTextField(labelWithString: "")
    private let mark = NSImageView()
    private var hovered = false
    private var chosen = false

    init(name: String, kind: String, kindId: String) {
        self.entryName = name
        self.kindId = kindId
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 0
        nameField.stringValue = name
        nameField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        nameField.textColor = .labelColor
        nameField.lineBreakMode = .byTruncatingTail
        nameField.maximumNumberOfLines = 1
        kindField.stringValue = kind
        kindField.font = .systemFont(ofSize: 12)
        kindField.textColor = .labelColor
        kindField.lineBreakMode = .byTruncatingTail
        kindField.maximumNumberOfLines = 1
        icon.image = NSImage(systemSymbolName: Self.symbol(kindId), accessibilityDescription: nil)
        icon.setAccessibilityElement(false)
        icon.contentTintColor = kindField.textColor
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        icon.imageScaling = .scaleProportionallyDown
        mark.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        mark.contentTintColor = NSColor(srgbRed: 0.102, green: 0.114, blue: 0.129, alpha: 1)
        mark.isHidden = true
        mark.imageScaling = .scaleProportionallyDown
        for view in [icon, nameField, kindField, mark] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        kindField.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            nameField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            kindField.leadingAnchor.constraint(greaterThanOrEqualTo: nameField.trailingAnchor, constant: 12),
            kindField.centerYAnchor.constraint(equalTo: centerYAnchor),
            mark.leadingAnchor.constraint(equalTo: kindField.trailingAnchor, constant: 10),
            mark.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
            mark.widthAnchor.constraint(equalToConstant: 16),
            mark.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        applyChrome()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        applyChrome()
    }

    override func mouseDown(with event: NSEvent) {
        chosen = true
        applyChrome()
        onPick?(entryName)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Focus ring sits inside the row so neighbouring rows are not covered.
        guard showsFocus, !chosen else { return }
        NSColor(srgbRed: 0.247, green: 0.722, blue: 0.757, alpha: 1).setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.stroke()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    private func applyChrome() {
        let ink = NSColor(srgbRed: 0.102, green: 0.114, blue: 0.129, alpha: 1)
        let text: NSColor = chosen ? ink : .labelColor
        if chosen {
            layer?.backgroundColor = NSColor(srgbRed: 0.949, green: 0.953, blue: 0.961, alpha: 1).cgColor
            mark.isHidden = false
        } else {
            layer?.backgroundColor = hovered ? NSColor.white.withAlphaComponent(0.08).cgColor : NSColor.clear.cgColor
            mark.isHidden = true
        }
        nameField.textColor = text
        kindField.textColor = text
        icon.contentTintColor = text
        needsDisplay = true
    }

    /// Same symbols as the Vault page chips: key, id card, lock, database, file, hash.
    private static func symbol(_ id: String) -> String {
        switch id {
        case "api-key": "key"
        case "token": "person.text.rectangle"
        case "password": "lock"
        case "connection": "cylinder"
        case "private-key": "doc"
        default: "number"
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { entryName }
    override func accessibilityPerformPress() -> Bool {
        onPick?(entryName)
        return true
    }
}
