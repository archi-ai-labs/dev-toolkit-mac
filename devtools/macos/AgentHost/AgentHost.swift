import AppKit
import SwiftUI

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

    private static func line(_ h: Headline) -> AgentHeadline { AgentHeadline(title: h.title, source: h.source, link: h.link, at: h.at) }
    private static func follow(_ f: Follow) -> AgentFollow {
        AgentFollow(name: f.name, url: f.url, kind: f.kind.rawValue, since: f.since, unread: f.fresh.count, latest: f.latest.map(line))
    }

    /// `outside`: the buddy's own reader and list, there only while the buddy is on.
    static func news(_ outside: @escaping @MainActor () -> BuddyOutside?) -> AgentNewsSource {
        AgentNewsSource(
            open: { outside() != nil },
            newsOn: { BuddyOutside.isOn(.news) },
            followOn: { BuddyOutside.isOn(.follow) },
            follows: { (outside()?.follows ?? BuddyOutside.kept).map(follow) },
            headlines: { await outside()?.readNews()?.items.map(line) },
            add: { typed in
                guard let o = outside() else { return .offline }
                switch await o.add(typed) {
                case .ok(let f): return .added(follow(f))
                case .already(let name): return .already(name)
                case .full: return .full(Follow.most)
                case .notFeed: return .notFeed
                case .offline: return .offline
                case .empty: return .empty
                }
            },
            remove: { url in
                guard let o = outside(), let gone = o.remove(url), let data = try? JSONEncoder().encode(gone.follow) else { return nil }
                return (String(decoding: data, as: UTF8.self), gone.at)
            },
            restore: { saved, at in
                guard let o = outside(), let f = try? JSONDecoder().decode(Follow.self, from: Data(saved.utf8)) else { return false }
                o.restore(f, at: at)
                return o.follows.contains { $0.url == f.url }
            })
    }

    /// Hands the running app's parts to the agent core.
    static func connect(_ core: AgentCore, outside: @escaping @MainActor () -> BuddyOutside?) {
        core.mac = mac
        core.news = news(outside)
        core.library = AgentLibrary(all: { SavedCharacter.all }, save: { SavedCharacter.all = $0 })
    }
}

/// The follow list's own strip of what agents changed (the Brief tab). Its own view, so the Brief stays as it was.
struct AgentFollowChanges: View {
    @StateObject private var m = AgentChangesModel(area: .follows, core: { AgentApp.core })
    var body: some View {
        AgentChangesView(m: m).frame(height: m.height).onAppear { m.read() }
    }
}
