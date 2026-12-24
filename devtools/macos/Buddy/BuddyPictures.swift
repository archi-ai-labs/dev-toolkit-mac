import AppKit
import ImageIO
import SwiftUI

/// The pictures beside the headlines and the papers' logos. Fetched only when a view asks for one, in the size it is drawn in
/// (PictureSize), and kept small: the last ones in memory, the others on disk, so opening the tab again downloads nothing.
@MainActor final class NewsPictures: ObservableObject {
    static let shared = NewsPictures()
    @Published private(set) var ready: [String: NSImage] = [:]
    /// Asked for and not there: the words take the room.
    @Published private(set) var failed: Set<String> = []
    /// Of those, the ones a site answered no to. The others had no network, and are asked for again when the tab opens.
    private var refused: Set<String> = []
    private var busy: Set<String> = [], order: [String] = []
    private static let most = 40

    static func key(_ url: String, _ size: PictureSize) -> String { "\(size.rawValue) " + url }
    func want(_ url: String, _ size: PictureSize) {
        let k = Self.key(url, size)
        // Shown again: not the next to go.
        if let i = order.firstIndex(of: k) { order.remove(at: i); order.append(k) }
        fetch(k, .pictures, size.tries(url)) { await Self.small($0, size.rawValue) }
    }
    func wantLogo(_ s: NewsSource) {
        guard let l = s.logo else { return }
        fetch("logo " + s.id, .logos, [l]) { d in NSImage(data: d).flatMap { $0.isValid && $0.size.width > 0 ? ($0, d) : nil } }
    }

    /// `made`: what is shown, and what is kept on disk of it. Runs to its end even when the view that asked is gone: a tab
    /// closed too soon is no reason to call a picture missing.
    private func fetch(_ k: String, _ shelf: PictureShelf, _ tries: [String], _ made: @escaping (Data) async -> (NSImage, Data)?) {
        guard ready[k] == nil, !failed.contains(k), busy.insert(k).inserted else { return }
        Task {
            defer { busy.remove(k) }
            if let d = await shelf.read(k), let i = NSImage(data: d), i.isValid { return show(k, i, counted: shelf.counted) }
            var no = false
            for t in tries {
                guard let u = URL(string: t) else { no = true; continue }
                switch await BuddyOutside.get(u, picture: true) {
                case .ok(let d):
                    guard let (i, keep) = await made(d) else { no = true; continue }
                    show(k, i, counted: shelf.counted)
                    return await shelf.write(k, keep)
                case .refused: no = true
                case .offline: no = false
                }
            }
            failed.insert(k)
            if no { refused.insert(k) }
        }
    }
    private func show(_ k: String, _ i: NSImage, counted: Bool) {
        ready[k] = i
        guard counted else { return }
        order.append(k)
        if order.count > Self.most { ready[order.removeFirst()] = nil }
    }
    /// One more try for what found no network. `all`: also for what was refused.
    func again(all: Bool = false) {
        if all { refused = [] }
        if failed != refused { failed = refused }
    }
    /// Nothing asks for pictures any more: none are kept.
    func forget() {
        ready = [:]; failed = []; refused = []; order = []
        Task { await PictureShelf.pictures.clear(); await PictureShelf.logos.clear() }
    }
    /// For a test picture. `size` nil: a logo, `url` its paper's id.
    func pretend(_ url: String, _ size: PictureSize?, _ i: NSImage?) {
        let k = size.map { Self.key(url, $0) } ?? "logo " + url
        if let i { ready[k] = i } else { failed.insert(k); refused.insert(k) }
    }

    /// Made small while it is read, so a huge picture never sits in memory. A dot that only counts readers is no picture.
    nonisolated static func small(_ d: Data, _ side: Int) async -> (NSImage, Data)? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w >= 60, h >= 40, w < 20_000, h < 20_000,
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return nil }
        // JPEG has no see-through parts.
        let clear = ![.none, .noneSkipLast, .noneSkipFirst].contains(i.alphaInfo), out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, (clear ? "public.png" : "public.jpeg") as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, i, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(to) else { return nil }
        return (NSImage(cgImage: i, size: NSSize(width: i.width, height: i.height)), out as Data)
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
            else {
                Group { if paper.letter.isEmpty { Image(systemName: "newspaper") } else { Text(paper.letter) } }
                    .font(.system(size: size / 2, weight: .semibold)).frame(width: size, height: size).background(Tone.pill, in: shape).overlay(shape.strokeBorder(Tone.line))
            }
        }
        .accessibilityHidden(true).onAppear { pics.wantLogo(paper) }.onChange(of: paper.id) { pics.wantLogo(paper) }
    }
}
