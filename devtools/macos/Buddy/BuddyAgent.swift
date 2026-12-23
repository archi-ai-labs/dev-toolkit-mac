import CoreGraphics
import Foundation

// Runs one approved task: look, decide, act, check. No AppKit and no network here, so every rule is tested with fakes.

/// The right to take screenshots. Only an approved task makes one, and it works only while that task is running:
/// not before approval, not while it waits for an answer, not after it ends.
final class AgentPermit {
    fileprivate(set) var live = false
    fileprivate init() {}
}

struct AgentShot {
    var png: Data
    var map: ScreenMap
}

struct AgentProblem: Error, Equatable { var text: String }

/// What touches the Mac. `capture` is the only way to a picture of the screen, and it needs the permit.
@MainActor protocol AgentHands: AnyObject {
    func capture(_ permit: AgentPermit) async throws -> AgentShot
    func pointer() -> CGPoint
    func targets(_ action: AgentAction) async -> [AgentTarget]
    /// The app a name stands for. nil: not on this Mac.
    func find(app: String) -> AgentTarget?
    /// Throws HandsOff when the person takes over halfway.
    func perform(_ action: AgentAction) async throws
    var touch: UserTouch { get }
    /// The apps the task may use, each time the list changes. Hands that work beside the person look only at these.
    func working(in apps: [String])
    /// Told to the model with the plan: how these hands see and act. nil: the whole screen, the real mouse and keyboard.
    var note: String? { get }
}

extension AgentHands {
    func working(in apps: [String]) {}
    var note: String? { nil }
}

/// What the person allowed for good ("Always allow"): a button in an app, or an app outside the plan.
protocol AgentMemory: AnyObject {
    func knows(_ key: String) -> Bool
    func keep(_ key: String)
}

/// Kept for the life of the object only; the app keeps them in its settings.
final class PlainMemory: AgentMemory {
    private(set) var keys = Set<String>()
    func knows(_ key: String) -> Bool { keys.contains(key) }
    func keep(_ key: String) { keys.insert(key) }
}

@MainActor protocol AgentBrain: AnyObject {
    func next(_ messages: [[String: Any]], within seconds: Double) async throws -> AgentReply
}

@MainActor final class AgentRun {
    static let maxActions = 30
    static let maxSeconds = 300.0
    static var maxMinutes: Int { Int(maxSeconds / 60) }
    static let maxFailures = 2
    /// Looking again and again without acting leads nowhere.
    static let maxTurns = 80

    enum Ask: Equatable {
        case action(what: String, why: String)      // yes: this one time
        case app(String)                            // yes: for the rest of the task
        case blocked(String)                        // yes: the person has handled it, go on
        case failed(step: String, why: String)      // yes: try again
        case touched                                // the person used the mouse or keyboard; yes: go on
        case plan(AgentPlan, why: String)           // yes: the new plan replaces the old one
        case question(String)                       // answered in words
    }
    enum Answer: Equatable { case yes, always, no, text(String) }
    enum End: Equatable { case done(String), stopped, limit(String), failed(String) }
    enum State: Equatable { case ready, running, waiting(Ask), ended(End) }

    let task: String
    private(set) var plan: AgentPlan
    private(set) var step = 0                       // index of the step being worked on
    private(set) var actions = 0
    private(set) var state = State.ready { didSet { if state != oldValue { onChange() } } }
    private(set) var now = ""                       // the last thing done, for the status line
    var onChange: () -> Void = {}

    private let brain: AgentBrain, clock: () -> Double
    private(set) var hands: AgentHands
    private let permit = AgentPermit()
    private var messages: [[String: Any]] = []
    private var map: ScreenMap?
    private var checked = false                     // a picture was taken after the last action
    private var failures = 0
    private var spent = 0.0, since = 0.0
    private var waiter: CheckedContinuation<Answer?, Never>?
    private var stopping = false
    private var work: Task<Void, Never>?

    private let memory: AgentMemory
    /// The question on screen may be answered "Always allow".
    private(set) var remembers = false

    init(task: String, plan: AgentPlan, brain: AgentBrain, hands: AgentHands, memory: AgentMemory = PlainMemory(),
         clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.task = task; self.plan = plan; self.brain = brain; self.hands = hands; self.memory = memory; self.clock = clock
    }

    /// What an "Always allow" would stand for. nil: asked every time. Typed words, anything heavy (send, delete, buy)
    /// and anything unnamed are never remembered.
    static func key(for action: AgentAction, _ targets: [AgentTarget]) -> String? {
        let kind: String
        switch action {
        case .click(_, let b, let n, let m): kind = "click \(b.rawValue) \(n) " + m.map(\.rawValue).sorted().joined(separator: "+")
        case .drag: kind = "drag"
        case .key(let k, _): kind = "key " + k.label
        default: return nil
        }
        guard !targets.isEmpty, targets.allSatisfy({ t in
            t.readable && !t.label.isEmpty && !t.secure && !t.own && !t.bundle.isEmpty && !AgentGuard.heavy(t.label) && !AgentGuard.heavy(t.defaultButton)
        }) else { return nil }
        return "do|" + kind + "|" + targets.map { "\($0.bundle)|\($0.role)|\($0.label)" }.joined(separator: "|")
    }

    /// Working time only: the clock stands still while the person reads a question.
    var seconds: Double { spent + (state == .running ? clock() - since : 0) }

    /// Why a plan may not even be offered: an app that is off limits or missing.
    static func problem(with plan: AgentPlan, hands: AgentHands) -> String? {
        for name in plan.apps {
            guard let t = hands.find(app: name) else { return L("I can't find the app “\(name)” on this Mac.", "Không tìm thấy app “\(name)” trên máy này.") }
            if t.own || AgentGuard.neverApps.contains(t.bundle.lowercased()) {
                return L("\(t.app) is off limits for me, so I can't take this task.", "\(t.app) nằm ngoài phạm vi tôi được đụng vào, nên tôi không nhận việc này.")
            }
        }
        return nil
    }

    // MARK: The person's side

    /// Other hands for the same plan (Twin), only before the approval.
    func use(_ h: AgentHands) { if state == .ready, work == nil { hands = h } }

    /// The one approval. Everything before this call is words only.
    func approve() {
        guard state == .ready, work == nil else { return }
        work = Task { await self.run() }
    }

    /// Waits for the end; used by tests.
    func finished() async { await work?.value }

    func answer(_ a: Answer) {
        guard case .waiting = state, let w = waiter else { return }
        waiter = nil
        w.resume(returning: a)
    }

    func stop() {
        guard !stopping else { return }
        if case .ended = state { return }
        stopping = true
        permit.live = false
        if work == nil { state = .ended(.stopped); return }
        work?.cancel()
        waiter?.resume(returning: nil); waiter = nil
    }

    // MARK: The loop

    private struct Halt: Error { var end: End }

    private func run() async {
        var end = End.stopped
        if !stopping {
            since = clock(); permit.live = true; state = .running
            do { try await loop() }
            catch let h as Halt { end = h.end }
            catch let p as AgentProblem { end = .failed(p.text) }
            catch { end = .failed(error.localizedDescription) }
            spent = seconds
        }
        permit.live = false
        state = .ended(stopping ? .stopped : end)
    }

    private func guardLimits() throws {
        if stopping || Task.isCancelled { throw Halt(end: .stopped) }
        if seconds >= Self.maxSeconds { throw Halt(end: .limit(L("Stopped: \(Self.maxMinutes) minutes are up.", "Đã dừng: hết \(Self.maxMinutes) phút."))) }
    }

    private func loop() async throws {
        hands.working(in: plan.apps)
        messages = [AgentAPI.opening(task: task, plan: plan, note: hands.note)]
        var idle = 0
        for _ in 0..<Self.maxTurns {
            try guardLimits()
            let reply: AgentReply
            do { reply = try await brain.next(messages, within: Self.maxSeconds - seconds) } catch { try guardLimits(); throw error }
            try guardLimits()
            if reply.stop == "refusal" { throw Halt(end: .failed(L("Claude declined to go on with this task.", "Claude từ chối làm tiếp việc này."))) }
            if reply.stop == "max_tokens" { throw Halt(end: .failed(L("The answer was cut off, so I stopped to be safe.", "Câu trả lời bị cắt giữa chừng nên tôi dừng cho an toàn."))) }
            if !reply.content.isEmpty { messages.append(["role": "assistant", "content": reply.content]) }
            let calls = reply.calls
            if calls.isEmpty {
                idle += 1
                if idle >= 2 { throw Halt(end: .failed(L("I got stuck and stopped.", "Tôi bị kẹt nên đã dừng."))) }
                messages.append(["role": "user", "content": "Go on with a tool call. If every step is done, call finish. If you need something, call ask_user."])
                continue
            }
            idle = 0
            var results: [[String: Any]] = [], broken = false, moved = false
            for call in calls {
                if broken { results.append(Self.result(call, Self.skipped, error: true)); continue }
                let before = actions
                let r = try await carry(call)
                results.append(r)
                broken = r["is_error"] != nil
                moved = moved || actions > before || call.name == "wait"
            }
            if moved, !checked {
                try guardLimits()
                let shot = try await look()
                // The documented place is the last result; a failed result may hold text only, so then the picture follows it.
                if let last = results.last, last["is_error"] == nil, let text = last["content"] as? String {
                    results[results.count - 1]["content"] = [["type": "text", "text": text], Self.image(shot)]
                } else {
                    results.append(["type": "text", "text": "The screen now:"])
                    results.append(Self.image(shot))
                }
            }
            messages.append(["role": "user", "content": results])
        }
        throw Halt(end: .limit(L("Stopped: too many rounds without finishing.", "Đã dừng: thử quá nhiều lượt mà chưa xong.")))
    }

    static let skipped = "Not executed: an earlier computer action in this turn failed."

    private static func result(_ c: AgentReply.Call, _ content: Any, error: Bool = false) -> [String: Any] {
        var r: [String: Any] = ["type": "tool_result", "tool_use_id": c.id, "content": content]
        if let t = c.toolset { r["toolset_name"] = t }
        if error { r["is_error"] = true }
        return r
    }

    private static func image(_ s: AgentShot) -> [String: Any] {
        ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": s.png.base64EncodedString()]]
    }

    private func look() async throws -> AgentShot {
        _ = try await letGo()                       // what the person is doing now is not part of the task
        let shot = try await hands.capture(permit)
        map = shot.map; checked = true
        return shot
    }

    /// Pauses the task, the clock and the right to look at the screen until the person answers.
    private func ask(_ a: Ask, remember key: String? = nil) async throws -> Answer {
        try guardLimits()
        spent = seconds; permit.live = false
        remembers = key != nil
        let raw: Answer? = await withCheckedContinuation { waiter = $0; state = .waiting(a) }
        remembers = false
        guard var got = raw, !stopping else { throw Halt(end: .stopped) }
        if got == .always { if let key { memory.keep(key) }; got = .yes }
        since = clock(); permit.live = true; state = .running
        checked = false                             // anything may have changed meanwhile
        hands.touch.clear()
        return got
    }

    private static let touchedNote = "The user was using the Mac, so this was not done or only partly done. Take a screenshot and go on from what you see."

    /// The person comes first. True: they clicked or typed, were asked, and said to go on.
    private func letGo() async throws -> Bool {
        while hands.touch.moving, !hands.touch.used {
            try guardLimits()
            try await Task.sleep(for: .milliseconds(100))
        }
        guard hands.touch.used else { return false }
        guard try await ask(.touched) == .yes else { throw Halt(end: .stopped) }
        return true
    }

    private func carry(_ c: AgentReply.Call) async throws -> [String: Any] {
        func fail(_ s: String) -> [String: Any] { Self.result(c, s, error: true) }
        func text(_ k: String) -> String { (c.input[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        if c.toolset == nil {
            switch c.name {
            case "step_done":
                guard step < plan.steps.count else { return fail("All steps are already done. Call finish.") }
                guard (c.input["step"] as? NSNumber)?.intValue == step + 1 else { return fail("The current step is \(step + 1).") }
                guard checked else { return fail("Take a screenshot and check the result first.") }
                step += 1; failures = 0; onChange()
                return Self.result(c, step < plan.steps.count ? "Go on with step \(step + 1)." : "All steps are done. Call finish.")
            case "step_failed":
                return try await failed(c, why: text("why"))
            case "revise_plan":
                let new = AgentPlan(steps: AgentAPI.clean(c.input["steps"]), apps: AgentAPI.clean(c.input["apps"]))
                guard !new.steps.isEmpty, new.steps.count <= AgentPlan.maxSteps, !new.apps.isEmpty else { return fail("Give 1 to \(AgentPlan.maxSteps) steps and the apps they need.") }
                if let why = Self.problem(with: new, hands: hands) { return fail(why) }
                guard try await ask(.plan(new, why: text("why"))) == .yes else { throw Halt(end: .stopped) }
                plan = new; step = 0; failures = 0; hands.working(in: plan.apps); onChange()
                return Self.result(c, "The user approved the new plan. Start with step 1. Take a screenshot first.")
            case "ask_user":
                guard !text("question").isEmpty else { return fail("The question is empty.") }
                let said = switch try await ask(.question(text("question"))) { case .yes, .always: "Yes"; case .no: "No"; case .text(let t): t }
                return Self.result(c, "The user answered: \(said)\nThis does not widen the approved plan.")
            case "finish":
                guard step >= plan.steps.count else { return fail("Step \(step + 1) is not done yet.") }
                throw Halt(end: .done(text("summary")))
            case "open_app":
                guard let t = hands.find(app: text("name")) else { return fail("No app with this name on this Mac.") }
                return try await act(.openApp(t.app), c, known: [t])
            default:
                return fail("Unknown tool.")
            }
        }
        let action: AgentAction
        do { action = try AgentAction.read(c.name, c.input, map: map, pointer: hands.pointer()) } catch let b as BadCall { return try await failed(c, why: b.why) }
        switch action {
        case .look: return Self.result(c, [Self.image(try await look())])
        case .wait(let s):
            try await hands.perform(.wait(min(s, max(0, Self.maxSeconds - seconds)))); checked = false
            return Self.result(c, "OK")
        default: return try await act(action, c, known: nil)
        }
    }

    private func act(_ action: AgentAction, _ c: AgentReply.Call, known: [AgentTarget]?) async throws -> [String: Any] {
        try guardLimits()
        if actions >= Self.maxActions { throw Halt(end: .limit(L("Stopped: all \(Self.maxActions) actions are used.", "Đã dừng: đã dùng hết \(Self.maxActions) thao tác."))) }
        if try await letGo() { return Self.result(c, Self.touchedNote, error: true) }
        // Nothing is pressed blind: the model has to have seen the screen as it is now.
        guard known != nil || checked else { return Self.result(c, "Take a screenshot first.", error: true) }
        func read() async -> [AgentTarget] { if let known { known } else { await hands.targets(action) } }

        let targets = await read(), verdict = AgentGuard.check(action, targets: targets, apps: plan.apps)
        switch verdict {
        case .go: break
        case .tell(let why): return Self.result(c, why, error: true)
        case .never(let why):
            let a = try await ask(.blocked(why))
            return Self.result(c, "Blocked by a fixed rule: \(why) " + (a == .yes ? "The user may have done this part by hand. Take a screenshot to see." : "The user said no. Do not try it again."), error: true)
        case .ask(let why):
            let key = Self.key(for: action, targets)
            if let key, memory.knows(key) { break }
            guard try await ask(.action(what: action.label, why: why), remember: key) == .yes else {
                return Self.result(c, "The user did not allow this action. Find another way within the plan, or call ask_user.", error: true)
            }
        case .newApp(let name):
            guard let t = targets.first(where: { !AgentGuard.approved($0, apps: plan.apps) }), !t.app.isEmpty else { return Self.result(c, "This is not one of the approved apps.", error: true) }
            let key = t.bundle.isEmpty ? nil : "app|" + t.bundle
            if !(key.map(memory.knows) ?? false) {
                guard try await ask(.app(name), remember: key) == .yes else { return Self.result(c, "The user did not allow \(name). Stay in the approved apps.", error: true) }
            }
            plan.apps.append(t.app); hands.working(in: plan.apps)
        }
        if verdict != .go {
            // The yes was for what was there when it was asked. Look again before pressing.
            let current = await read(), second = AgentGuard.check(action, targets: current, apps: plan.apps)
            guard current == targets, second == .go || second == verdict else {
                return Self.result(c, "The screen changed while the user was answering, or this needs its own approval. Take a screenshot and try again.", error: true)
            }
        }
        if try await letGo() { return Self.result(c, Self.touchedNote, error: true) }
        try guardLimits()
        actions += 1; checked = false; now = action.label; onChange()
        do { try await hands.perform(action) }
        catch let p as AgentProblem { return try await failed(c, why: p.text) }
        catch is HandsOff {
            guard try await ask(.touched) == .yes else { throw Halt(end: .stopped) }
            return Self.result(c, Self.touchedNote, error: true)
        }
        return Self.result(c, "OK")
    }

    private func failed(_ c: AgentReply.Call, why: String) async throws -> [String: Any] {
        failures += 1
        if failures >= Self.maxFailures {
            guard try await ask(.failed(step: step < plan.steps.count ? plan.steps[step] : "", why: why)) == .yes else { throw Halt(end: .stopped) }
            failures = 0
            return Self.result(c, "\(why)\nThis step failed twice. The user said to try again: take a screenshot and try another way.", error: true)
        }
        return Self.result(c, "\(why)\nTry once more in another way.", error: true)
    }
}
