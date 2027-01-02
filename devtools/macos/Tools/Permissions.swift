import AppKit
import AVFoundation
import Speech
import UserNotifications

/// The one place Dev Buddy asks macOS for a permission and reads the answer. Every feature and every page calls
/// `request` and `state` here; the rules (who needs what, the count) are in Tools/PermissionRules.swift.
///
/// A click shows macOS's own question when it has not asked yet. When it has (or for Accessibility, which has no
/// question of its own after the first time), System Settings opens at the right pane, and the app watches for the
/// switch for three minutes, then tells `onGranted`.
enum Permissions {
    /// A permission was granted while being watched: Settings › Permissions comes back to say so.
    nonisolated(unsafe) static var onGranted: (PermKind) -> Void = { _ in }
    /// Anything changed (granted, locked keys): pages read again.
    nonisolated(unsafe) static var onChange: () -> Void = {}

    // MARK: Reading

    /// Notifications are only readable asynchronously; `refresh` keeps this current.
    nonisolated(unsafe) private(set) static var notificationStatus: UNAuthorizationStatus = .notDetermined
    private static let askedKey = "permissions.asked."

    static func refresh(_ done: @escaping () -> Void = {}) {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async { notificationStatus = s.authorizationStatus; done() }
        }
    }

    /// A trial or a picture answers in place of macOS, and nothing is asked. nil in the app.
    nonisolated(unsafe) static var pretend: ((PermKind) -> PermState)?

    static func state(_ kind: PermKind) -> PermState {
        if let pretend { return pretend(kind) }
        switch kind {
        // AX trust is the truth: reading what a button says needs it, and it is read live. (Paster also accepts the
        // post-event answer, which macOS caches for the life of the process.)
        case .accessibility: return hands == .all ? .on : asked(kind) ? .off : .ask
        case .screen: return CGPreflightScreenCaptureAccess() ? .on : asked(kind) ? .off : .ask
        case .notifications:
            switch notificationStatus {
            case .notDetermined: return .ask
            case .denied: return .off
            default: return .on
            }
        case .microphone:
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: return .on
            case .notDetermined: return .ask
            default: return .off
            }
        case .speech:
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return .on
            case .notDetermined: return .ask
            default: return .off
            }
        case .automation: return finder(ask: false)
        }
    }

    /// Whether Finder may be asked what is selected. With `ask: false` macOS only answers and never shows its question;
    /// with true it may, and waits for the answer, so not on the main thread.
    private static func finder(ask: Bool) -> PermState {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        return switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) {
        case noErr: .on
        case OSStatus(errAEEventNotPermitted): .off
        default: .ask   // -1744, not asked yet; or Finder is not running and there is no answer
        }
    }

    /// Whether macOS lets Dev Buddy control every app, a few, or none. Read live.
    static var hands: AxGrant {
        if let pretend { return pretend(.accessibility) == .on ? .all : .none }
        let everywhere = everyApp.map { AXIsProcessTrustedWithOptions([$0.key: $0.value] as CFDictionary) }
        return .of(trusted: AXIsProcessTrusted(), everywhere: everywhere, post: CGPreflightPostEventAccess())
    }
    /// macOS 27.3's question "trusted for every app?" (AXUIElement.h). Looked up by name, so older SDKs still build this.
    private static let everyApp: (key: String, value: String)? = {
        func text(_ name: String) -> String? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).flatMap { $0.assumingMemoryBound(to: CFString?.self).pointee as String? }
        }
        guard let k = text("kAXTrustedCheckOptionTargetBundleIdentifier"), let v = text("kAXTrustedCheckTargetAllApplications") else { return nil }
        return (k, v)
    }()

    static func granted(_ kind: PermKind) -> Bool { state(kind) == .on }

    static var features: PermFeatures {
        let d = UserDefaults.standard
        return PermFeatures(autoPaste: d.bool(forKey: "clip.autoPaste"), autoDecode: d.bool(forKey: "clip.autoDecode"),
                            buddy: BuddySettings.on, buddyAgent: BuddySettings.agent,
                            notifyWaiting: NoticeKind.waiting.on(), notifyHealth: NoticeKind.health.on(),
                            translateKey: HotkeyPrefs.isOn(HotkeyPrefs.translate), speakKey: HotkeyPrefs.isOn(HotkeyPrefs.speak), sendKey: HotkeyPrefs.isOn(HotkeyPrefs.send))
    }

    /// Locked Vault keys count as one: the AI pages miss them until they are unlocked.
    static var missing: Int {
        PermRules.missing(features, state)
            + (lockedKeys.isEmpty ? 0 : 1)
    }

    // MARK: Asking

    /// macOS 27.3: no question and no switch, the person adds the app to a list.
    private static func adds(_ kind: PermKind) -> Bool { kind == .accessibility && AxPane.current == .override }

    private static func asked(_ kind: PermKind) -> Bool { UserDefaults.standard.bool(forKey: askedKey + kind.rawValue) }
    private static func markAsked(_ kind: PermKind) { UserDefaults.standard.set(true, forKey: askedKey + kind.rawValue) }

    /// One click on a "Grant…" button anywhere. `done` runs on the main thread once macOS has answered (or System
    /// Settings is open).
    static func request(_ kind: PermKind, done: @escaping () -> Void = {}) {
        if pretend != nil { if state(kind) != .ask { done() }; return }   // not answered yet
        let finish = { DispatchQueue.main.async { refresh { onChange(); done() } } }
        switch PermRules.step(state(kind)) {
        case .none:
            finish()
        case .ask where adds(kind), .settings where adds(kind):
            markAsked(kind); offerUnderPlus(); openSettings(kind); watch(kind); finish()
        case .settings:
            openSettings(kind); watch(kind); finish()
        case .ask:
            markAsked(kind)
            switch kind {
            case .accessibility:
                // macOS shows its question only once per app identity; System Settings is the way after that.
                if !Paster.requestPermission() { openSettings(kind); watch(kind) }
                finish()
            case .screen:
                // false also when macOS asked before and shows nothing now: then only System Settings helps.
                if !CGRequestScreenCaptureAccess() { openSettings(kind); watch(kind) }
                finish()
            case .notifications:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in finish() }
            case .microphone:
                AVCaptureDevice.requestAccess(for: .audio) { _ in finish() }
            case .speech:
                SFSpeechRecognizer.requestAuthorization { _ in finish() }
            case .automation:
                DispatchQueue.global(qos: .userInitiated).async { _ = finder(ask: true); finish() }
            }
        }
    }

    /// macOS 27.3 shows nothing when it is asked. It lists the app under + › "Recently Requested" for some minutes, so the
    /// card asks again while somebody is still at it.
    static func offerUnderPlus() {
        guard pretend == nil else { return }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        _ = CGRequestPostEventAccess()   // the one that also works when a few apps are allowed already
    }

    /// For a feature that needs a yes or no on the spot: macOS's question when it has not asked yet, never System Settings.
    @MainActor static func allowed(_ kind: PermKind, _ done: @escaping @MainActor (Bool) -> Void) {
        guard state(kind) == .ask else { return done(granted(kind)) }
        request(kind) { MainActor.assumeIsolated { done(granted(kind)) } }
    }

    // MARK: A grant that no longer counts

    /// macOS ties Accessibility to the app's signature: after a change of signature the switch still looks on, and does
    /// nothing. The signature it was granted to is noted while it works, so the card can tell this from "never allowed".
    private static let madeForKey = "permissions.madeFor"
    private static let signature: String? = {
        var me: SecCode?, still: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &still) == errSecSuccess, let still,
              SecCodeCopyDesignatedRequirement(still, [], &rule) == errSecSuccess, let rule,
              SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return nil }
        return text as String?
    }()

    static func noteGrant() {
        guard pretend == nil, hands == .all, let signature else { return }
        UserDefaults.standard.set(signature, forKey: madeForKey)
    }

    static func how(_ kind: PermKind) -> PermHow {
        let s = state(kind)
        let old = kind == .accessibility && PermAsk.stale(madeFor: UserDefaults.standard.string(forKey: madeForKey), now: signature, on: s == .on)
        return PermAsk.how(kind, s, stale: old, few: kind == .accessibility && hands == .few)
    }

    /// Clears this app's own old line in Accessibility, so that macOS asks afresh. Only on the person's press. Never from macOS
    /// 27.3 on: it no longer asks, so clearing could only take away what still works; the card has them use − and + instead.
    static func startOver(done: @escaping () -> Void) {
        guard pretend == nil, AxPane.current != .override, let me = Bundle.main.bundleIdentifier else { return done() }
        DispatchQueue.global(qos: .userInitiated).async {
            AppControl.exec("/usr/bin/tccutil", ["reset", "Accessibility", me])
            DispatchQueue.main.async {
                UserDefaults.standard.removeObject(forKey: madeForKey)
                UserDefaults.standard.removeObject(forKey: askedKey + PermKind.accessibility.rawValue)
                request(.accessibility, done: done)
            }
        }
    }

    static func openSettings(_ kind: PermKind) {
        let pane = switch kind {
        case .accessibility: "com.apple.preference.security?Privacy_Accessibility"   // on 27.3 this opens System & App Protection Override
        case .screen: "com.apple.preference.security?Privacy_ScreenCapture"
        case .microphone: "com.apple.preference.security?Privacy_Microphone"
        case .speech: "com.apple.preference.security?Privacy_SpeechRecognition"
        case .automation: "com.apple.preference.security?Privacy_Automation"
        case .notifications: "com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"
        }
        openPane(pane)
    }

    /// The links under the list: where a permission is taken back, and the local network, which macOS lets no app read.
    static func openPrivacy(localNetwork: Bool) {
        openPane("com.apple.preference.security?Privacy" + (localNetwork ? "_LocalNetwork" : ""))
    }

    private static func openPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }

    nonisolated(unsafe) private static var watchers: [PermKind: Timer] = [:]
    /// Somebody is at a switch in System Settings for one of them.
    static var isWaiting: Bool { !watchers.isEmpty }
    /// The panel closes when System Settings comes forward: watch for the switch and bring the panel back.
    private static func watch(_ kind: PermKind) {
        watchers[kind]?.invalidate()
        let until = Date().addingTimeInterval(kind == .accessibility && AxPane.current == .override ? 600 : 180)
        watchers[kind] = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            let finish = { t.invalidate(); watchers[kind] = nil }
            if kind == .notifications { refresh() }
            if granted(kind) { finish(); noteGrant(); onChange(); onGranted(kind) } else if Date() > until { finish() }
        }
    }

    // MARK: Keys kept locked at launch

    /// Vault names that were not opened at launch because that would have shown Touch ID or the Keychain dialog
    /// without a click. Settings › Permissions offers one "Unlock…" for them.
    nonisolated(unsafe) static var lockedKeys: Set<String> = [] { didSet { if lockedKeys != oldValue { onChange() } } }
    nonisolated(unsafe) static var unlockKeys: () -> Void = {}

    // MARK: Page

    /// Groups for Settings › Permissions: `{id, name, about, rows: [{id, name, state, step, needed, uses}]}`. A group
    /// without rows is one that nothing needs yet.
    static func page() -> [[String: Any]] {
        let f = features
        let few = hands == .few
        return PermRules.page(f, state).map { g, rows in
            ["id": g.rawValue, "name": g.name, "about": g.about, "rows": rows.map { kind, s in
                ["id": kind.rawValue, "name": kind.name, "state": s.rawValue, "step": PermRules.step(s, kind).rawValue, "few": kind == .accessibility && few,
                 "needed": !PermRules.usedBy(kind, f).isEmpty, "uses": PermRules.uses(kind, s, f)] as [String: Any]
            }]
        }
    }
}
