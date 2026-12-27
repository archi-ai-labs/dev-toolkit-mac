import SwiftUI

// The pill under the box that says which AI answers, the small panel it opens (AI, model, how hard it thinks), the list of
// / commands while one is typed, and the buttons the chat offers under its own lines.

/// A connection's sign: a letter or symbol on a tinted circle.
struct Mark: View {
    var c: Connection, size: CGFloat = 22
    var body: some View {
        let tint = Color(red: Double(c.tint >> 16 & 0xFF) / 255, green: Double(c.tint >> 8 & 0xFF) / 255, blue: Double(c.tint & 0xFF) / 255)
        Text(c.mark).font(.system(size: size * 0.52, weight: .bold)).foregroundStyle(tint)
            .frame(width: size, height: size).background(tint.opacity(0.16), in: Circle()).accessibilityHidden(true)
    }
}

/// "✳ Opus 5.5 · Medium ⌄": which AI answers. Opens the picker.
struct ModelPill: View {
    @ObservedObject var chat: BuddyChat
    var body: some View {
        let c = Connection.of(chat.provider)
        Button { chat.picker = chat.picker == nil ? .main : nil; chat.checkTools() } label: {
            HStack(spacing: 6) {
                Mark(c: c, size: 18)
                Text(chat.modelName).lineLimit(1).truncationMode(.middle)
                if c.thinks { Text("· " + chat.effort.name).foregroundStyle(Tone.quiet).lineLimit(1) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Tone.quiet)
            }
            .font(.system(size: 12)).padding(.leading, 5).padding(.trailing, 10).frame(height: 28)
            .background(Tone.pill, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(chat.free ? L("Choose the AI", "Chọn AI") : L("Choose the AI. Picking one stops the current answer.", "Chọn AI. Chọn cái khác sẽ dừng câu đang trả lời."))
        .accessibilityLabel(L("AI: \(c.name), \(chat.modelName). Change", "AI: \(c.name), \(chat.modelName). Đổi"))
    }
}

/// The panel over the chat: AI and model one level down, how hard it thinks right here.
struct PickerCard: View {
    @ObservedObject var chat: BuddyChat
    @State private var query = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch chat.picker {
            case .ai?: ai
            case .model?: models
            default: main
            }
        }
        .padding(6).frame(width: 300)
        .background(Tone.solid, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.line))
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        .font(.system(size: 13))
    }

    private var main: some View {
        let c = Connection.of(chat.provider)
        return VStack(alignment: .leading, spacing: 2) {
            row(icon: AnyView(Mark(c: c, size: 20)), label: "AI", value: c.id == "claude" ? "Claude" : c.name) { chat.picker = .ai }
            if !chat.models.isEmpty || chat.modelID != nil {
                row(icon: AnyView(Image(systemName: "sparkles").foregroundStyle(Tone.quiet).frame(width: 20)), label: L("Model", "Mô hình"), value: chat.modelID == nil ? L("Default", "Mặc định") : chat.modelName) { chat.picker = .model }
            }
            let often = chat.often
            if !often.isEmpty {
                Divider().padding(.vertical, 6)
                Text(L("Used most", "Hay dùng")).font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.horizontal, 8).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ForEach(often, id: \.use.pick) { o in
                    Button { chat.picker = nil; chat.choose(provider: o.use.pick) } label: {
                        HStack(spacing: 10) {
                            Mark(c: o.by, size: 20)
                            Text(o.use.name).lineLimit(1).truncationMode(.middle)
                            if o.use.name != o.by.name { Text(o.by.name).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineLimit(1).layoutPriority(-1) }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).frame(height: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(Hover())
                }
            }
            if c.thinks {
                Divider().padding(.vertical, 6)
                HStack {
                    Label(L("Thinking", "Suy nghĩ"), systemImage: "lightbulb").foregroundStyle(Tone.ink)
                    Spacer()
                    Text(chat.effort.name).fontWeight(.semibold).foregroundStyle(Tone.ink)
                }
                .padding(.horizontal, 8)
                HStack(spacing: 8) {
                    Text(L("Fast", "Nhanh")).font(.system(size: 11)).foregroundStyle(Tone.quiet)
                    EffortSlider(effort: $chat.effort)
                    Text(L("Deep", "Kỹ")).font(.system(size: 11)).foregroundStyle(Tone.quiet)
                }
                .padding(.horizontal, 8).padding(.top, 4)
                Text(chat.effort.about).font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 4)
            }
        }
    }

    private var ai: some View {
        VStack(alignment: .leading, spacing: 2) {
            back("AI")
            ForEach(Connection.all.filter { chat.status($0).ok || $0.id == chat.provider.id }) { c in
                let on = c.id == chat.provider.id
                Button { chat.picker = nil; if !on { chat.use(c.id) } } label: {
                    HStack(spacing: 10) {
                        Mark(c: c, size: 22)
                        Text(c.name).lineLimit(1)
                        Text(hint(c)).foregroundStyle(Tone.quiet).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4)
                        if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)) }
                    }
                    .padding(.horizontal, 8).frame(height: 36).contentShape(Rectangle())
                }
                .buttonStyle(Hover())
            }
            Divider().padding(.vertical, 4)
            Button { chat.picker = nil; chat.setup() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape").foregroundStyle(Tone.quiet).frame(width: 22)
                    Text(L("Connect more AI", "Kết nối thêm AI"))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tone.quiet)
                }
                .padding(.horizontal, 8).frame(height: 36).contentShape(Rectangle())
            }
            .buttonStyle(Hover())
        }
    }

    /// A few words after the name: how it is paid for.
    private func hint(_ c: Connection) -> String {
        switch c.kind {
        case .tool: L("· your plan", "· gói của bạn")
        case .port: L("· your keys", "· khoá của bạn")
        case .key: L("· API key", "· khoá API")
        case .here: L("· this Mac", "· trên máy")
        case .server: "· " + (URL(string: BuddySettings.other.address)?.host ?? "")
        case .none: L("· no network", "· không cần mạng")
        }
    }

    private var models: some View {
        VStack(alignment: .leading, spacing: 2) {
            back(L("Model", "Mô hình"))
            let all = chat.models, free = chat.freeModels
            let q = query.trimmingCharacters(in: .whitespaces).lowercased()
            let list = q.isEmpty ? all : all.filter { $0.id.lowercased().contains(q) || $0.name.lowercased().contains(q) }
            if all.count > 12 {
                TextField(L("Find a model", "Tìm model"), text: $query)
                    .textFieldStyle(.plain).padding(.horizontal, 8).frame(height: 30)
                    .background(Tone.pill, in: RoundedRectangle(cornerRadius: 8, style: .continuous)).padding(.horizontal, 4).padding(.bottom, 4)
            }
            if all.isEmpty {
                Text(L("This AI picks its own model.", "AI này tự chọn mô hình.")).foregroundStyle(Tone.quiet).padding(8)
            } else {
                // A plain VStack: a lazy one reports no height of its own, so the list folded to nothing and no model could be picked.
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(list, id: \.id) { m in
                            Button { chat.choose(model: m.id); chat.picker = .main } label: {
                                HStack { Text(m.name).lineLimit(1).truncationMode(.middle); Spacer(minLength: 6)
                                    if free.contains(m.id) { Text(L("free", "miễn phí")).font(.system(size: 11)).foregroundStyle(Tone.quiet) }
                                    if m.id == chat.modelID { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)) } }
                                    .padding(.horizontal, 8).frame(height: 34).contentShape(Rectangle())
                            }
                            .buttonStyle(Hover())
                        }
                    }
                }
                .frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { chat.loadModels() }
    }

    private func back(_ title: String) -> some View {
        HStack(spacing: 6) {
            Button { chat.picker = .main } label: {
                HStack(spacing: 3) { Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold)); Text(L("Back", "Quay lại")) }
                    .foregroundStyle(Tone.quiet).frame(height: 28).padding(.horizontal, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(title).fontWeight(.semibold)
        }
        .padding(.bottom, 2)
    }

    private func row(icon: AnyView, label: String, value: String, go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                icon
                Text(label).foregroundStyle(Tone.quiet).frame(width: 64, alignment: .leading)
                Text(value).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tone.quiet)
            }
            .padding(.horizontal, 8).frame(height: 40).contentShape(Rectangle())
        }
        .buttonStyle(Hover())
    }
}

/// A row that lights up under the pointer.
struct Hover: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Lit(configuration: configuration) }
    private struct Lit: View {
        let configuration: ButtonStyle.Configuration
        @State private var over = false
        var body: some View {
            configuration.label
                .background(over || configuration.isPressed ? Tone.pill : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onHover { over = $0 }
        }
    }
}

/// While "/…" is typed: the commands it may be. A click runs one.
struct SlashList: View {
    @ObservedObject var chat: BuddyChat
    var body: some View {
        let list = ChatCommand.matching(chat.draft)
        // Only "/": the questions kept at hand too. Under a conversation they are here instead of over the box.
        let kept = chat.draft == "/" && !chat.lines.isEmpty && chat.run == nil && chat.ready && !chat.busy ? BuddySettings.presets : []
        if !list.isEmpty {
            // The whole list is taller than the window: it scrolls, and the box under it stays.
            ScrollView { VStack(alignment: .leading, spacing: 0) {
                if !kept.isEmpty {
                    ForEach(kept, id: \.self) { q in
                        Button { chat.draft = q; chat.send() } label: { Text(q).font(.system(size: 13)).lineLimit(1).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(Rectangle()) }
                            .buttonStyle(Hover())
                    }
                    Tone.line.frame(height: 1).padding(.horizontal, 10).padding(.vertical, 4)
                }
                ForEach(list, id: \.self) { c in
                    Button { chat.draft = "/" + c.rawValue; chat.send() } label: {
                        HStack(spacing: 10) {
                            Text("/" + c.rawValue).font(.system(size: 13, weight: .semibold, design: .monospaced)).frame(width: 74, alignment: .leading)
                            Text(c.about).foregroundStyle(Tone.quiet).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 13)).padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(Hover())
                }
            }.padding(4) }
            .frame(height: min(330, CGFloat(list.count + kept.count) * 32 + (kept.isEmpty ? 8 : 17)))
            .background(Tone.solid, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tone.line))
            .padding(.horizontal, 16)
        }
    }
}

/// Buttons that wrap to the next line when there is no more room.
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { y += row + spacing; x = 0; row = 0 }
            x += s.width + spacing; row = max(row, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}

extension Effort {
    /// The more it thinks, the brighter: grey for Auto, then blue through violet to a vivid pink.
    @MainActor var color: Color {
        let i = Double(Effort.allCases.firstIndex(of: self) ?? 0), n = Double(Effort.allCases.count - 1)
        return self == .auto ? Color(white: 0.6) : Color(hue: 0.6 + 0.32 * (i - 1) / (n - 1), saturation: 0.35 + 0.6 * i / n, brightness: 0.85 + 0.12 * i / n)
    }
}

/// One notch per thinking level, dragged or clicked; the filled part grows brighter the further it goes. Arrow keys and
/// VoiceOver step it like a slider.
struct EffortSlider: View {
    @Binding var effort: Effort
    private let all = Effort.allCases
    private var index: Int { all.firstIndex(of: effort) ?? 0 }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, knob: CGFloat = 18, run = w - knob, step = run / CGFloat(all.count - 1)
            let x = CGFloat(index) * step
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.pill).frame(height: 6)
                Capsule().fill(LinearGradient(colors: all.prefix(index + 1).map(\.color), startPoint: .leading, endPoint: .trailing))
                    .frame(width: x + knob / 2, height: 6).opacity(index == 0 ? 0 : 1)
                ForEach(all.indices, id: \.self) { i in
                    Circle().fill(i <= index ? Color.white.opacity(0.75) : Tone.quiet.opacity(0.5)).frame(width: 4, height: 4)
                        .offset(x: CGFloat(i) * step + knob / 2 - 2)
                }
                Circle().fill(.white).frame(width: knob, height: knob)
                    .overlay(Circle().strokeBorder(effort.color, lineWidth: 2))
                    .shadow(color: effort.color.opacity(index == 0 ? 0 : 0.6), radius: 4 + CGFloat(index))
                    .offset(x: x)
            }
            .frame(height: g.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let i = Int(((v.location.x - knob / 2) / step).rounded())
                let next = all[min(max(i, 0), all.count - 1)]
                if next != effort { effort = next }
            })
            .animation(.easeOut(duration: 0.18), value: effort)
        }
        .frame(height: 22)
        .accessibilityElement()
        .accessibilityLabel(L("Thinking", "Suy nghĩ"))
        .accessibilityValue(effort.name)
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: effort = all[min(index + 1, all.count - 1)]
            case .decrement: effort = all[max(index - 1, 0)]
            @unknown default: break
            }
        }
    }
}
