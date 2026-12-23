import AppKit
import ImageIO
import SwiftUI

/// The pictures beside the headlines and the papers' logos. Fetched only when a view asks for one; pictures are kept in memory,
/// logos on disk for a month, so opening the list of papers does not knock on every site each time.
@MainActor final class NewsPictures: ObservableObject {
    static let shared = NewsPictures()
    @Published private(set) var ready: [String: NSImage] = [:]
    /// Asked for and not there: the words take the room.
    @Published private(set) var failed: Set<String> = []
    private var busy: Set<String> = [], order: [String] = []
    private static let most = 24, keeps = 30 * 86400.0

    static func key(_ url: String, _ side: Int) -> String { "\(side) " + url }
    /// `side`: the longest side it is drawn at, in dots.
    func want(_ url: String, side: Int) async {
        let k = Self.key(url, side)
        guard ready[k] == nil, !failed.contains(k), !busy.contains(k) else { return }
        busy.insert(k); defer { busy.remove(k) }
        guard let u = URL(string: url), case .ok(let d) = await BuddyOutside.get(u), let i = await Self.small(d, side) else { failed.insert(k); return }
        ready[k] = i; order.append(k)
        if order.count > Self.most { ready[order.removeFirst()] = nil }
    }
    func wantLogo(_ s: NewsSource) async {
        let k = "logo " + s.id
        guard let l = s.logo, ready[k] == nil, !failed.contains(k), !busy.contains(k) else { return }
        busy.insert(k); defer { busy.remove(k) }
        let file = Self.folder?.appendingPathComponent(String(s.id.map { $0.isLetter || $0.isNumber ? $0 : "-" }.suffix(80)) + ".img")
        if let file, let at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, Date().timeIntervalSince(at) < Self.keeps, let i = (try? Data(contentsOf: file)).flatMap({ NSImage(data: $0) }) { ready[k] = i; return }
        guard let u = URL(string: l), case .ok(let d) = await BuddyOutside.get(u), let i = NSImage(data: d), i.isValid, i.size.width > 0 else { failed.insert(k); return }
        ready[k] = i
        if let file { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? d.write(to: file) }
    }
    /// One more try for what did not come: the news is read anew.
    func again() { failed = [] }
    /// For a test picture.
    func pretend(_ url: String, side: Int, _ i: NSImage?) { let k = side == 0 ? "logo " + url : Self.key(url, side); if let i { ready[k] = i } else { failed.insert(k) } }

    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent((Bundle.main.bundleIdentifier ?? "DevBuddy") + "/news-logos")

    /// Made small while it is read, so a huge picture never sits in memory. A dot that only counts readers is no picture.
    private nonisolated static func small(_ d: Data, _ side: Int) async -> NSImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w >= 60, h >= 40, w < 20_000, h < 20_000,
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return nil }
        return NSImage(cgImage: i, size: NSSize(width: i.width, height: i.height))
    }
}

/// A paper's logo, or its first letter until it is there.
struct PaperLogo: View {
    var paper: NewsSource, size: CGFloat = 20
    @ObservedObject private var pics = NewsPictures.shared
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .continuous)
        Group {
            // On white: some are drawn for a white page and have no ground of their own.
            if let i = pics.ready["logo " + paper.id] { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size).background(.white).clipShape(shape) }
            else { Text(paper.id == "24h" ? "24" : String(paper.name.prefix(1)).uppercased()).font(.system(size: size / 2, weight: .semibold)).frame(width: size, height: size).overlay(shape.strokeBorder(Tone.line)) }
        }
        .accessibilityHidden(true).task(id: paper.id) { await pics.wantLogo(paper) }
    }
}
