import Foundation

/// Which line of the Open ports page a port belongs to: one owner, one line. Pure, so the rules can be tested.
struct PortOwner: Equatable {
    enum Kind: String { case dev, docker, claude, ai, db, buddy, macos, app }
    var kind: Kind
    var name: String

    struct Facts {
        var port: Int
        var name: String          // short process name
        var command: String
        var cwd: String
        var home: String
        var system: Bool
        var service: String?
        var app: String?          // the app it belongs to or was started from
        var ownApp: String?       // the app its own program sits in
        var repo: String?
    }

    /// 49152 and up: handed out by macOS, a new number at each start.
    static func random(_ port: Int) -> Bool { port >= 49152 }

    static func of(_ f: Facts) -> PortOwner {
        let n = f.name.lowercased(), own = f.ownApp ?? ""
        if f.system { return .init(kind: .macos, name: "macOS") }
        if n == "claude" || own == "Claude Code" { return .init(kind: .claude, name: "Claude Code") }
        if n.hasPrefix("com.docker") || own == "Docker" || n == "orbstack" || own == "OrbStack" { return .init(kind: .docker, name: own == "OrbStack" ? own : "Docker") }
        if own == "Dev Buddy" || f.service?.hasSuffix(".now-dash") == true { return .init(kind: .buddy, name: "Dev Buddy") }
        if n.hasPrefix("ollama") || own == "Ollama" { return .init(kind: .ai, name: "Ollama") }
        // oMLX runs as Python and renames itself, so the command says more than the process name.
        if n.hasPrefix("omlx") || own == "oMLX" || f.command.split(separator: "/").last?.hasPrefix("omlx-server") == true { return .init(kind: .ai, name: "oMLX") }
        if own == "LM Studio" { return .init(kind: .ai, name: own) }
        if n.hasPrefix("llama-server") || n.hasPrefix("mlx_lm") { return .init(kind: .ai, name: f.name) }
        if let db = [("postgres", "PostgreSQL"), ("redis-ser", "Redis"), ("mysqld", "MySQL"), ("mariadbd", "MariaDB"), ("mongod", "MongoDB")].first(where: { n.hasPrefix($0.0) }) { return .init(kind: .db, name: db.1) }
        if f.ownApp == nil, f.cwd.hasPrefix(f.home + "/"), !f.cwd.hasPrefix(f.home + "/Library/") {
            return .init(kind: .dev, name: f.repo ?? f.cwd.split(separator: "/").last.map(String.init) ?? f.name)
        }
        return .init(kind: .app, name: f.ownApp ?? f.app ?? f.name)
    }

    /// The whole list at once: a random port alone in a project, started by a Claude session, is one of that
    /// session's helpers, not a server of the project. Beside a fixed port it is that server's helper.
    static func list(_ facts: [Facts]) -> [PortOwner] {
        let owners = facts.map(of)
        let fixed = Set(zip(facts, owners).filter { $1.kind == .dev && !random($0.port) }.map { $1.name })
        return zip(facts, owners).map { f, o in
            o.kind == .dev && random(f.port) && f.app == "Claude Code" && !fixed.contains(o.name) ? .init(kind: .claude, name: "Claude Code") : o
        }
    }
}
