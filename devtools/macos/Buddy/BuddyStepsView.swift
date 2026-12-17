import SwiftUI

// What the buddy did while it answered, above the answer: a summary of its reasoning and each lookup, and the buttons
// it offers under the answer. Each state is said in words and with its own icon, not by colour alone.

/// The steps of one answer. Open while it works, folded to one line once the answer is there.
struct StepsView: View {
    var steps: [ToolStep]
    var thought: String
    var working: Bool
    @State private var open: Bool?
    @State private var seen: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var still
    private var shown: Bool { open ?? working }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(still ? nil : .easeOut(duration: 0.18)) { open = !shown } } label: {
                HStack(spacing: 6) {
                    if working { ProgressView().controlSize(.mini).accessibilityHidden(true) }
                    else { Image(systemName: steps.contains { $0.state == .failed } ? "exclamationmark.triangle" : "checkmark.circle").foregroundStyle(steps.contains { $0.state == .failed } ? Tone.warn : Tone.quiet).accessibilityHidden(true) }
                    Text(headline).lineLimit(1).truncationMode(.tail)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(shown ? 90 : 0)).accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12)).foregroundStyle(Tone.quiet).frame(minHeight: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(headline).accessibilityValue(shown ? L("shown", "đang mở") : L("hidden", "đang gập")).accessibilityHint(L("Shows each step", "Xem từng bước"))

            if shown {
                VStack(alignment: .leading, spacing: 4) {
                    if !thought.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Summary of its reasoning", "Tóm tắt suy nghĩ")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.quiet)
                            Text(thought).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineSpacing(2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.bottom, 4)
                    }
                    ForEach(steps) { s in row(s) }
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(Tone.line).frame(width: 1) }
            }
        }
    }

    private var headline: String {
        if working, let now = steps.last(where: { $0.state == .running }) { return now.title + "…" }
        if working { return steps.isEmpty ? L("Thinking…", "Đang nghĩ…") : L("Thinking about what it found…", "Đang xem kết quả…") }
        let n = steps.count, bad = steps.filter { $0.state == .failed }.count
        if steps.contains(where: { $0.state == .stopped }) { return L("Stopped after \(n) step\(n == 1 ? "" : "s")", "Đã dừng sau \(n) bước") }
        if n == 0 { return L("How it thought", "Cách nó nghĩ") }
        return L("Looked up \(n) thing\(n == 1 ? "" : "s")", "Đã tra \(n) mục") + (bad > 0 ? L(", \(bad) failed", ", \(bad) lỗi") : "")
    }

    private func row(_ s: ToolStep) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Button { guard !s.found.isEmpty else { return }; if seen.contains(s.id) { seen.remove(s.id) } else { seen.insert(s.id) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: s.icon).frame(width: 14).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                    Text(s.title).foregroundStyle(s.state == .running ? Tone.quiet : Tone.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    state(s.state)
                }
                .font(.system(size: 12)).frame(minHeight: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(s.found.isEmpty ? "" : L("Shows what was found", "Xem kết quả"))
            if seen.contains(s.id) {
                // All of what went to the model, in a box of its own that scrolls.
                ScrollView {
                    Text(s.found).font(.system(size: 11, design: .monospaced)).foregroundStyle(Tone.quiet).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                    .frame(maxHeight: 180)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tone.pill, in: RoundedRectangle(cornerRadius: BuddyTheme.now.inner * 0.5, style: .continuous))
                    .padding(.leading, 20)
            }
        }
    }

    @ViewBuilder private func state(_ s: ToolStep.State) -> some View {
        switch s {
        case .running: HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(L("running", "đang chạy")) }.font(.system(size: 11)).foregroundStyle(Tone.quiet)
        case .done: Label(L("done", "xong"), systemImage: "checkmark").font(.system(size: 11)).foregroundStyle(Tone.quiet)
        case .failed: Label(L("failed", "lỗi"), systemImage: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(Tone.warn)
        case .stopped: Label(L("stopped", "đã dừng"), systemImage: "stop.circle").font(.system(size: 11)).foregroundStyle(Tone.quiet)
        }
    }
}

/// A button the buddy offers under its answer. It says what it opens; pressing it is the only way anything happens.
struct ActionCard: View {
    var offer: ActionOffer
    var press: (ActionOffer.ID) -> Void
    private var theme: BuddyTheme { BuddyTheme.now }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).frame(width: 16).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(offer.label).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(note).font(.system(size: 11)).foregroundStyle(failed ? Tone.warn : Tone.quiet).lineLimit(2).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if offer.state == .open { Choice(offer.press, main: true) { press(offer.id) } }
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6)
        .background(theme == .warm ? Tone.solid : Tone.pill, in: RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous).strokeBorder(offer.state == .open ? Tone.line : .clear))
        .accessibilityElement(children: .contain).accessibilityLabel(L("Offered button: \(offer.label)", "Nút đề xuất: \(offer.label)"))
    }

    private var failed: Bool { if case .failed = offer.state { true } else { false } }
    private var note: String {
        switch offer.state {
        case .open: offer.shows
        case .done: L("Opened · ", "Đã mở · ") + offer.shows
        case .failed(let why): why.isEmpty ? L("Could not open it", "Không mở được") : why
        }
    }
    private var icon: String { switch offer.state { case .open: offer.icon; case .done: "checkmark"; case .failed: "exclamationmark.triangle" } }
    private var tint: Color { switch offer.state { case .open: Tone.accent; case .done: Tone.ok; case .failed: Tone.warn } }
}
