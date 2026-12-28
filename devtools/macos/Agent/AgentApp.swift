import AppKit

// The agent actions inside the running app: one core, the socket in the support folder, and the key the NOW server asks
// for before it offers any of this (now/mcp/app-bridge.js). Nothing here runs until a request comes in.

@MainActor
enum AgentApp {
    private(set) static var core: AgentCore?
    private static var socket: AgentSocket?

    nonisolated static var keyFile: URL { SupportFolder.url.appendingPathComponent("agent.key") }
    nonisolated static var socketPath: String { SupportFolder.url.appendingPathComponent("agent.sock").path }

    /// A secret only this user can read. A page on the internet that reaches port 4400 through a tunnel does not have it.
    nonisolated static func ensureKey(_ url: URL = keyFile) {
        if let have = try? String(contentsOf: url, encoding: .utf8), have.trimmingCharacters(in: .whitespacesAndNewlines).count >= 64 {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        _ = FileManager.default.createFile(atPath: url.path, contents: Data(bytes.map { String(format: "%02x", $0) }.joined().utf8),
                                           attributes: [.posixPermissions: 0o600])
    }

    static func start() {
        guard core == nil else { return }
        let c = AgentCore(directory: SupportFolder.url, habits: Habits.store)
        core = c
        ensureKey()
        let s = AgentSocket(path: socketPath) { request in await c.handle(request) }
        if s.start() { socket = s }
    }

    static func stop() { socket?.stop(); socket = nil }

    /// Why the last undo asked from the panel's page was not done.
    private static var problem: String?
    static func undo(_ id: String) { problem = core?.undo(id) }

    /// The changes to one area, as the panel's page shows them (the character library).
    static func changes(_ area: AgentLog.Area) -> [String: Any] {
        let f = DateFormatter()
        f.dateFormat = "d/M HH:mm"
        let items = (core?.log.recent(area) ?? []).map { e -> [String: Any] in
            ["id": e.id, "words": e.words, "who": L("\(e.client) (its own name)", "\(e.client) (tự xưng)") + " · " + f.string(from: Date(timeIntervalSince1970: e.at))]
        }
        return ["items": items, "problem": problem ?? ""]
    }
}
