import AppKit

// The lookups behind BuddyTools: each reads what Dev Buddy already reads, and only reads.
// Left out on purpose: command lines and working folders (they can hold tokens and private paths; only the git project's
// name and branch are told), the clipboard history and the Vault.

@MainActor enum BuddyLookup {
    /// Runs one checked call. `status`: the Mac's readings in words, as the chat already tells them.
    static func run(_ call: ToolCall, status: () -> String) async -> (text: String, error: Bool) {
        switch call {
        case .status: return (status(), false)
        case .ports: return (await Task.detached(priority: .userInitiated) { ports() }.value, false)
        case .processes(let m): return await Task.detached(priority: .userInitiated) { processes(byMemory: m) }.value
        case .network: return (await Task.detached(priority: .userInitiated) { network() }.value, false)
        case .disk:
            guard let d = SystemSampler.disk() else { return ("The disk could not be read.", true) }
            return ("Startup disk \(d.name): \(Fmt.bytes(Double(d.total))) in all, \(Fmt.bytes(Double(d.used))) used (\(Int(d.usedPercent.rounded()))%), \(Fmt.bytes(Double(d.free))) free.", false)
        case .apps: return (apps(), false)
        case .files(let words): return await Task.detached(priority: .userInitiated) { files(words) }.value
        case .offer(let o):
            if case .failed(let why) = check(o) { return (why, true) }
            return ("A button \"\(o.label)\" (\(o.shows)) is shown under your answer. Nothing has happened: the user decides.", false)
        case .task: return ("Handed to Dev Buddy, which shows the user a plan to approve.", false)
        }
    }

    nonisolated static func ports() -> String {
        let list = Ports.list().filter { !$0.system }.sorted { $0.port < $1.port }
        guard !list.isEmpty else { return "No server is listening on a TCP port, apart from macOS's own." }
        return list.prefix(25).map { p -> String in
            let i = p.info, advice = PortAdvice.assess(p.facts)
            var s = ":\(p.port) \(p.name) (pid \(p.pid))"
            if let a = i.app { s += ", started from \(a)" }
            if let r = i.repo { s += ", project \(r)" + (i.branch.map { " on branch \($0)" } ?? "") }
            s += p.local ? ", this Mac only" : ", reachable from the network"
            if let u = i.uptime { s += ", up " + (u < 3600 ? "\(u / 60) min" : u < 172_800 ? "\(u / 3600) h" : "\(u / 86_400) days") }
            if i.connections > 0 { s += ", \(i.connections) client(s) connected" }
            if let c = i.cpu { s += String(format: ", CPU %.0f%%", c) }
            if let kb = i.rssKB { s += ", memory \(Fmt.bytes(Double(kb) * 1024))" }
            s += ". Dev Buddy: \(advice.level.rawValue)" + (advice.reasons.isEmpty ? "" : " (" + advice.reasons.prefix(2).joined(separator: "; ") + ")")
            if advice.stoppable { s += "; can be stopped from Dev Buddy › Ports" }
            return BuddyMind.clean(s, 400)
        }.joined(separator: "\n")
    }

    /// The busiest processes, by name only: no arguments. nil: the list could not be read.
    nonisolated static func busiest(byMemory: Bool) -> [(pid: Int, cpu: Double, kb: Int, name: String)]? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        let rows = String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line -> (pid: Int, cpu: Double, kb: Int, name: String)? in
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard f.count == 4, let pid = Int(f[0]), let cpu = Double(f[1]), let rss = Int(f[2]) else { return nil }
            return (pid, cpu, rss, String(f[3]))
        }
        return Array(rows.sorted { byMemory ? $0.kb > $1.kb : $0.cpu > $1.cpu }.prefix(10))
    }
    nonisolated static func processes(byMemory: Bool) -> (String, Bool) {
        guard let top = busiest(byMemory: byMemory) else { return ("The process list could not be read.", true) }
        return ((byMemory ? "By memory:" : "By CPU (100% is one core):") + "\n" + top.map {
            BuddyMind.clean("\($0.3) (pid \($0.0)): CPU " + String(format: "%.0f%%", $0.1) + ", memory \(Fmt.bytes(Double($0.2) * 1024))", 160)
        }.joined(separator: "\n"), false)
    }

    nonisolated static func network() -> String {
        let n = SystemSampler.net()
        var lines = ["Connection: \(n.kind)" + (n.primary.map { " (\($0))" } ?? "")]
        if let w = n.wifi { lines.append("Wi-Fi: signal \(w.rssi) dBm, noise \(w.noise) dBm, link rate \(Int(w.txRate)) Mbps, channel \(w.channel), \(w.band)") }
        if !n.addresses.isEmpty { lines.append("Addresses: " + n.addresses.map { "\($0.label) \($0.ip)" }.joined(separator: ", ")) }
        if let r = n.router { lines.append("Router: \(r)") }
        if !n.dns.isEmpty { lines.append("DNS: " + n.dns.prefix(4).joined(separator: ", ")) }
        return lines.joined(separator: "\n")
    }

    static func apps() -> String {
        let ws = NSWorkspace.shared, front = ws.frontmostApplication?.localizedName
        let names = ws.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName)
        let list = (front.map { [$0] } ?? []) + names.filter { $0 != front }
        return list.isEmpty ? "No app is open." : "Open apps, the one in front first: " + list.prefix(30).joined(separator: ", ")
    }

    /// Spotlight, in the home folder, by name. Paths start with ~ so the user's name is not sent.
    nonisolated static func files(_ words: String) -> (String, Bool) {
        let home = NSHomeDirectory(), p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["-onlyin", home, "-name", words]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return ("Spotlight could not be asked.", true) }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: stop)
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); stop.cancel()
        let fm = FileManager.default
        let found = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            .filter { ActionOffer.inHome($0, home: home) != nil }
            .compactMap { path -> (String, Date)? in
                guard let a = try? fm.attributesOfItem(atPath: path) else { return nil }
                return (path, a[.modificationDate] as? Date ?? .distantPast)
            }
            .sorted { $0.1 > $1.1 }.prefix(10)
        guard !found.isEmpty else { return ("Nothing in the home folder has \"\(words)\" in its name.", false) }
        let f = RelativeDateTimeFormatter()
        return (found.map { path, date in
            var isDir: ObjCBool = false
            fm.fileExists(atPath: path, isDirectory: &isDir)
            return BuddyMind.clean(ActionOffer.shortened(path, home: home) + (isDir.boolValue ? " (folder)" : "") + ", changed " + f.localizedString(for: date, relativeTo: Date()), 300)
        }.joined(separator: "\n"), false)
    }

    // MARK: Buttons

    /// Whether the button can work now: the app exists, the file is there and is not a program.
    static func check(_ o: ActionOffer) -> ActionOffer.State {
        switch o.kind {
        case .app: return app(o.target) == nil ? .failed(L("No app named \(o.target) on this Mac.", "Máy này không có app tên \(o.target).")) : .open
        case .page, .link: return .open
        case .show, .file:
            let home = NSHomeDirectory()
            guard let path = ActionOffer.inHome(o.target, home: home) else { return .failed(L("Only files in your home folder.", "Chỉ file trong thư mục nhà của bạn.")) }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return .failed(L("That file is not there.", "Không có file đó.")) }
            // A real path that is a link leads elsewhere: only shown, never opened.
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if o.kind == .file, isDir.boolValue || real != path || FileManager.default.isExecutableFile(atPath: path) || ActionOffer.runs.contains((path as NSString).pathExtension.lowercased()) {
                return .failed(L("This one can only be shown in Finder.", "File này chỉ hiện được trong Finder."))
            }
            return .open
        }
    }

    /// The button was pressed. Checked again now: the file may have changed since the answer.
    static func perform(_ o: ActionOffer) -> ActionOffer.State {
        if case .failed(let why) = check(o) { return .failed(why) }
        let ws = NSWorkspace.shared
        switch o.kind {
        case .app:
            guard let url = app(o.target) else { return .failed(L("No app named \(o.target).", "Không có app tên \(o.target).")) }
            ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .page: guard let u = URL(string: "devtools://\(o.target)") else { return .failed("") }; ws.open(u)
        case .link: guard let u = URL(string: o.target) else { return .failed("") }; ws.open(u)
        case .show: ws.activateFileViewerSelecting([URL(fileURLWithPath: ActionOffer.inHome(o.target, home: NSHomeDirectory()) ?? "")])
        case .file: ws.open(URL(fileURLWithPath: ActionOffer.inHome(o.target, home: NSHomeDirectory()) ?? ""))
        }
        return .done
    }

    /// An installed app by its name, in the usual folders.
    static func app(_ name: String) -> URL? {
        let fm = FileManager.default, want = name.lowercased() + ".app"
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        for d in dirs {
            if let hit = (try? fm.contentsOfDirectory(atPath: d))?.first(where: { $0.lowercased() == want }) { return URL(fileURLWithPath: d + "/" + hit) }
        }
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName?.lowercased() == name.lowercased() }), let u = running.bundleURL { return u }
        return nil
    }
}
