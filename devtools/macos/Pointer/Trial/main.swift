import AppKit
import SwiftUI

// "Dev Buddy Pointer Trial": tries a pointer with a living animal beside it before anything goes into Dev Buddy.
// Off when it opens. Its own bundle id, folder and version; Dev Buddy is never touched.
//   --check KIND DIR [SECONDS]   for measuring only: puts one look on for half a second or SECONDS, saves pictures
//                                         of the window to DIR, gives back and quits

extension Creature.Kind {
    var title: String { self == .octopus ? "Bạch Tuộc" : "Mèo Mướp" }
}

@MainActor final class Trial: ObservableObject {
    enum Mark { case plain, good, wait, bad }
    @Published private(set) var look: Creature.Kind?
    @Published private(set) var line = "Đang tắt. Chuột là chuột gốc của máy."
    @Published private(set) var mark = Mark.plain
    @Published private(set) var usable = false
    /// Whether the animal lives beside the pointer. Off: only the pointers in its colours.
    @Published var follows = true { didSet { if let look { live(look) } } }
    let painter = (Bundle.main.url(forResource: "Creature", withExtension: "metal")).flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap(CreaturePainter.init)
    private var stage: CreatureStage?

    private var keeper: PointerKeeper?, watch: PointerWatch?
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Dev Buddy Pointer Trial")

    init() {
        guard let server = SystemPointers() else {
            say("macOS này không còn chức năng cần dùng (\(SystemPointers.missing.joined(separator: ", "))). Không đổi gì cả.", .bad); return
        }
        guard let keeper = try? PointerKeeper(server: server, folder: Self.folder) else { say("Không tạo được thư mục để giữ hình chuột gốc. Không đổi gì cả.", .bad); return }
        guard keeper.claim() else { say("Một bản khác đang mở, hãy dùng cửa sổ của bản đó.", .bad); return }
        self.keeper = keeper
        if let painter { stage = CreatureStage(server: server, painter: painter) }
        do { if try !keeper.restore().isEmpty { say("Lần trước app dừng đột ngột. Đã trả lại chuột gốc.", .good) } } catch { say(words(error), .bad) }
        let watch = PointerWatch(program: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/PointerGuard"), folder: Self.folder)
        watch.lost = { [weak self] in self?.giveBack(because: "Phần canh trả chuột không chạy được nên đã trả lại chuột gốc.") }
        self.watch = watch
        usable = true
        // After sleep, a display change or a user switch macOS may have loaded its own pointers: look again a moment later.
        let center = NSWorkspace.shared.notificationCenter
        for (from, name) in [(center, NSWorkspace.didWakeNotification), (center, NSWorkspace.screensDidWakeNotification), (center, NSWorkspace.sessionDidBecomeActiveNotification),
                             (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification), (NotificationCenter.default, NSApplication.didBecomeActiveNotification)] {
            from.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let what = note.name.rawValue
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { self?.lookAgain(what) } }
            }
        }
    }

    func put(_ next: Creature.Kind) {
        guard let keeper, let watch else { return }
        guard watch.start() else { say("Phần canh trả chuột không chạy được nên không đổi gì.", .bad); return }
        do {
            try keeper.apply(PointerArt.set(next))
            look = next
            live(next)
            say("Đang bật \(next.title). macOS đã nhận đủ \(PointerRole.allCases.count) con trỏ, đọc lại đúng." + (stage == nil ? " Máy không vẽ được con vật." : ""), .good)
        } catch { look = nil; stage?.hide(); say(words(error), .bad) }
    }
    private func live(_ kind: Creature.Kind) { if follows { stage?.show(kind) } else { stage?.hide() } }
    func tryWaiting() { stage?.pretendWaiting(5); for i in 0..<20 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.25) { [weak self] in if self?.look != nil { SystemPointers()?.show(4) } } } }
    var drawn: Int { stage?.drawn ?? 0 }

    func giveBack(because: String? = nil) {
        stage?.hide()
        guard let keeper else { return }
        do {
            let back = try keeper.restore()
            look = nil
            say(because ?? (back.isEmpty ? "Đang tắt. Chuột là chuột gốc của máy." : "Đã trả lại chuột gốc, đọc lại đúng như trước khi đổi."), because == nil ? .good : .wait)
        } catch { say(words(error), .bad) }
    }

    private func lookAgain(_ what: String) {
        guard let keeper, let look else { return }
        let state = keeper.state()
        note("\(what): \(state)")
        switch state {
        case .on: break
        case .off: put(look)
        case .changedElsewhere: giveBack(because: "Chuột vừa được đổi ở nơi khác (như Cài đặt hệ thống) nên bản thử đã tắt.")
        }
    }

    private func words(_ error: Error) -> String {
        switch error as? PointerKeeper.Trouble {
        case .refused(let name): "macOS không nhận \(name). Đã trả lại chuột gốc."
        case .noOriginal(let name): "Không giữ được hình gốc của \(name) nên không đổi gì."
        case .noWayBack(let name): "macOS không nhận lại hình gốc của \(name), nên không đổi gì."
        case .notKept: "Không ghi được hình gốc ra đĩa nên không đổi gì."
        case .notGivenBack(let name): "Chưa trả lại được \(name). Bấm lại nút trả chuột; nếu vẫn vậy, đăng xuất rồi đăng nhập lại là về gốc."
        case .elsewhere: "Một bản khác đang giữ chuột."
        case nil: "Có lỗi: \(error.localizedDescription)"
        }
    }
    private func say(_ text: String, _ mark: Mark) { line = text; self.mark = mark; note(text) }
    /// Kept so that it can be told later what happened after sleep or a display change.
    private func note(_ text: String) {
        let file = Self.folder.appendingPathComponent("log.txt"), row = Data("\(Date().formatted(.iso8601)) \(text)\n".utf8)
        if let h = try? FileHandle(forWritingTo: file) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: row) } else { try? row.write(to: file) }
    }
}

// MARK: Window

struct LookCard: View {
    let look: Creature.Kind, on: Bool, usable: Bool, painter: CreaturePainter?, choose: () -> Void
    /// The animal as it sits by the pointer.
    private var portrait: CGImage? {
        var c = Creature(look, at: .zero)
        for _ in 0..<100 { c.step(1 / 60, .init(at: .zero)) }
        return painter?.picture(c, scale: 4)?.cropping(to: CGRect(x: 300, y: 360, width: 480, height: 340))
    }
    var body: some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                Group { if let i = portrait { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity) } }
                HStack(spacing: 5) { if on { Image(systemName: "checkmark.circle.fill") }; Text(look.title).fontWeight(.medium) }
            }
            .padding(10)
            .background(Color.primary.opacity(on ? 0.1 : 0.04), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: on ? 2 : 1))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain).disabled(!usable).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct TryArea: View {
    @State private var text = "Rê vào đây: con trỏ soạn chữ vẫn như cũ"
    @State private var hits = 0
    private func ground(_ title: String, _ back: Color, _ ink: Color) -> some View {
        Text(title).font(.callout).foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 72).background(back, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.15)))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) { ground("Nền sáng", .white, .black.opacity(0.7)); ground("Nền tối", Color(white: 0.11), .white.opacity(0.8)) }
            TextField("", text: $text).textFieldStyle(.roundedBorder).accessibilityLabel("Ô thử soạn chữ")
            HStack {
                Button { hits += 1 } label: { Text("Liên kết thử: rê vào để thấy bàn tay").underline().foregroundStyle(Color.accentColor) }.buttonStyle(.plain).pointerStyle(.link)
                Spacer()
                Text("Bấm trúng: \(hits)").foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

struct TrialView: View {
    @ObservedObject var trial: Trial
    private var icon: (String, Color) {
        switch trial.mark {
        case .plain: ("circle", .secondary); case .good: ("checkmark.circle.fill", .green)
        case .wait: ("exclamationmark.circle.fill", .orange); case .bad: ("xmark.octagon.fill", .red)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) { ForEach(Creature.Kind.allCases, id: \.self) { l in LookCard(look: l, on: trial.look == l, usable: trial.usable, painter: trial.painter) { trial.put(l) } } }
            HStack {
                Toggle("Con vật đi theo chuột", isOn: $trial.follows).disabled(!trial.usable)
                Spacer()
                Button("Thử lúc chờ") { trial.tryWaiting() }.controlSize(.large).disabled(trial.look == nil).help("Giả làm máy đang bận trong 5 giây")
                Button("Trả lại chuột gốc") { trial.giveBack() }.keyboardShortcut(.cancelAction).controlSize(.large).disabled(!trial.usable)
                    .help("Phím Esc cũng được")
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: icon.0).foregroundStyle(icon.1); Text(trial.line).fixedSize(horizontal: false, vertical: true) }
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            Divider()
            TryArea()
            Text("Bấm, giữ kéo, để yên 9 giây (ngủ) và 25 giây (ẩn đi) để xem con vật phản ứng. Trên ô chữ nó tự mờ.\nĐóng cửa sổ là chuột về như cũ. Nếu có gì lạ, đăng xuất rồi đăng nhập lại là máy tự về gốc.\nBản thử \(Bundle.main.infoDictionary?["TrialVersion"] as? String ?? "?")")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(width: 520)
    }
}

// MARK: App

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let trial = Trial()
    private var window: NSWindow!, signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_: Notification) {
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu()
        sub.addItem(withTitle: "Thoát và trả lại chuột gốc", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.submenu = sub; menu.addItem(item); NSApp.mainMenu = menu
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Dev Buddy Pointer Trial (bản thử)"
        window.contentView = NSHostingView(rootView: TrialView(trial: trial))
        window.setContentSize(window.contentView!.fittingSize); window.center(); window.isReleasedWhenClosed = false
        for s in [SIGTERM, SIGINT, SIGHUP] {
            signal(s, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: s, queue: .main)
            source.setEventHandler { [trial] in MainActor.assumeIsolated { trial.giveBack() }; exit(0) }
            source.resume(); signals.append(source)
        }
        let a = CommandLine.arguments
        if a.count >= 4, a[1] == "--check", let look = Creature.Kind(rawValue: a[2]) { check(look, a[3], a.count > 4 ? Double(a[4]) ?? 0.5 : 0.5); return }
        window.makeKeyAndOrderFront(nil); NSApp.activate()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
    func applicationWillTerminate(_: Notification) { trial.giveBack() }

    private func check(_ look: Creature.Kind, _ folder: String, _ seconds: Double) {
        func shot(_ name: String) {
            guard let v = window.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.layoutSubtreeIfNeeded(); v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
            print(name, trial.mark, trial.line)
        }
        window.orderBack(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            shot("window-off"); trial.put(look); fflush(stdout)
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in
                shot("window-on"); print("drawn", trial.drawn); trial.giveBack()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { shot("window-back"); NSApp.terminate(nil) }
            }
        }
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
