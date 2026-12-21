import SwiftUI

// Hover hints for the buddy's windows: rest the pointer on an icon or a title and a small label says what it is.
// The system tooltip only shows in the active window, and the buddy's panels never are one.

/// A hint the pointer is resting on, and where.
struct BuddyHint: Equatable {
    let text: String
    let anchor: Anchor<CGRect>
    static func == (a: BuddyHint, b: BuddyHint) -> Bool { a.text == b.text }
}

struct BuddyHintKey: PreferenceKey {
    static let defaultValue: [BuddyHint] = []
    static func reduce(value: inout [BuddyHint], nextValue: () -> [BuddyHint]) { value.append(contentsOf: nextValue()) }
}

/// Says what an icon or a title is after the pointer rests on it a moment. The system tooltip only shows in the
/// active window, and the buddy's panels never are one, so each draws its own (`buddyHints()`).
struct BuddyHinted: ViewModifier {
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
            .anchorPreference(key: BuddyHintKey.self, value: .bounds) { shown ? [BuddyHint(text: text, anchor: $0)] : [] }
            .accessibilityHint(text)
    }
}

extension View {
    func hint(_ text: String) -> some View { modifier(BuddyHinted(text: text)) }

    /// Draws the hint being rested on: a small dark label under it, or over it near the bottom, kept inside the window.
    func buddyHints() -> some View {
        overlayPreferenceValue(BuddyHintKey.self) { hints in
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
