import AppKit

/// The cat, the robot or Archi beside the pointer (Settings › Experimental). Off until it is switched on, and nothing of it runs while it is off.
/// The pointer belongs to the whole Mac: PointerKeeper keeps the originals, PointerGuard gives them back when this app is gone.
@MainActor final class PointerPet {
    static let shared = PointerPet()
    /// What this Mac shows now, not only what was asked for.
    private(set) var on = false
    /// Why it is not on although it was asked for, in plain words.
    private(set) var problem: String?
    var onChange: () -> Void = {}

    private static let d = UserDefaults.standard
    private static var wanted: Bool { get { d.bool(forKey: "pet.on") } set { d.set(newValue, forKey: "pet.on") } }
    private static var kind: Creature.Kind { get { d.string(forKey: "pet.kind").flatMap(Creature.Kind.init) ?? .cat } set { d.set(newValue.rawValue, forKey: "pet.kind") } }
    private static var sounds: Bool { get { d.object(forKey: "pet.sounds") as? Bool ?? true } set { d.set(newValue, forKey: "pet.sounds") } }
    private static var yields: Bool { get { d.object(forKey: "pet.yields") as? Bool ?? true } set { d.set(newValue, forKey: "pet.yields") } }
    private static var folder: URL { SupportFolder.url.appendingPathComponent("Pointer", isDirectory: true) }
    /// Reduced motion: nothing runs after the pointer, so the arrow stays as it is.
    private static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private var keeper: PointerKeeper?, watch: PointerWatch?, stage: CreatureStage?, painter: CreaturePainter?, voice: CreatureVoice?
    /// Asked for, but the Mac keeps its own arrow for now.
    private var rest: PointerRest?, away = false
    private var eyes: [(NotificationCenter, NSObjectProtocol)] = []

    // MARK: On and off

    /// When the app starts: gives back what a crash may have left, then comes on if it was on.
    func begin() {
        if FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent("changed.plist").path) { _ = take(); if keeper != nil { giveBack() } }
        if Self.wanted { put() }
    }
    func set(on: Bool) { Self.wanted = on; problem = nil; away = false; rest = nil; if on { put() } else { giveBack() }; onChange() }
    /// How much may move has changed (Tools/EaseBridge.swift): one that left a Mac in trouble comes back.
    func eased() { if away, Ease.now < .least { away = false; settle() } }
    /// Another Mac's window came to the front, or left it.
    func steppedBack() { settle() }
    /// Something that decides whether it may show has changed.
    private func settle() {
        guard Self.wanted else { return }
        put(); onChange()
    }
    /// The app quits: the choice stays, the pointers go back.
    func stop() { if keeper != nil { giveBack() } }

    /// The right to change pointers. The guard of the last time may still be giving back: it needs a moment.
    private func take() -> PointerKeeper? {
        if let keeper { return keeper }
        guard let server = SystemPointers() else { problem = L("This macOS no longer has what this needs. Nothing was changed.", "macOS này không còn chức năng cần dùng. Không đổi gì cả."); return nil }
        guard let k = try? PointerKeeper(server: server, folder: Self.folder) else { problem = L("The original pointers cannot be kept on disk, so nothing was changed.", "Không giữ được hình chuột gốc trên đĩa nên không đổi gì."); return nil }
        for _ in 0..<10 { if k.claim() { keeper = k; return k }; usleep(50_000) }
        problem = L("Another copy of Dev Buddy holds the pointer.", "Một bản Dev Buddy khác đang giữ chuột.")
        return nil
    }

    /// The dot and the companion, or neither.
    private func put() {
        rest = PointerRest.now(still: Self.still, away: away, watching: StepBack.on) { if painter == nil { painter = Self.newPainter() }; return painter != nil }
        if let rest {
            giveBack()
            if rest == .cannotDraw, problem == nil { problem = L("This Mac cannot draw it, so your pointer stays as it is.", "Máy này không vẽ được nhân vật nên chuột giữ nguyên như cũ.") }
            return look()
        }
        guard let keeper = take() else { return }
        let watch = self.watch ?? PointerWatch(program: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/PointerGuard"), folder: Self.folder)
        self.watch = watch
        watch.lost = { [weak self] in
            guard let self else { return }
            self.giveBack(); self.problem = L("What gives the pointer back after a crash stopped, so it was switched off.", "Phần theo dõi để trả lại chuột không chạy được nên đã tắt."); self.onChange()
        }
        guard watch.start() else { giveBack(); problem = L("What gives the pointer back after a crash does not start, so nothing was changed.", "Phần theo dõi để trả lại chuột không chạy được nên không đổi gì."); return }
        do { try keeper.apply(PointerArt.set()) } catch { let why = words(error); giveBack(); problem = problem ?? why; return }
        on = true; problem = nil
        showStage(); look()
    }

    /// Gives the pointers back and lets go of everything, the guard too. What could not be given back stays held, to be tried again.
    private func giveBack() {
        stage?.hide(); stage = nil; painter = nil
        eyes.forEach { $0.0.removeObserver($0.1) }; eyes = []
        guard let keeper else { on = false; return }
        do { try keeper.restore() } catch { problem = words(error); return }
        on = false
        watch?.stop(); watch = nil
        self.keeper = nil   // frees the claim: the guard wakes, finds nothing to do and ends
    }

    // MARK: Who

    private func showStage() {
        guard on, stage == nil, let painter, let server = SystemPointers() else { return }
        let s = CreatureStage(server: server, painter: painter)
        s.kind = Self.kind; s.sounds = Self.sounds; s.yields = Self.yields
        s.onGone = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { guard let self, self.stage != nil, !self.away, Ease.now == .least else { return }; self.away = true; self.settle() } }
        }
        s.show(); stage = s
    }
    private static func newPainter() -> CreaturePainter? {
        Bundle.main.url(forResource: "Creature", withExtension: "metal").flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap(CreaturePainter.init)
    }
    /// `{petKind: id}`, `{petSounds: Bool}`, `{petYields: Bool}`, `{petHear: true}` from the page. False: none of these.
    func take(_ body: [String: Any]) -> Bool {
        if let k = (body["petKind"] as? String).flatMap(Creature.Kind.init) { Self.kind = k; stage?.kind = k; return true }
        if let v = body["petSounds"] as? Bool { Self.sounds = v; stage?.sounds = v; return true }
        if let v = body["petYields"] as? Bool { Self.yields = v; stage?.yields = v; return true }
        if body["petHear"] != nil { let v = voice ?? CreatureVoice(); voice = v; v.say(Self.kind); return true }
        return false
    }
    var page: [String: Any] {
        var out: [String: Any] = ["on": on || rest == .still || rest == .heavy || rest == .watching, "kind": Self.kind.rawValue, "sounds": Self.sounds, "yields": Self.yields,
                                  "kinds": [["id": "cat", "name": L("Cat", "Mèo")], ["id": "robot", "name": "Robot"], ["id": "archi", "name": "Archi"]]]
        switch rest {
        case .still: out["rest"] = L("resting, because Reduce Motion is on: your pointer stays as it is", "đang nghỉ vì máy bật Giảm chuyển động, chuột giữ nguyên như cũ")
        case .heavy: out["rest"] = L("resting while the Mac is under load: your pointer is back for now", "đang nghỉ vì máy quá tải, tạm trả lại chuột như cũ")
        case .watching: out["rest"] = L("resting while you look at another Mac", "đang nghỉ trong lúc bạn xem máy khác")
        case .cannotDraw, nil: break
        }
        if let problem { out["problem"] = problem }
        return out
    }

    // MARK: Look again

    /// After sleep, a display change or a user switch macOS may have loaded its own pointers.
    private func look() {
        guard eyes.isEmpty else { return }
        let work = NSWorkspace.shared.notificationCenter
        for (from, name) in [(work, NSWorkspace.didWakeNotification), (work, NSWorkspace.screensDidWakeNotification), (work, NSWorkspace.sessionDidBecomeActiveNotification),
                             (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)] {
            eyes.append((from, from.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { self?.lookAgain() } }
            }))
        }
        eyes.append((work, work.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.settle()
            }
        }))
    }
    private func lookAgain() {
        guard on, let keeper else { return }
        switch keeper.state() {
        case .on: break
        case .off: put()
        case .changedElsewhere:   // the person chose another pointer, as in System Settings: that wins
            Self.wanted = false; rest = nil; giveBack()
            problem = L("The pointer was changed elsewhere, as in System Settings, so this was switched off.", "Chuột vừa được đổi ở nơi khác (như Cài đặt hệ thống) nên đã tắt.")
        }
        onChange()
    }

    private func words(_ error: Error) -> String {
        switch error as? PointerKeeper.Trouble {
        case .refused, .noWayBack: L("macOS did not take the new pointer. The original is back.", "macOS không nhận con trỏ mới. Đã trả lại chuột gốc.")
        case .notGivenBack: L("The original pointer is not back yet. Switch this off again; if that does not help, log out and in.", "Chưa trả lại được chuột gốc. Tắt lại lần nữa; nếu vẫn vậy, đăng xuất rồi đăng nhập lại.")
        case .elsewhere: L("Another copy of Dev Buddy holds the pointer.", "Một bản Dev Buddy khác đang giữ chuột.")
        case .noOriginal, .notKept, nil: L("The original pointers could not be kept, so nothing was changed.", "Không giữ được hình chuột gốc nên không đổi gì.")
        }
    }
}
