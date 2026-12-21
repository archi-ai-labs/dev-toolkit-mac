import SwiftUI

// The share sheet's own small icons, drawn here so they share one stroke and one size: who a Mac is (a shield),
// how it is reached (Tailscale's mark, the LAN), its code (a key), time (a clock), where files land (a tray) and
// the 60 seconds to answer (a ring that runs down).

/// How far the sender can be trusted: a shield, with a tick for your own Macs and "!" for a Mac never seen before.
struct ShieldIcon: View {
    let trust: ShareTrust
    var size: CGFloat = 16

    var body: some View {
        let tint = trust == .mine ? Tone.ok : trust == .stranger ? Tone.warn : Tone.quiet
        Canvas { c, s in
            let w = s.width, h = s.height
            var shield = Path()
            shield.move(to: CGPoint(x: w * 0.5, y: h * 0.06))
            shield.addLine(to: CGPoint(x: w * 0.88, y: h * 0.2))
            shield.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.95), control1: CGPoint(x: w * 0.88, y: h * 0.6), control2: CGPoint(x: w * 0.7, y: h * 0.82))
            shield.addCurve(to: CGPoint(x: w * 0.12, y: h * 0.2), control1: CGPoint(x: w * 0.3, y: h * 0.82), control2: CGPoint(x: w * 0.12, y: h * 0.6))
            shield.closeSubpath()
            c.fill(shield, with: .color(tint.opacity(0.18)))
            c.stroke(shield, with: .color(tint), style: StrokeStyle(lineWidth: w * 0.09, lineJoin: .round))
            var mark = Path()
            switch trust {
            case .mine:
                mark.move(to: CGPoint(x: w * 0.33, y: h * 0.5))
                mark.addLine(to: CGPoint(x: w * 0.46, y: h * 0.63))
                mark.addLine(to: CGPoint(x: w * 0.68, y: h * 0.38))
                c.stroke(mark, with: .color(tint), style: StrokeStyle(lineWidth: w * 0.1, lineCap: .round, lineJoin: .round))
            case .stranger:
                mark.move(to: CGPoint(x: w * 0.5, y: h * 0.3))
                mark.addLine(to: CGPoint(x: w * 0.5, y: h * 0.55))
                c.stroke(mark, with: .color(tint), style: StrokeStyle(lineWidth: w * 0.11, lineCap: .round))
                c.fill(Path(ellipseIn: CGRect(x: w * 0.44, y: h * 0.66, width: w * 0.12, height: w * 0.12)), with: .color(tint))
            case .known:
                c.fill(Path(ellipseIn: CGRect(x: w * 0.4, y: h * 0.4, width: w * 0.2, height: w * 0.2)), with: .color(tint))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Tailscale's own mark: nine dots, the middle row and the bottom middle one full.
struct TailscaleIcon: View {
    var size: CGFloat = 12
    var body: some View {
        Canvas { c, s in
            let d = s.width / 3.6, gap = (s.width - d * 3) / 2
            for row in 0..<3 { for col in 0..<3 {
                let full = row == 1 || (row == 2 && col == 1)
                let r = CGRect(x: CGFloat(col) * (d + gap), y: CGFloat(row) * (d + gap), width: d, height: d)
                c.fill(Path(ellipseIn: r), with: .color(Tone.ink.opacity(full ? 0.9 : 0.25)))
            } }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Small stroked icons in one weight.
struct ShareGlyph: View {
    enum Kind { case lan, key, clock, tray, speed }
    let kind: Kind
    var size: CGFloat = 12
    var color: Color = Tone.quiet

    var body: some View {
        Canvas { c, s in
            let w = s.width, h = s.height, line = StrokeStyle(lineWidth: max(1.2, w * 0.11), lineCap: .round, lineJoin: .round)
            var p = Path()
            switch kind {
            case .lan:
                // Three Macs joined at one point.
                let hub = CGPoint(x: w * 0.5, y: h * 0.55)
                for q in [CGPoint(x: w * 0.5, y: h * 0.14), CGPoint(x: w * 0.14, y: h * 0.86), CGPoint(x: w * 0.86, y: h * 0.86)] {
                    p.move(to: hub); p.addLine(to: q)
                    c.fill(Path(ellipseIn: CGRect(x: q.x - w * 0.13, y: q.y - w * 0.13, width: w * 0.26, height: w * 0.26)), with: .color(color))
                }
                c.fill(Path(ellipseIn: CGRect(x: hub.x - w * 0.09, y: hub.y - w * 0.09, width: w * 0.18, height: w * 0.18)), with: .color(color))
            case .key:
                p.addEllipse(in: CGRect(x: w * 0.06, y: h * 0.3, width: w * 0.4, height: h * 0.4))
                p.move(to: CGPoint(x: w * 0.46, y: h * 0.5)); p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.5))
                p.move(to: CGPoint(x: w * 0.8, y: h * 0.5)); p.addLine(to: CGPoint(x: w * 0.8, y: h * 0.7))
                p.move(to: CGPoint(x: w * 0.66, y: h * 0.5)); p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.64))
            case .clock:
                p.addEllipse(in: CGRect(x: w * 0.08, y: h * 0.08, width: w * 0.84, height: h * 0.84))
                p.move(to: CGPoint(x: w * 0.5, y: h * 0.28)); p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.5)); p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.62))
            case .tray:
                p.move(to: CGPoint(x: w * 0.5, y: h * 0.06)); p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.56))
                p.move(to: CGPoint(x: w * 0.3, y: h * 0.38)); p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.58)); p.addLine(to: CGPoint(x: w * 0.7, y: h * 0.38))
                p.move(to: CGPoint(x: w * 0.1, y: h * 0.6)); p.addLine(to: CGPoint(x: w * 0.1, y: h * 0.9)); p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.9)); p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.6))
            case .speed:
                p.addArc(center: CGPoint(x: w * 0.5, y: h * 0.66), radius: w * 0.42, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                p.move(to: CGPoint(x: w * 0.5, y: h * 0.66)); p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.38))
            }
            c.stroke(p, with: .color(color), style: line)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// An icon and a few words, the way the sheet shows a fact.
struct IconFact<I: View>: View {
    let icon: I, text: String
    var strong = false
    var body: some View {
        HStack(spacing: 5) {
            icon
            Text(text).font(.system(size: 12, weight: strong ? .semibold : .regular)).foregroundStyle(strong ? Tone.ink : Tone.quiet)
                .monospacedDigit().lineLimit(1)
        }
    }
}

/// The time left to answer, as a ring that runs down with the seconds in it.
struct CountdownRing: View {
    let until: Date
    var total: Double = 60

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { c in
            let left = max(0, until.timeIntervalSince(c.date))
            ZStack {
                Circle().stroke(Tone.pill, lineWidth: 2.5)
                Circle().trim(from: 0, to: min(1, left / total))
                    .stroke(left < 10 ? Tone.warn : Tone.quiet, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(left))").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Tone.quiet)
            }
            .frame(width: 26, height: 26)
            .accessibilityElement().accessibilityLabel(L("\(Int(left)) seconds left to answer", "còn \(Int(left)) giây để trả lời"))
        }
        .hint(L("Time left to answer; no answer counts as no", "Thời gian còn lại để trả lời; hết giờ coi như từ chối"))
    }
}

// MARK: Hover hints

/// A hint the pointer is resting on, and where.
struct ShareHint: Equatable {
    let text: String
    let anchor: Anchor<CGRect>
    static func == (a: ShareHint, b: ShareHint) -> Bool { a.text == b.text }
}

struct ShareHintKey: PreferenceKey {
    static let defaultValue: [ShareHint] = []
    static func reduce(value: inout [ShareHint], nextValue: () -> [ShareHint]) { value.append(contentsOf: nextValue()) }
}

/// Says what an icon or a title is after the pointer rests on it a moment. The system tooltip only shows in the
/// active window, and the buddy's panels never are one, so the sheet draws its own (`shareHints()`).
struct ShareHinted: ViewModifier {
    let text: String
    @State private var shown = false
    @State private var wait: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onHover { inside in
                wait?.cancel()
                if inside {
                    wait = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        if !Task.isCancelled { shown = true }
                    }
                } else { shown = false }
            }
            .onDisappear { wait?.cancel(); shown = false }
            .anchorPreference(key: ShareHintKey.self, value: .bounds) { shown ? [ShareHint(text: text, anchor: $0)] : [] }
            .accessibilityHint(text)
    }
}

extension View {
    func hint(_ text: String) -> some View { modifier(ShareHinted(text: text)) }

    /// Draws the hint being rested on: a small dark label under it, or over it near the bottom, kept inside the sheet.
    func shareHints() -> some View {
        overlayPreferenceValue(ShareHintKey.self) { hints in
            GeometryReader { g in
                if let h = hints.last {
                    let r = g[h.anchor]
                    let below = r.maxY + 34 < g.size.height
                    Text(h.text)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Tone.surface)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 220, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Tone.ink.opacity(0.92), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                        .alignmentGuide(.leading) { d in
                            -min(max(6, r.midX - d.width / 2), g.size.width - d.width - 6)
                        }
                        .alignmentGuide(.top) { d in below ? -(r.maxY + 6) : -(r.minY - d.height - 6) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}
