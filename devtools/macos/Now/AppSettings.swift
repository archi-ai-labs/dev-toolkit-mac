import Darwin
import Foundation

/// `~/.now-dashboard/settings.json`, đọc chung với MCP trên cùng cổng AI.
/// Khóa nào không có trong file thì app giữ giá trị đang dùng (UserDefaults, localStorage).
enum AppSettings {
    static let themes = ["system", "paper", "carbon", "phosphor", "dusk", "smoke", "graphite", "dial"]
    static let languages = ["en", "vi"]
    private static let directory = NSHomeDirectory() + "/.now-dashboard"
    static let filePath = directory + "/settings.json"

    struct Stored {
        var gatewayPort: Int?
        var language: String?
        var theme: String?
        var hotkeys: [String: [String: Any]]?
    }

    private static var cached: Stored?
    private static var cacheMtime: Date?
    private static var source: DispatchSourceFileSystemObject?
    private static var lastMtime: Date?
    private static var onChange: ((Stored) -> Void)?

    static var gatewayPort: Int {
        load().gatewayPort ?? Int(NowConfig.port) ?? 4400
    }

    static var mcpURL: String { "http://127.0.0.1:\(gatewayPort)/mcp" }

    /// Đổ ngôn ngữ và phím tắt vào UserDefaults trước khi app đăng ký phím.
    static func seedDefaults() {
        let stored = load()
        if let raw = stored.language, let lang = Lang(rawValue: raw) {
            Lang.current = lang
        }
        guard let hotkeys = stored.hotkeys else { return }
        for id in HotkeyPrefs.ids {
            if let body = hotkeys[id], let binding = HotkeyPrefs.parse(body) {
                HotkeyPrefs.save(id, binding)
            }
        }
    }

    static func load() -> Stored {
        let stamp = mtime()
        if cacheMtime == stamp, let cached { return cached }
        let doc = readObject()
        var stored = Stored()
        if let gate = doc["gateway"] as? [String: Any] { stored.gatewayPort = validPort(gate["port"]) }
        if let lang = doc["language"] as? String, languages.contains(lang) { stored.language = lang }
        if let theme = doc["theme"] as? String, themes.contains(theme) { stored.theme = theme }
        if let hot = doc["hotkeys"] as? [String: Any] {
            var parsed: [String: [String: Any]] = [:]
            for (id, value) in hot {
                if let body = value as? [String: Any] { parsed[id] = body }
            }
            if !parsed.isEmpty { stored.hotkeys = parsed }
        }
        cached = stored
        cacheMtime = stamp
        return stored
    }

    static func setLanguage(_ raw: String) {
        guard languages.contains(raw) else { return }
        merge { $0["language"] = raw }
    }

    static func setTheme(_ raw: String) {
        guard themes.contains(raw) else { return }
        merge { $0["theme"] = raw }
    }

    static func setHotkeys(_ snapshot: [String: [String: Any]]) {
        var hotkeys: [String: [String: Any]] = [:]
        for (id, body) in snapshot {
            guard let parsed = HotkeyPrefs.parse(body) else { continue }
            hotkeys[id] = [
                "keyCode": Int(parsed.keyCode),
                "mods": Int(parsed.carbonMods),
                "code": parsed.code,
                "label": parsed.label,
                "symbol": parsed.symbol,
            ]
        }
        guard !hotkeys.isEmpty else { return }
        merge { $0["hotkeys"] = hotkeys }
    }

    /// Ghi cổng AI. MCP cùng cổng đó, đường /mcp.
    static func setGatewayPort(_ gateway: Int) -> [String: Any] {
        guard (1024...65535).contains(gateway) else {
            return ["ok": false, "error": "port"]
        }
        let restartGateway = gatewayPort != gateway
        merge {
            var gate = $0["gateway"] as? [String: Any] ?? [:]
            gate["port"] = gateway
            $0["gateway"] = gate
            $0.removeValue(forKey: "mcp")
        }
        return [
            "ok": true,
            "restartGateway": restartGateway,
            "gatewayPort": gateway,
            "mcpUrl": "http://127.0.0.1:\(gateway)/mcp",
        ]
    }

    static func watch(_ change: @escaping (Stored) -> Void) {
        onChange = change
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let fd = open(directory, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: .main)
        src.setEventHandler {
            let stamp = mtime()
            guard stamp != lastMtime else { return }
            lastMtime = stamp
            cacheMtime = nil
            onChange?(load())
        }
        src.setCancelHandler { close(fd) }
        source?.cancel()
        source = src
        lastMtime = mtime()
        src.resume()
    }

    private static func merge(_ body: (inout [String: Any]) -> Void) {
        var doc = readObject()
        body(&doc)
        write(doc)
        cacheMtime = nil
    }

    private static func readObject() -> [String: Any] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    private static func write(_ doc: [String: Any]) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted, .sortedKeys]) else { return }
        let tmp = URL(fileURLWithPath: filePath + ".\(getpid()).tmp")
        let dest = URL(fileURLWithPath: filePath)
        do {
            try data.write(to: tmp, options: .atomic)
            if FileManager.default.fileExists(atPath: filePath) {
                _ = try FileManager.default.replaceItemAt(dest, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: dest)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmp)
        }
    }

    private static func mtime() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: filePath)[.modificationDate]) as? Date
    }

    private static func validPort(_ raw: Any?) -> Int? {
        let n: Int?
        if let value = raw as? Int { n = value }
        else if let value = raw as? NSNumber { n = value.intValue }
        else { n = nil }
        guard let n, (1024...65535).contains(n) else { return nil }
        return n
    }
}
