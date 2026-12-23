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

    static func state(_ kind: PermKind) -> PermState {
        switch kind {
        // AX trust is the truth: reading what a button says needs it, and it is read live. (Paster also accepts the
        // post-event answer, which macOS caches for the life of the process.)
        case .accessibility: return AXIsProcessTrusted() ? .on : asked(kind) ? .off : .ask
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
        }
    }

    static func granted(_ kind: PermKind) -> Bool { state(kind) == .on }

    static var features: PermFeatures {
        let d = UserDefaults.standard
        return PermFeatures(autoPaste: d.bool(forKey: "clip.autoPaste"), autoDecode: d.bool(forKey: "clip.autoDecode"),
                            buddy: BuddySettings.on, buddyAgent: BuddySettings.agent,
                            notifyWaiting: d.bool(forKey: AppDelegate.notifyWaitingKey), notifyHealth: AppControl.notifyHealth)
    }

    /// Locked Vault keys count as one: the AI pages miss them until they are unlocked.
    static var missing: Int {
        PermRules.missing(Dictionary(uniqueKeysWithValues: PermKind.allCases.map { ($0, state($0)) }), features)
            + (lockedKeys.isEmpty ? 0 : 1)
    }

    // MARK: Asking

    private static func asked(_ kind: PermKind) -> Bool { UserDefaults.standard.bool(forKey: askedKey + kind.rawValue) }
    private static func markAsked(_ kind: PermKind) { UserDefaults.standard.set(true, forKey: askedKey + kind.rawValue) }

    /// One click on a "Grant…" button anywhere. `done` runs on the main thread once macOS has answered (or System
    /// Settings is open).
    static func request(_ kind: PermKind, done: @escaping () -> Void = {}) {
        let finish = { DispatchQueue.main.async { refresh { onChange(); done() } } }
        switch PermRules.step(state(kind)) {
        case .none:
            finish()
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
            }
        }
    }

    /// For a feature that needs a yes or no on the spot: macOS's question when it has not asked yet, never System Settings.
    @MainActor static func allowed(_ kind: PermKind, _ done: @escaping @MainActor (Bool) -> Void) {
        guard state(kind) == .ask else { return done(granted(kind)) }
        request(kind) { MainActor.assumeIsolated { done(granted(kind)) } }
    }

    static func openSettings(_ kind: PermKind) {
        let pane = switch kind {
        case .accessibility: "com.apple.preference.security?Privacy_Accessibility"
        case .screen: "com.apple.preference.security?Privacy_ScreenCapture"
        case .microphone: "com.apple.preference.security?Privacy_Microphone"
        case .speech: "com.apple.preference.security?Privacy_SpeechRecognition"
        case .notifications: "com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"
        }
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }

    nonisolated(unsafe) private static var watchers: [PermKind: Timer] = [:]
    /// The panel closes when System Settings comes forward: watch for the switch and bring the panel back.
    private static func watch(_ kind: PermKind) {
        watchers[kind]?.invalidate()
        let until = Date().addingTimeInterval(180)
        watchers[kind] = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            let finish = { t.invalidate(); watchers[kind] = nil }
            if kind == .notifications { refresh() }
            if granted(kind) { finish(); onChange(); onGranted(kind) } else if Date() > until { finish() }
        }
    }

    // MARK: Keys kept locked at launch

    /// Vault names that were not opened at launch because that would have shown Touch ID or the Keychain dialog
    /// without a click. Settings › Permissions offers one "Unlock…" for them.
    nonisolated(unsafe) static var lockedKeys: Set<String> = [] { didSet { if lockedKeys != oldValue { onChange() } } }
    nonisolated(unsafe) static var unlockKeys: () -> Void = {}

    // MARK: Page

    /// Rows for Settings › Permissions: `{id, name, state, step, usedBy}`; only the ones worth showing.
    static func page() -> [[String: Any]] {
        let f = features
        return PermKind.allCases.compactMap { kind in
            let s = state(kind)
            guard PermRules.listed(kind, s, f) else { return nil }
            return ["id": kind.rawValue, "name": kind.name, "state": s.rawValue, "step": PermRules.step(s).rawValue,
                    "usedBy": PermRules.usedBy(kind, f)]
        }
    }
}
