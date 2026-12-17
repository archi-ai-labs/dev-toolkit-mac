import AppKit

/// Menu bar image for Dev Tools: CPU/RAM rows and the Claude quota (NOW), each optional, held between braces
///   {  CPU  11%   CLAUDE  }
///   {  RAM  82%   11%·41% }
/// With nothing to show it is the `{…}` glyph alone.
/// Normal: template image → macOS tints it like system menu bar icons.
/// Hot (CPU or RAM ≥ threshold): only the CPU/RAM rows turn red.
/// NOW alert (from the server): `dot` amber dot, `bang` red disc with "!", `flood` red disc + red quota text.
/// Either one makes the image non-template; it is then drawn with dynamic colours that resolve in the menu bar.
enum StatusImage {
    static let height: CGFloat = 18
    /// Width of the `{…}` glyph shown alone.
    static let glyphWidth: CGFloat = 20
    /// One brace: half of the `curlybraces` symbol (15 pt wide at 13 pt).
    static let braceWidth: CGFloat = 8
    /// Space between a brace and what it holds.
    static let bracePad: CGFloat = 2
    /// Measured, not guessed: the wider label, a gap, and "100%". Fixed, so the icon does not move as the numbers change.
    static let statsWidth: CGFloat = {
        let label = ["CPU", "RAM"].map { ($0 as NSString).size(withAttributes: [.font: labelFont]).width }.max() ?? 0
        return ceil(label + 3 + ("100%" as NSString).size(withAttributes: [.font: valueFont]).width)
    }()
    /// Space around the thin divider between the machine stats and the Claude quota.
    static let quotaGap: CGFloat = 9
    /// Room for the alert mark, added only while an alert shows.
    static let markWidth: CGFloat = 10

    static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .bold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)

    /// Left-aligned and sized to what it shows, so it sits right after CPU/RAM with no padding.
    /// Never narrower than the CLAUDE label, so "—·—" while the server is down keeps its width.
    static func textWidth(_ text: String) -> CGFloat {
        ceil(max((text as NSString).size(withAttributes: [.font: valueFont]).width,
                 ("CLAUDE" as NSString).size(withAttributes: [.font: labelFont, .kern: 0.6]).width))
    }

    static func quotaWidth(_ q: NowBadge) -> CGFloat {
        textWidth(q.quotaText) + (q.alertLevel == nil ? 1 : markWidth)
    }

    static func width(showStats: Bool, quota: NowBadge? = nil) -> CGFloat {
        guard showStats || quota != nil else { return glyphWidth }
        var inner = showStats ? statsWidth : 0
        if let quota { inner += (showStats ? quotaGap : 0) + quotaWidth(quota) }
        return 2 * (braceWidth + bracePad) + inner
    }

    /// `cpu`/`ram` are preformatted ("11%", "–"); ignored when `showStats` is false. `quota` nil = no quota section.
    static func make(showStats: Bool, cpu: String = "", ram: String = "", hot: Bool = false, quota: NowBadge? = nil) -> NSImage {
        let size = NSSize(width: width(showStats: showStats, quota: quota), height: height)
        let alert = quota?.alertLevel
        let template = !hot && alert == nil
        // Template: black = full opacity, macOS tints it. Otherwise labelColor, resolved while the button draws.
        let ink: NSColor = template ? .black : .labelColor
        let image = NSImage(size: size, flipped: false) { rect in
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
                .applying(.init(paletteColors: [ink]))
            func symbol(_ name: String) -> NSImage? {
                NSImage(systemSymbolName: name, accessibilityDescription: "Dev Tools")?.withSymbolConfiguration(config)
            }
            guard showStats || quota != nil else {
                // Nothing to show: the braces hold an ellipsis.
                if let glyph = symbol("ellipsis.curlybraces") {
                    let g = glyph.size
                    glyph.draw(in: NSRect(x: (rect.width - g.width) / 2, y: (rect.height - g.height) / 2,
                                          width: g.width, height: g.height))
                }
                return true
            }
            // `{` on the left and `}` on the right: each is one half of the curlybraces symbol, clipped.
            if let glyph = symbol("curlybraces") {
                let g = glyph.size, y = (rect.height - g.height) / 2
                for (clip, x) in [(NSRect(x: 0, y: 0, width: braceWidth, height: rect.height), CGFloat(0)),
                                  (NSRect(x: rect.width - braceWidth, y: 0, width: braceWidth, height: rect.height), rect.width - g.width)] {
                    NSGraphicsContext.saveGraphicsState()
                    clip.clip()
                    glyph.draw(in: NSRect(x: x, y: y, width: g.width, height: g.height))
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
            var x = braceWidth + bracePad

            if showStats {
                let color: NSColor = hot ? .systemRed : ink
                let x0 = x, x1 = x0 + statsWidth
                func row(_ label: String, _ value: String, baseline y: CGFloat) {
                    (label as NSString).draw(at: NSPoint(x: x0, y: y + 1),
                                             withAttributes: [.font: labelFont, .foregroundColor: color])
                    let attrs: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: color]
                    let text = value as NSString
                    text.draw(at: NSPoint(x: x1 - text.size(withAttributes: attrs).width, y: y), withAttributes: attrs)
                }
                row("CPU", cpu, baseline: 7.5)
                row("RAM", ram, baseline: -1.5)
                x = x1
            }

            if let q = quota {
                // Divider: CPU/RAM is this Mac, the rest is Claude. Same ink as the text, faint.
                if showStats {
                    ink.withAlphaComponent(0.3).setFill()
                    NSRect(x: x + (quotaGap - 1) / 2, y: 3, width: 1, height: rect.height - 6).fill()
                }
                let x0 = showStats ? x + quotaGap : x
                // Dimmed when the number is not current, unless an alert speaks for the icon (as in NOW).
                let dimText = q.dim && alert == nil
                let valueColor: NSColor = alert == "flood" ? Tones.crit : ink
                let label = NSAttributedString(string: "CLAUDE", attributes: [
                    .font: labelFont, .kern: 0.6, .foregroundColor: ink.withAlphaComponent(dimText ? 0.3 : 0.6),
                ])
                let value = NSAttributedString(string: q.quotaText, attributes: [
                    .font: valueFont, .foregroundColor: valueColor.withAlphaComponent(dimText ? 0.4 : 1),
                ])
                label.draw(at: NSPoint(x: x0, y: 8.5))
                value.draw(at: NSPoint(x: x0, y: -1.5))

                if let alert {
                    let bang = alert != "dot"
                    let d: CGFloat = bang ? 8 : 5
                    // Top right, just inside the closing brace.
                    let box = NSRect(x: rect.width - braceWidth - bracePad - d + 2, y: rect.height - d, width: d, height: d)
                    (bang ? Tones.crit : Tones.warn).setFill()
                    NSBezierPath(ovalIn: box).fill()
                    if bang {
                        let ex = NSAttributedString(string: "!", attributes: [
                            .font: NSFont.systemFont(ofSize: 6.5, weight: .heavy), .foregroundColor: NSColor.white,
                        ])
                        let es = ex.size()
                        ex.draw(at: NSPoint(x: box.midX - es.width / 2, y: box.midY - es.height / 2))
                    }
                }
            }
            return true
        }
        image.isTemplate = template
        return image
    }
}
