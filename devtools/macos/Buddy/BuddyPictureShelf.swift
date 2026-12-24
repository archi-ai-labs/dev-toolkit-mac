import CryptoKit
import Foundation

/// Pictures on disk, in the app's Caches folder. Never more than `most` bytes: those not looked at for longest go first.
actor PictureShelf {
    static let pictures = PictureShelf("news-pictures", most: 20_000_000, days: 14, renew: true, counted: true)
    static let logos = PictureShelf("news-logos", most: 10_000_000, days: 30, renew: false, counted: false)

    private let folder: URL?, most: Int, age: Double, renew: Bool
    /// Its pictures count against what is held in memory; logos are few and small.
    nonisolated let counted: Bool
    private var writes = 0
    /// `renew`: looked at is as good as new. A logo is read anew after its days, in case the paper has another.
    init(_ name: String, most: Int, days: Double, renew: Bool, counted: Bool,
         in root: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "DevBuddy")) {
        folder = root?.appendingPathComponent(name); self.most = most; age = days * 86400; self.renew = renew; self.counted = counted
    }
    private func file(_ key: String) -> URL? { folder?.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".img") }

    func read(_ key: String, now: Date = Date()) -> Data? {
        guard let f = file(key), let at = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date, now.timeIntervalSince(at) < age, let d = try? Data(contentsOf: f) else { return nil }
        if renew { try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: f.path) }
        return d
    }
    func write(_ key: String, _ d: Data) {
        guard let folder, let f = file(key), d.count < most / 4 else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: f, options: .atomic)
        if writes % 10 == 0 { trim() }
        writes += 1
    }
    func trim(now: Date = Date()) {
        guard let folder, let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return }
        let files = all.map { f in let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]); return (url: f, at: v?.contentModificationDate ?? .distantPast, bytes: v?.fileSize ?? 0) }
        var sum = 0
        for f in files.sorted(by: { $0.at > $1.at }) {
            sum += f.bytes
            if sum > most || now.timeIntervalSince(f.at) >= age { try? FileManager.default.removeItem(at: f.url) }
        }
    }
    func clear() { if let folder { try? FileManager.default.removeItem(at: folder) } }
}
