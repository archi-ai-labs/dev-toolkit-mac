import Foundation

// Machine health and open ports for agents, read only. Each answer is built field by field, so a command line, an
// environment value or a path never gets into one by being added somewhere else. AI usage is NOW's own (now/mcp).

/// One open port as an agent may see it.
struct AgentPort: Equatable {
    var port: Int, program: String
    /// The repository or folder a development server runs in, or the app it belongs to: a name, never a path.
    var project: String?
    var thisMacOnly: Bool
    /// The tunnel is sharing it on the internet now.
    var shared = false
}

/// Where the numbers come from: the app reads this Mac (AgentHost/), tests make them up.
struct AgentMacSource {
    var health: @MainActor () async -> (sample: HealthSample, cpuPercent: Double?, alerts: [HealthAlert])?
    var ports: @MainActor () async -> [AgentPort]
}

extension AgentCore {
    static func ports(_ list: [AgentPort]) -> Any {
        var seen = Set<String>()
        return ["ports": list.sorted { $0.port < $1.port }.compactMap { p -> [String: Any]? in
            var out: [String: Any] = ["port": p.port, "program": p.program, "reach": p.shared ? "internet (shared link)" : p.thisMacOnly ? "this Mac" : "network"]
            if let name = p.project.map({ ($0 as NSString).lastPathComponent }), !name.isEmpty, name != p.program { out["project"] = name }
            return seen.insert("\(p.port) \(p.program)").inserted ? out : nil
        }] as [String: Any]
    }

    static func health(_ s: HealthSample, cpuPercent: Double?, alerts: [HealthAlert], detail: Bool) -> Any {
        func one(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        let gib = 1_073_741_824.0
        var out: [String: Any] = ["ramTotalGB": one(s.ramTotal / gib), "swapUsedGB": one(s.swapUsed / gib)]
        if let v = cpuPercent { out["cpuPct"] = one(v) }
        if let v = s.memUsedPercent { out["ramUsedPct"] = one(v) }
        if let v = s.diskUsedPercent { out["diskUsedPct"] = one(v) }
        if let v = s.memFreePercent { out["memFreePct"] = v }
        if let b = s.battery {
            var bat: [String: Any] = ["pct": b.percent, "charging": b.charging, "onAC": b.onAC]
            if let v = b.maxCapacity { bat["maxCapacityPct"] = v }
            if let v = b.cycles { bat["cycles"] = v }
            if let v = b.tempC { bat["tempC"] = one(v) }
            if detail, let v = b.condition { bat["condition"] = v }
            out["battery"] = bat
        }
        if let d = s.ssd {
            var ssd: [String: Any] = ["wearPct": d.percentUsed]
            if let v = d.tempC { ssd["tempC"] = one(v) }
            if detail { ssd["writtenTB"] = one(d.unitsWritten * 512_000 / 1e12) }
            out["ssd"] = ssd
        }
        out["alerts"] = alerts.map { a -> [String: Any] in
            var x: [String: Any] = ["level": a.level.rawValue, "title": a.title]
            if detail { x["advice"] = a.advice }
            return x
        }
        if detail {
            out["topRAM"] = s.topRAM.prefix(8).map { ["app": $0.app.isEmpty ? $0.name : $0.app, "GB": one($0.footprint / gib)] as [String: Any] }
            out["uptimeHours"] = one(max(0, s.ts - s.bootTime) / 3600)
        }
        return out
    }
}
