import AppKit

// The parts of the app behind the agent actions (Agent/AgentCore.swift). Read on demand only: nothing here runs, polls
// or keeps anything while no agent asks.

@MainActor
enum AgentHost {
    static var mac: AgentMacSource {
        AgentMacSource(health: {
            await Task.detached(priority: .userInitiated) {
                let history = HealthBridge.readings(HealthStore())
                guard let now = history.last else { return nil }
                let first = Sampler.cpuTicks()
                try? await Task.sleep(for: .milliseconds(300))
                let cpu = first.flatMap { a in Sampler.cpuTicks().flatMap { CPUUsage.between(a, $0)?.total } }
                return (now, cpu, HealthRules.alerts(history, HealthStore.loadThresholds()))
            }.value
        }, ports: {
            let list = await Task.detached(priority: .userInitiated) { Ports.list() }.value
            let shared = Tunnel.shared.since == nil ? nil : Tunnel.shared.port
            return list.map { p in
                AgentPort(port: p.port, program: p.name, project: p.info.repo ?? (p.dev ? (p.cwd as NSString).lastPathComponent : p.info.app),
                          thisMacOnly: p.local, shared: p.port == shared)
            }
        })
    }

    /// Hands the running app's parts to the agent core.
    static func connect(_ core: AgentCore) {
        core.mac = mac
    }
}
