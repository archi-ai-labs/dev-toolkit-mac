import AppKit
import SwiftUI

// "What agents changed", small and quiet beside the data itself: one line, which opens to the list with a way back for
// each. Shown only when there is something from the last week.

@MainActor
final class AgentChangesModel: ObservableObject {
    let area: AgentLog.Area
    private let core: () -> AgentCore?
    @Published private(set) var entries: [AgentEntry] = []
    @Published var open = false { didSet { resized() } }
    @Published private(set) var problem: String?
    /// The strip's height changed: whoever places it lays it out again.
    var resized: () -> Void = {}
    private var watch: NSObjectProtocol?

    init(area: AgentLog.Area, core: @escaping () -> AgentCore?) {
        self.area = area
        self.core = core
        watch = NotificationCenter.default.addObserver(forName: AgentLog.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        read()
    }

    func read() {
        let next = core()?.log.recent(area) ?? []
        guard next != entries else { return }
        entries = next
        resized()
    }

    func undo(_ id: String) {
        problem = core()?.undo(id)
        read()
        resized()
    }

    static let line: CGFloat = 30, row: CGFloat = 40, mostRows = 4
    var height: CGFloat {
        guard !entries.isEmpty else { return 0 }
        guard open else { return Self.line }
        return Self.line + CGFloat(min(entries.count, Self.mostRows)) * Self.row + (problem == nil ? 0 : 34) + 6
    }
}

struct AgentChangesView: View {
    @ObservedObject var m: AgentChangesModel

    private var title: String {
        let n = m.entries.count
        return L(n == 1 ? "1 change by an agent" : "\(n) changes by agents", "Agent đã đổi \(n) chỗ")
    }
    private static func when(_ at: Double) -> String {
        let d = Date(timeIntervalSince1970: at), f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "d/M HH:mm"
        return f.string(from: d)
    }

    var body: some View {
        if !m.entries.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button { m.open.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(m.open ? 90 : 0))
                        Text(title)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 12)).foregroundStyle(.secondary).frame(height: AgentChangesModel.line).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(m.open ? L("shown", "đang mở") : L("hidden", "đang đóng"))
                if m.open {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(m.entries) { e in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(e.words).font(.system(size: 12.5)).lineLimit(1)
                                        Text(L("\(e.client) (its own name) · \(Self.when(e.at))", "\(e.client) (tự xưng) · \(Self.when(e.at))"))
                                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    Button(L("Undo", "Hoàn tác")) { m.undo(e.id) }.controlSize(.small)
                                }
                                .frame(height: AgentChangesModel.row)
                            }
                        }
                    }
                    if let p = m.problem { Text(p).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(height: 34, alignment: .top) }
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
