import AppKit
import ImageIO

// The article as one text, drawn by macOS itself: no web view, no scripts, nothing of the page but its words. Every picture has its
// room before it arrives, so the words stay where they are.

@MainActor enum ReadText {
    static let sizes: [CGFloat] = [14, 15, 16, 17, 18.5, 20, 22, 25], usual = 3
    /// The widest a line gets: about 70 letters.
    static func column(_ size: CGFloat) -> CGFloat { size * 32 }

    struct Paint { var ink, quiet, line, pill, accent: NSColor }
    static var paint: Paint { Paint(ink: NSColor(Tone.ink), quiet: NSColor(Tone.quiet), line: NSColor(Tone.line), pill: NSColor(Tone.pill), accent: NSColor(Tone.accent)) }
    /// Links of our own, never opened as addresses.
    static let next = "reader:next", page = "reader:page"

    static func make(_ a: Article, from: String, size: CGFloat, next follow: String?, pictures: (Article.Picture) -> ReadPictureCell) -> NSAttributedString {
        let p = paint, out = NSMutableAttributedString()
        func font(_ s: CGFloat, _ w: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
            let f = NSFont.systemFont(ofSize: s, weight: w)
            return italic ? NSFont(descriptor: f.fontDescriptor.withSymbolicTraits(.italic), size: s) ?? f : f
        }
        func style(_ line: CGFloat, before: CGFloat = 0, after: CGFloat, indent: CGFloat = 0, first: CGFloat? = nil) -> NSMutableParagraphStyle {
            let s = NSMutableParagraphStyle()
            s.minimumLineHeight = line; s.maximumLineHeight = line; s.paragraphSpacingBefore = before; s.paragraphSpacing = after
            s.headIndent = indent; s.firstLineHeadIndent = first ?? indent; s.lineBreakStrategy = .standard
            if indent > 0 { s.tabStops = [NSTextTab(textAlignment: .left, location: indent)] }
            return s
        }
        func add(_ t: String, _ f: NSFont, _ c: NSColor, _ s: NSParagraphStyle, link: String? = nil) {
            var at: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: c, .paragraphStyle: s]
            if let link { at[.link] = link }
            out.append(NSAttributedString(string: t, attributes: at))
        }
        func runs(_ r: [Article.Run], _ s: NSParagraphStyle, color: NSColor? = nil, lead: String = "") {
            if !lead.isEmpty { add(lead, font(size), p.quiet, s) }
            for x in r { add(x.text.replacingOccurrences(of: "\n", with: "\u{2028}"), font(size, x.bold ? .semibold : .regular, italic: x.italic), color ?? p.ink, s, link: x.link) }
            add("\n", font(size), p.ink, s)
        }
        let body = (size * 1.58).rounded(), gap = (size * 0.85).rounded()
        add(a.title + "\n", font((size * 1.6).rounded(), .semibold), p.ink, style((size * 2).rounded(), after: 8))
        if !from.isEmpty { add(from + "\n", font(13), p.quiet, style(18, after: gap + 6)) }
        if !a.lead.isEmpty { add(a.lead + "\n", font(size, .medium), p.ink, style(body, after: gap)) }
        for (i, b) in a.blocks.enumerated() {
            let listed = i + 1 < a.blocks.count && { if case .item = a.blocks[i + 1] { true } else { false } }()
            switch b {
            case .text(let r): runs(r, style(body, after: gap))
            case .head(let h): add(h + "\n", font((size * 1.15).rounded(), .semibold), p.ink, style((size * 1.55).rounded(), before: gap * 0.6, after: gap * 0.5))
            case .item(let r, let n): runs(r, style(body, after: listed ? gap * 0.45 : gap, indent: size * 1.5, first: 0), lead: (n.map { "\($0)." } ?? "•") + "\t")
            case .quote(let r): runs(r, style(body, after: gap, indent: size * 1.2), color: p.quiet)
            case .picture(let pic):
                let s = NSMutableParagraphStyle(); s.paragraphSpacing = pic.caption.isEmpty ? gap * 1.2 : 6; s.paragraphSpacingBefore = 4
                let t = NSTextAttachment(); t.attachmentCell = pictures(pic)
                let line = NSMutableAttributedString(attachment: t); line.append(NSAttributedString(string: "\n"))
                line.addAttribute(.paragraphStyle, value: s, range: NSRange(location: 0, length: line.length))
                out.append(line)
                if !pic.caption.isEmpty { add(pic.caption + "\n", font(13), p.quiet, style(18, after: gap * 1.2)) }
            case .table(let rows): table(rows, out, size, p)
            case .missing(let m): add((m == .video ? L("Video: see it on the paper's page", "Video: xem ở trang báo") : L("Embedded post: see it on the paper's page", "Phần nhúng: xem ở trang báo")) + "\n", font(13), p.quiet, style(18, after: gap * 1.2), link: page)
            }
        }
        if let follow {
            add(L("Next", "Bài tiếp") + "\n", font(12), p.quiet, style(18, before: gap * 2, after: 0))
            add(follow + "\n", font(size, .medium), p.ink, style(body, after: gap), link: next)
        }
        return out
    }

    private static func table(_ rows: [[String]], _ out: NSMutableAttributedString, _ size: CGFloat, _ p: Paint) {
        let t = NSTextTable(); t.numberOfColumns = rows.map(\.count).max() ?? 1; t.setContentWidth(100, type: .percentageValueType); t.collapsesBorders = true
        for (i, r) in rows.enumerated() {
            for j in 0..<t.numberOfColumns {
                let b = NSTextTableBlock(table: t, startingRow: i, rowSpan: 1, startingColumn: j, columnSpan: 1)
                b.setWidth(6, type: .absoluteValueType, for: .padding); b.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY); b.setBorderColor(p.line)
                let s = NSMutableParagraphStyle(); s.textBlocks = [b]
                out.append(NSAttributedString(string: (j < r.count ? r[j] : "") + "\n", attributes: [.font: NSFont.systemFont(ofSize: size - 2, weight: i == 0 ? .medium : .regular), .foregroundColor: p.ink, .paragraphStyle: s]))
            }
        }
        out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 8)]))
    }
}

/// A picture's place in the text: the shape the page gives, or a usual one. What comes is fitted into it.
final class ReadPictureCell: NSTextAttachmentCell {
    let picture: Article.Picture, pill: NSColor
    var shown: NSImage?
    /// The width of the room it was made for.
    var made: CGFloat = 0
    init(_ p: Article.Picture, pill: NSColor) { picture = p; self.pill = pill; super.init(imageCell: nil); setAccessibilityLabel(p.caption.isEmpty ? L("Picture", "Ảnh") : p.caption) }
    required init(coder: NSCoder) { fatalError() }

    nonisolated static func room(_ p: Article.Picture, _ width: CGFloat) -> CGSize {
        let shape = p.width.flatMap { w in p.height.map { CGFloat($0) / CGFloat(w) } } ?? 0.625
        // A tall one is not taller than the window; a small one is not blown up.
        let w = min(width, p.height == nil ? width : max(CGFloat(p.width ?? 0), 200)), h = min(w * shape, 520)
        return CGSize(width: width, height: max(40, h).rounded())
    }
    nonisolated static func fit(_ s: CGSize, in room: CGSize) -> CGSize {
        let k = min(room.width / s.width, room.height / s.height)
        return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
    }
    override nonisolated func cellFrame(for c: NSTextContainer, proposedLineFragment f: NSRect, glyphPosition at: NSPoint, characterIndex i: Int) -> NSRect {
        MainActor.assumeIsolated { NSRect(origin: .zero, size: Self.room(picture, max(80, c.size.width - c.lineFragmentPadding * 2))) }
    }
    override func draw(withFrame f: NSRect, in v: NSView?) {
        let shape = picture.width != nil && picture.height != nil
        guard let s = shown, s.size.width > 0 else {
            pill.setFill(); NSBezierPath(roundedRect: f, xRadius: 10, yRadius: 10).fill(); return
        }
        let fit = Self.fit(s.size, in: f.size)
        // On whole points: a picture made for this very size is then only copied, not worked out again for every frame.
        let to = NSRect(x: (f.midX - fit.width / 2).rounded(), y: (f.midY - fit.height / 2).rounded(), width: fit.width, height: fit.height)
        NSGraphicsContext.saveGraphicsState()
        if !shape || fit.width < f.width - 2 { pill.setFill(); NSBezierPath(roundedRect: f, xRadius: 10, yRadius: 10).fill() }
        NSBezierPath(roundedRect: to.width > f.width - 2 && to.height > f.height - 2 ? f : to, xRadius: 10, yRadius: 10).addClip()
        s.draw(in: to, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: (abs(fit.width - s.size.width) < 1 ? NSImageInterpolation.none : .medium).rawValue])
        NSGraphicsContext.restoreGraphicsState()
    }
    override func draw(withFrame f: NSRect, in v: NSView?, characterIndex i: Int, layoutManager m: NSLayoutManager) { draw(withFrame: f, in: v) }
    override func wantsToTrackMouse() -> Bool { false }
}

/// Fetches pictures for the open article only, those near the view first, in the size they are drawn in. Nothing is kept on disk.
enum ReadPicture {
    /// Stands in for the network in a test picture.
    nonisolated(unsafe) static var pretend: (@Sendable (String) -> CGImage?)?
    static func get(_ url: String) async -> CGImage? {
        if let pretend { return pretend(url) }
        for t in WebText.wide(url) {
            guard let u = URL(string: t), case .ok(let p) = await ReadFetch.shared.get(u, picture: true) else { continue }
            if let i = small(p.data) { return i }
        }
        return nil
    }
    /// Drawn once, away from the main thread, in the very pixels it will take on the screen and in the form the screen takes them.
    static func ready(_ i: CGImage, room: CGSize, scale: CGFloat, colours: CGColorSpace? = nil) -> NSImage {
        let size = ReadPictureCell.fit(CGSize(width: i.width, height: i.height), in: room), w = Int(size.width * scale), h = Int(size.height * scale)
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: colours.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return NSImage(cgImage: i, size: size) }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        return NSImage(cgImage: c.makeImage() ?? i, size: size)
    }
    /// Made small while it is read. A dot that only counts readers is no picture.
    static func small(_ d: Data, _ side: Int = 1200) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w >= 40, h >= 30, w < 20_000, h < 20_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
