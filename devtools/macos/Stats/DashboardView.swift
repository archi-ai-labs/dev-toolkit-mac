import AppKit

/// Top of the Dev Buddy right-click menu: a header plus a CPU card, a RAM card and a GPU card (load, temperatures, power).
/// Drawn with AppKit only; semantic colours so it follows light/dark mode.
/// Set the properties from the sampling timer: the view redraws itself, even while the menu is open.
final class DashboardView: NSView {
    var cpu: CPUUsage? { didSet { needsDisplay = true } }
    var cpuHistory: [Double] = [] { didSet { needsDisplay = true } }
    var memory: MemoryInfo? { didSet { needsDisplay = true } }
    var sensors: SensorReading? { didSet { needsDisplay = true } }
    var coreCount = ProcessInfo.processInfo.activeProcessorCount { didSet { needsDisplay = true } }

    private enum Layout {
        static let width: CGFloat = 300
        static let pad: CGFloat = 12        // view edge → card
        static let inset: CGFloat = 12      // card edge → content
        static let headerHeight: CGFloat = 30
        static let cpuHeight: CGFloat = 116
        static let ramHeight: CGFloat = 118
        static let gpuHeight: CGFloat = 92
        static let gap: CGFloat = 8
        static var height: CGFloat { headerHeight + cpuHeight + gap + ramHeight + gap + gpuHeight + 8 }
    }

    private enum Palette {
        static var user: NSColor { .systemBlue }
        static var system: NSColor { .systemRed }
        static var app: NSColor { .systemBlue }
        static var wired: NSColor { .systemOrange }
        static var compressed: NSColor { .systemPurple }
        static var cache: NSColor { .systemTeal }
        static var track: NSColor { .labelColor.withAlphaComponent(0.08) }
        static var card: NSColor { .labelColor.withAlphaComponent(0.05) }
        static var cardStroke: NSColor { .labelColor.withAlphaComponent(0.08) }

        static func accent(_ level: Level) -> NSColor {
            switch level {
            case .normal: return .systemBlue
            case .warm: return .systemOrange
            case .hot: return .systemRed
            }
        }

        /// Big numbers stay in the normal text colour until hot: orange text on the light card is hard to read.
        /// The warm state is shown by the badge next to the title instead.
        static func number(_ level: Level) -> NSColor {
            level == .hot ? .systemRed : .labelColor
        }
    }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height))
        autoresizingMask = [.width] // stretch to the menu's width
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        drawHeader()
        let cardWidth = bounds.width - Layout.pad * 2
        let cpuRect = NSRect(x: Layout.pad, y: Layout.headerHeight, width: cardWidth, height: Layout.cpuHeight)
        let ramRect = NSRect(x: Layout.pad, y: cpuRect.maxY + Layout.gap, width: cardWidth, height: Layout.ramHeight)
        let gpuRect = NSRect(x: Layout.pad, y: ramRect.maxY + Layout.gap, width: cardWidth, height: Layout.gpuHeight)
        drawCPU(in: cpuRect)
        drawRAM(in: ramRect)
        drawGPU(in: gpuRect)
    }

    // MARK: Header

    private func drawHeader() {
        let y: CGFloat = 8
        text("CPU · RAM · GPU", at: NSPoint(x: Layout.pad + 2, y: y), font: .systemFont(ofSize: 13, weight: .bold))
        var info = L("\(coreCount) cores", "\(coreCount) nhân")
        if let memory { info += " · \(Fmt.gb(memory.total)) RAM" }
        text(info, rightAt: bounds.width - Layout.pad - 2, y: y + 1,
             font: .systemFont(ofSize: 11, weight: .medium), color: .secondaryLabelColor)
    }

    // MARK: CPU card

    private func drawCPU(in card: NSRect) {
        drawCard(card)
        let inner = card.insetBy(dx: Layout.inset, dy: Layout.inset)
        let level = Level.cpu(queue: Sampler.queue(), celsius: sensors?.chipC, thermal: Sampler.thermal())   // the page's rule: trouble, not load

        drawTitle("CPU", symbol: "cpu", level: level, at: inner.origin)
        drawBigPercent(cpu.map { Fmt.percent($0.total) } ?? "–", level: level, rightAt: inner.maxX, y: inner.minY - 4)

        // Sparkline of the last samples.
        let chart = NSRect(x: inner.minX, y: inner.minY + 30, width: inner.width, height: 32)
        drawSparkline(cpuHistory, in: chart, color: Palette.accent(level))

        // User / system split.
        let bar = NSRect(x: inner.minX, y: chart.maxY + 8, width: inner.width, height: 6)
        drawStackedBar(in: bar, shares: [(cpu?.user ?? 0) / 100, (cpu?.system ?? 0) / 100],
                       colors: [Palette.user, Palette.system])

        let legendY = bar.maxY + 8
        let half = inner.width / 2
        drawLegend(L("User", "Người dùng"), cpu.map { Fmt.percent($0.user) } ?? "–", color: Palette.user,
                   in: NSRect(x: inner.minX, y: legendY, width: half - 8, height: 14))
        drawLegend(L("System", "Hệ thống"), cpu.map { Fmt.percent($0.system) } ?? "–", color: Palette.system,
                   in: NSRect(x: inner.minX + half + 8, y: legendY, width: half - 8, height: 14))
    }

    // MARK: RAM card

    private func drawRAM(in card: NSRect) {
        drawCard(card)
        let inner = card.insetBy(dx: Layout.inset, dy: Layout.inset)
        let level = Level.memory(used: memory?.usedPercent, pressure: Sampler.pressure())   // as on every page

        drawTitle("RAM", symbol: "memorychip", level: level, at: inner.origin)
        drawBigPercent(memory.map { Fmt.percent($0.usedPercent) } ?? "–", level: level, rightAt: inner.maxX, y: inner.minY - 4)

        let usage = memory.map { L("\(Fmt.gb($0.used)) / \(Fmt.gb($0.total)) used", "\(Fmt.gb($0.used)) / \(Fmt.gb($0.total)) đã dùng") } ?? L("unavailable", "không đọc được")
        text(usage, at: NSPoint(x: inner.minX, y: inner.minY + 22),
             font: .monospacedDigitSystemFont(ofSize: 11, weight: .regular), color: .secondaryLabelColor)

        let colors = [Palette.app, Palette.wired, Palette.compressed, Palette.cache]
        let bar = NSRect(x: inner.minX, y: inner.minY + 44, width: inner.width, height: 10)
        drawStackedBar(in: bar, shares: memory?.segments ?? [], colors: colors)

        let names = ["App", "Wired", L("Compressed", "Nén"), "Cache"]
        let values = memory.map { [$0.app, $0.wired, $0.compressed, $0.cached].map(Fmt.gb) } ?? ["–", "–", "–", "–"]
        let half = inner.width / 2
        for i in 0..<4 {
            let column = CGFloat(i % 2), row = CGFloat(i / 2)
            let rect = NSRect(x: inner.minX + column * (half + 8), y: bar.maxY + 10 + row * 19,
                              width: half - 8, height: 14)
            drawLegend(names[i], values[i], color: colors[i], in: rect)
        }
    }

    // MARK: GPU card: load, then four small readings

    private func drawGPU(in card: NSRect) {
        drawCard(card)
        let inner = card.insetBy(dx: Layout.inset, dy: Layout.inset)
        let busy = sensors?.gpu
        let level = Level.gpu(celsius: sensors?.gpuC, thermal: Sampler.thermal())

        drawTitle("GPU", symbol: "display", level: level, at: inner.origin)
        drawBigPercent(busy.map(Fmt.percent) ?? "–", level: level, rightAt: inner.maxX, y: inner.minY - 4)

        let bar = NSRect(x: inner.minX, y: inner.minY + 30, width: inner.width, height: 6)
        drawStackedBar(in: bar, shares: [(busy ?? 0) / 100], colors: [Palette.accent(level)])

        func deg(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))°" } ?? "–" }
        let cells: [(String, String, Level)] = [
            (L("Chip", "Chip"), deg(sensors?.chipC), Level.of(sensors?.chipC, Level.chipHeat)),
            ("GPU", deg(sensors?.gpuC), Level.of(sensors?.gpuC, Level.chipHeat)),
            ("SSD", deg(sensors?.ssdC), Level.of(sensors?.ssdC, Level.ssdHeat)),
            (L("Power", "Điện"), sensors?.watts.map { String(format: "%.0f W", $0) } ?? "–", .normal),
        ]
        let w = inner.width / CGFloat(cells.count)
        for (i, c) in cells.enumerated() {
            let x = inner.minX + CGFloat(i) * w
            text(c.0, at: NSPoint(x: x, y: bar.maxY + 8), font: .systemFont(ofSize: 10), color: .secondaryLabelColor)
            text(c.1, at: NSPoint(x: x, y: bar.maxY + 21), font: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                 color: c.2 == .normal ? .labelColor : Palette.accent(c.2))
        }
    }

    // MARK: Pieces

    private func drawCard(_ rect: NSRect) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        Palette.card.setFill()
        path.fill()
        Palette.cardStroke.setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }

    private func drawTitle(_ title: String, symbol: String, level: Level, at origin: NSPoint) {
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(.init(paletteColors: [.secondaryLabelColor]))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            let size = image.size
            image.draw(in: NSRect(x: origin.x, y: origin.y + (15 - size.height) / 2, width: size.width, height: size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let titleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
        text(title, at: NSPoint(x: origin.x + 19, y: origin.y), font: titleFont, color: .secondaryLabelColor)

        guard level != .normal else { return }
        let label = level == .hot ? L("Critical", "Nguy hiểm") : L("Needs attention", "Cần chú ý")   // the page's words
        let color = Palette.accent(level)
        let badgeFont = NSFont.systemFont(ofSize: 10, weight: .bold)
        let titleWidth = (title as NSString).size(withAttributes: [.font: titleFont]).width
        let width = (label as NSString).size(withAttributes: [.font: badgeFont]).width + 12
        let badge = NSRect(x: origin.x + 19 + titleWidth + 6, y: origin.y, width: width, height: 15)
        color.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 7.5, yRadius: 7.5).fill()
        // Darken (light mode) / lighten (dark mode) the accent towards the text colour for contrast.
        text(label, at: NSPoint(x: badge.minX + 6, y: badge.minY + 1), font: badgeFont,
             color: color.blended(withFraction: 0.35, of: .labelColor) ?? color)
    }

    private func drawBigPercent(_ value: String, level: Level, rightAt x: CGFloat, y: CGFloat) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .bold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 24) } ?? font
        text(value, rightAt: x, y: y, font: rounded, color: Palette.number(level))
    }

    private func drawSparkline(_ values: [Double], in rect: NSRect, color: NSColor) {
        // Faint guides at 0 / 50 / 100 %.
        Palette.track.setStroke()
        for f in [0.0, 0.5, 1.0] {
            let y = rect.maxY - rect.height * f
            let guide = NSBezierPath()
            guide.move(to: NSPoint(x: rect.minX, y: y))
            guide.line(to: NSPoint(x: rect.maxX, y: y))
            guide.lineWidth = 0.5
            guide.stroke()
        }
        guard values.count >= 2 else { return }

        // Right-aligned: the newest sample is at the right edge, a fresh app fills in from the right.
        let capacity = max(values.count, 60)
        let step = rect.width / CGFloat(capacity - 1)
        let startX = rect.maxX - step * CGFloat(values.count - 1)
        let points = values.enumerated().map { i, v in
            NSPoint(x: startX + step * CGFloat(i), y: rect.maxY - rect.height * CGFloat(v / 100))
        }

        let line = NSBezierPath()
        line.move(to: points[0])
        points.dropFirst().forEach { line.line(to: $0) }

        let area = line.copy() as! NSBezierPath
        area.line(to: NSPoint(x: points.last!.x, y: rect.maxY))
        area.line(to: NSPoint(x: points[0].x, y: rect.maxY))
        area.close()
        NSGradient(starting: color.withAlphaComponent(0.35), ending: color.withAlphaComponent(0.02))?
            .draw(in: area, angle: -90)

        color.setStroke()
        line.lineWidth = 1.5
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        line.stroke()

        // Dot on the newest sample.
        let last = points.last!
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)).fill()
    }

    private func drawStackedBar(in rect: NSRect, shares: [Double], colors: [NSColor]) {
        let radius = rect.height / 2
        let track = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        Palette.track.setFill()
        track.fill()

        NSGraphicsContext.saveGraphicsState()
        track.addClip()
        var x = rect.minX
        for (share, color) in zip(shares, colors) where share > 0 {
            let width = rect.width * CGFloat(min(share, 1))
            color.setFill()
            NSRect(x: x, y: rect.minY, width: width, height: rect.height).fill()
            x += width
            // Hairline gap between segments.
            NSColor.windowBackgroundColor.withAlphaComponent(0.6).setFill()
            NSRect(x: x - 0.5, y: rect.minY, width: 1, height: rect.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawLegend(_ name: String, _ value: String, color: NSColor, in rect: NSRect) {
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.midY - 3.5, width: 7, height: 7), xRadius: 2, yRadius: 2).fill()
        text(name, at: NSPoint(x: rect.minX + 12, y: rect.minY),
             font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        text(value, rightAt: rect.maxX, y: rect.minY,
             font: .monospacedDigitSystemFont(ofSize: 11, weight: .medium), color: .labelColor)
    }

    private func text(_ string: String, at point: NSPoint, font: NSFont, color: NSColor = .labelColor) {
        (string as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: color])
    }

    private func text(_ string: String, rightAt x: CGFloat, y: CGFloat, font: NSFont, color: NSColor = .labelColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let width = (string as NSString).size(withAttributes: attrs).width
        (string as NSString).draw(at: NSPoint(x: x - width, y: y), withAttributes: attrs)
    }
}
