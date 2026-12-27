import SwiftUI

/// Talking back and forth, in place of the conversation: the buddy, one sentence, and the button that ends it.
struct TalkScreen: View {
    @ObservedObject var chat: BuddyChat
    @ObservedObject var talk: TalkMode

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            Portrait(look: chat.look, width: talk.flow.state == .waiting ? 84 : 128).accessibilityHidden(true)
            stage.padding(.top, 14).padding(.horizontal, 28)
            Spacer(minLength: 12)
            foot.padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Over the screen, so nothing under it moves; a click outside closes it.
        .overlay(alignment: .bottom) {
            if talk.picking {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.001).onTapGesture { talk.pick() }
                    // Above Stop, which is never covered.
                    answerers.padding(.horizontal, 24).padding(.bottom, talk.flow.live || talk.flow.state == .waiting ? 106 : 52)
                }
            }
        }
    }

    @ViewBuilder private var stage: some View {
        switch talk.flow.state {
        case .notice: notice
        case .waiting: waiting
        case .failed(let p): failed(p)
        default:
            VStack(spacing: 8) {
                TalkSign(kind: kind, meter: talk.meter)
                Text(name).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.updatesFrequently)
                Text(caption.text).font(.system(size: 16)).lineSpacing(4).multilineTextAlignment(.center)
                    .foregroundStyle(caption.quiet ? Tone.quiet : Tone.ink)
                    .lineLimit(6).truncationMode(.head)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .top).padding(.top, 4)
            }
        }
    }

    private var kind: TalkSign.Kind {
        switch talk.flow.state { case .settling, .thinking, .asking: .thinking; case .speaking: .speaking; default: .listening }
    }
    private var name: String {
        switch talk.flow.state {
        case .asking: L("Waiting for macOS", "Đang chờ macOS cho phép")
        case .settling, .thinking: L("Thinking", "Đang nghĩ")
        case .speaking: L("Speaking", "Đang nói")
        default: L("Listening", "Đang nghe")
        }
    }
    private var caption: (text: String, quiet: Bool) {
        switch talk.flow.state {
        case .speaking: (talk.saying, false)
        case .listening: (L("Just speak. I answer when you stop.", "Cứ nói, bạn ngừng là tôi trả lời."), true)
        case .asking: ("", true)
        default: (talk.flow.words, true)
        }
    }

    private var notice: some View {
        card {
            Text(L("Talk back and forth", "Nói chuyện qua lại")).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            fact("paperplane", chat.provider is OfflineProvider
                 ? L("When you stop speaking, I answer by myself, with no AI.", "Bạn ngừng nói là tôi tự trả lời, không dùng AI.")
                 : L("When you stop speaking, your words are sent by themselves to \(talk.answerer), \(talk.place).", "Bạn ngừng nói là câu đó tự gửi tới \(talk.answerer), \(talk.place)."))
            if !chat.provider.stays, !(chat.provider is OfflineProvider) {
                fact("creditcard", L("Each sentence counts towards your plan or your key.", "Mỗi câu đều tính vào gói hoặc khoá của bạn."))
            }
            fact("waveform", talk.soundHere ? L("The sound stays on this Mac.", "Âm thanh ở lại trên máy này.")
                 : L("The sound of what you say goes to Apple to become words.", "Tiếng bạn nói gửi tới Apple để thành chữ."))
            HStack(spacing: 8) {
                Choice(L("Start talking", "Bắt đầu nói"), main: true) { talk.agree() }
                Choice(L("Not now", "Để sau"), raised: true) { talk.stop() }
            }
            .padding(.top, 4)
        }
    }

    /// The very cards of the chat, with their own buttons.
    private var waiting: some View {
        VStack(spacing: 10) {
            Text(L("Waiting for your press", "Chờ bạn bấm")).font(.system(size: 17, weight: .semibold))
            Text(L("The microphone is off. A spoken yes does not count.", "Micro đang tắt. Nói “ừ” không tính là duyệt.")).font(.system(size: 13)).foregroundStyle(Tone.quiet).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(talk.asking) { l in
                        LineView(line: l, last: true, writing: false, look: chat.look, again: { chat.again() }, take: { chat.take($0, yes: $1) }, press: { chat.press($0) },
                                 pressed: { chat.pressed($0) }, takeAll: { chat.takeAll(in: l.id) }, takeDraft: { chat.takeDraft(in: l.id, yes: $0) })
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 240).fixedSize(horizontal: false, vertical: true)
            Choice(L("Leave it, keep talking", "Để đó, nói tiếp")) { talk.resume() }.font(.system(size: 13))
        }
    }

    private func failed(_ p: TalkFlow.Problem) -> some View {
        card {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: p == .quiet ? "mic.slash" : "exclamationmark.triangle").foregroundStyle(p == .quiet ? Tone.quiet : Tone.warn).accessibilityHidden(true)
                Text(TalkFlow.says(p)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if let u = TalkFlow.settings(p) { Choice(L("Open Settings…", "Mở Cài đặt…"), main: true) { NSWorkspace.shared.open(u) } }
                else if p != .noAnswerer { Choice(L("Keep talking", "Nói tiếp"), main: true) { talk.again() } }
                Choice(L("Back to the chat", "Về chat"), raised: true) { talk.stop() }
            }
        }
    }

    private func card(@ViewBuilder _ inside: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10, content: inside).font(.system(size: 14))
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Tone.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Tone.quiet).frame(width: 16).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
    }

    // MARK: The foot

    private var foot: some View {
        VStack(spacing: 8) {
            if talk.flow.live || talk.flow.state == .waiting {
                Button { talk.stop() } label: {
                    HStack(spacing: 8) { Image(systemName: "stop.fill").font(.system(size: 11)).accessibilityHidden(true); Text(L("Stop", "Dừng")).fontWeight(.semibold) }
                        .font(.system(size: 14)).frame(width: 150, height: 44).background(Tone.pill, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).hint(L("Closes the microphone at once (Esc)", "Tắt micro ngay (Esc)"))
            }
            if talk.flow.state == .speaking {
                Text(L("Speak over me and I stop", "Cứ nói chen vào là tôi im")).font(.system(size: 12)).foregroundStyle(Tone.quiet).frame(height: 28)
            } else { answerer }
        }
    }

    /// Who answers. With a model on this Mac and another AI in the chat, a press shows both.
    private var answerer: some View {
        Button { talk.pick() } label: {
            HStack(spacing: 5) {
                Text(chat.provider is OfflineProvider ? talk.answerer : "\(talk.answerer) · \(talk.place)").lineLimit(1).truncationMode(.middle)
                if talk.local != nil { Image(systemName: talk.picking ? "chevron.down" : "chevron.up").font(.system(size: 9, weight: .bold)).accessibilityHidden(true) }
            }
            .font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.horizontal, 10).frame(minHeight: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(talk.local == nil)
        .accessibilityLabel(L("Answered by \(talk.answerer), \(talk.place)", "Trả lời bằng \(talk.answerer), \(talk.place)"))
    }

    @ViewBuilder private var answerers: some View {
        if let l = talk.local {
            VStack(spacing: 2) {
                row(l.name, L("On this Mac, free", "Trên máy này, không tốn tiền"), on: talk.usesLocal) { talk.use(.here) }
                row(talk.chatModel, L("As in the chat; each sentence is sent by itself", "Như trong chat; mỗi câu tự gửi đi"), on: !talk.usesLocal) { talk.use(.chat) }
            }
            .padding(6).background(Tone.solid, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.line))
        }
    }
    private func row(_ name: String, _ about: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                    Text(about).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineLimit(1)
                }
                Spacer(minLength: 6)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).accessibilityHidden(true) }
            }
            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Three shapes for three states, so colour is never the only difference: bars that follow your voice, three dots, and
/// solid bars that follow its own.
struct TalkSign: View {
    enum Kind { case listening, thinking, speaking }
    var kind: Kind
    @ObservedObject var meter: TalkMeter
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            switch kind {
            case .thinking:
                TimelineView(.periodic(from: .now, by: still ? 3600 : 0.35)) { t in
                    let n = Int(t.date.timeIntervalSinceReferenceDate / 0.35) % 3
                    HStack(spacing: 6) { ForEach(0..<3, id: \.self) { i in Circle().frame(width: 7, height: 7).opacity(still || i == n ? 1 : 0.35) } }.foregroundStyle(Tone.quiet)
                }
            case .listening: bars([0.6, 1, 0.75, 0.5], base: 6, reach: 24, width: 4).foregroundStyle(Tone.accent)
            case .speaking: bars([1, 0.7, 0.9, 0.6, 1], base: 10, reach: 20, width: 5).foregroundStyle(Tone.ok)
            }
        }
        .frame(height: 32).accessibilityHidden(true)
    }
    private func bars(_ shape: [Double], base: Double, reach: Double, width: Double) -> some View {
        let l = still ? 0.3 : min(1, meter.level * 2.2)
        return HStack(spacing: 4) { ForEach(shape.indices, id: \.self) { i in Capsule().frame(width: width, height: base + reach * l * shape[i]) } }
            .animation(still ? nil : .easeOut(duration: 0.12), value: l)
    }
}
