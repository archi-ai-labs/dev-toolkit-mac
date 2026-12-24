import Foundation

/// Which apps use the processor and the graphics chip, from two readings of running totals. No system calls here, so
/// Tests/main.swift can run it on made-up numbers; the readings are in Tools/AppLoadMeter.swift.
enum AppLoad {
    struct Proc: Equatable { var pid: Int32; var path: String; var seconds: Double }
    /// One open connection to the graphics chip. A process can have several.
    struct Client: Equatable { var pid: Int32; var seconds: Double }
    struct Reading {
        var at: Double                       // seconds, any steady clock
        var procs: [Int32: Proc]
        var gpu: [UInt64: Client]?           // by the connection's own id; nil when this Mac does not tell
    }
    struct Row: Equatable { var app: String; var share: Double }   // % of the whole Mac's processor, or of its graphics chip

    /// `ps -axo pid=,time=,comm=`: "  415 113:58.41 /Applications/Shop.app/Contents/MacOS/Shop".
    static func parse(_ text: String) -> [Int32: Proc] {
        var out: [Int32: Proc] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let pid = Int32(f[0]), let s = seconds(f[1]) else { continue }
            out[pid] = Proc(pid: pid, path: f[2].trimmingCharacters(in: .whitespaces), seconds: s)
        }
        return out
    }
    /// "0:46.71", "113:58.41", "2:03:04.50"; some languages write the point as a comma.
    static func seconds(_ t: Substring) -> Double? {
        let parts = t.replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0) }
        guard parts.count >= 2, !parts.contains(where: { $0 == nil }) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    /// The busiest apps between two readings, helpers counted with their app. A process or a connection that is not in
    /// the first reading started since, so all it used counts; a total that went down belongs to a new one with an old number.
    static func top(_ a: Reading, _ b: Reading, cores: Int, limit: Int = 5, name: (Int32, String) -> String) -> (cpu: [Row], gpu: [Row]?) {
        let dt = b.at - a.at
        guard dt > 0, cores > 0 else { return ([], b.gpu == nil ? nil : []) }
        func used(_ was: Double?, _ now: Double) -> Double { was.map { now >= $0 ? now - $0 : now } ?? now }
        func rows(_ by: [Int32: Double], whole: Double) -> [Row] {
            var apps: [String: Double] = [:]
            for (pid, s) in by where s > 0 { apps[name(pid, b.procs[pid]?.path ?? ""), default: 0] += s }
            return apps.map { Row(app: $0.key, share: min(100, $0.value / whole * 100)) }.filter { $0.share >= 0.5 && !$0.app.isEmpty }
                .sorted { ($1.share, $0.app) < ($0.share, $1.app) }.prefix(limit).map { $0 }
        }
        let cpu = b.procs.mapValues { used(a.procs[$0.pid]?.seconds, $0.seconds) }
        guard let g = b.gpu else { return (rows(cpu, whole: dt * Double(cores)), nil) }
        var gpu: [Int32: Double] = [:]
        // Without a first reading of the chip a total since the app opened would pass for these seconds.
        if let old = a.gpu { for (id, c) in g { gpu[c.pid, default: 0] += used(old[id]?.seconds, c.seconds) } }
        return (rows(cpu, whole: dt * Double(cores)), rows(gpu, whole: dt))
    }
}
