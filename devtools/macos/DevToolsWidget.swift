// Dev Tools desktop / Notification Center widget (WidgetKit).
// Widgets cannot host text fields or web views, so this works with buttons and the clipboard:
//   - live local + UTC clock
//   - copy the current epoch (s / ms)
//   - convert the timestamp currently on the clipboard and show the result
//   - tap to open the full tool (Timestamp or JSON) in the menu bar panel
import WidgetKit
import SwiftUI
import AppIntents
import AppKit

private let store = UserDefaults.standard   // extension's own sandbox container
private let kind = "DevToolsWidget"

// MARK: - Timestamp parsing (same rules as the web tool: digit count picks s / ms / µs / ns, ObjectId → seconds)

func parseTimestamp(_ raw: String) -> Date? {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    if s.count == 24, s.allSatisfy(\.isHexDigit), let secs = UInt32(s.prefix(8), radix: 16) {
        return Date(timeIntervalSince1970: TimeInterval(secs))
    }
    let digits = s.hasPrefix("-") ? String(s.dropFirst()) : s
    if !digits.isEmpty, digits.allSatisfy(\.isNumber), let v = Double(s) {
        let div: Double = switch digits.count { case ...11: 1; case 12...14: 1e3; case 15...17: 1e6; default: 1e9 }
        return Date(timeIntervalSince1970: v / div)
    }
    let iso = ISO8601DateFormatter()
    for opts: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
        iso.formatOptions = opts
        if let d = iso.date(from: s) { return d }
    }
    return nil
}

func stamp(_ d: Date, utc: Bool = false) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = utc ? "yyyy-MM-dd HH:mm:ss 'UTC'" : "yyyy-MM-dd HH:mm:ss xxx"
    if utc { f.timeZone = TimeZone(identifier: "UTC") }
    return f.string(from: d)
}

// MARK: - Click feedback
// A widget cannot animate on its own, so each button stores a short-lived "flash" that the
// timeline shows for a few seconds (button turns green with a check mark). No sound.
let flashSeconds: TimeInterval = 4

func flash(_ id: String) {
    store.set(id, forKey: "flash")
    store.set(Date().timeIntervalSince1970, forKey: "flashAt")
}

// MARK: - Intents (run inside the widget extension when a button is clicked)

struct CopyEpochIntent: AppIntent {
    static let title: LocalizedStringResource = "Copy current epoch"
    @Parameter(title: "Milliseconds") var millis: Bool
    init() {}
    init(millis: Bool) { self.millis = millis }
    func perform() async throws -> some IntentResult {
        let now = Date().timeIntervalSince1970
        let text = millis ? String(Int64(now * 1000)) : String(Int64(now))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        store.set(text, forKey: "copied")
        flash(millis ? "ms" : "s")
        return .result()
    }
}

struct ConvertClipboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Convert timestamp on clipboard"
    func perform() async throws -> some IntentResult {
        let clip = NSPasteboard.general.string(forType: .string) ?? ""
        let input = String(clip.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if let d = parseTimestamp(clip) {
            store.set(input, forKey: "input")
            store.set(d.timeIntervalSince1970, forKey: "result")
            store.removeObject(forKey: "status")
            flash("convert")
        } else {
            store.removeObject(forKey: "input")
            store.set(input.isEmpty ? "Clipboard empty or not readable" : "Not a timestamp: \(input)", forKey: "status")
            flash("error")
        }
        return .result()
    }
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let input: String?
    let result: Date?
    let status: String?
    var flash: String? = nil
    var copied: String? = nil
}

struct Provider: TimelineProvider {
    func entry(_ date: Date = .now, flash: String? = nil) -> Entry {
        let input = store.string(forKey: "input")
        let r = store.object(forKey: "result") as? Double
        return Entry(date: date, input: input, result: input == nil ? nil : r.map { Date(timeIntervalSince1970: $0) },
                     status: store.string(forKey: "status"), flash: flash,
                     copied: store.string(forKey: "copied"))
    }
    func placeholder(in c: Context) -> Entry { Entry(date: .now, input: nil, result: nil, status: nil) }
    func getSnapshot(in c: Context, completion: @escaping (Entry) -> Void) { completion(entry()) }
    func getTimeline(in c: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // One entry per minute for an hour; the clocks themselves tick on their own.
        let now = Date()
        let start = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 / 60) * 60)
        var entries = (0..<60).map { entry(start.addingTimeInterval(Double($0) * 60)) }
        // Right after a click: show the flash now, then drop it after a few seconds.
        let at = store.double(forKey: "flashAt")
        if let id = store.string(forKey: "flash"), now.timeIntervalSince1970 - at < flashSeconds {
            let end = Date(timeIntervalSince1970: at + flashSeconds)
            entries.removeAll { $0.date <= end }
            entries.insert(entry(end), at: 0)
            entries.insert(entry(now, flash: id), at: 0)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Views

let teal = Color(red: 0x0B / 255, green: 0x7A / 255, blue: 0x83 / 255)

let green = Color(red: 0.13, green: 0.6, blue: 0.33)

struct Pill: View {
    let title: String; let icon: String
    var active = false
    var activeTitle = "Copied"
    var failed = false
    var body: some View {
        let tint = failed ? Color.orange : active ? green : teal
        Label(failed ? "No timestamp" : active ? activeTitle : title,
              systemImage: failed ? "exclamationmark.triangle.fill" : active ? "checkmark.circle.fill" : icon)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(tint.opacity(active || failed ? 0.22 : 0.14), in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(tint)
            .contentTransition(.symbolEffect(.replace))
    }
}

struct Clock: View {
    let date: Date
    let utc: Bool
    var body: some View {
        // WidgetKit renders entries ahead of time, so the time comes from the entry (one entry per minute).
        let f = DateFormatter()
        f.dateFormat = utc ? "HH:mm 'UTC'" : "HH:mm"
        if utc { f.timeZone = TimeZone(identifier: "UTC") }
        return Text(f.string(from: date))
            .font(.system(size: utc ? 13 : 22, weight: utc ? .regular : .semibold, design: .monospaced))
            .foregroundStyle(utc ? .secondary : .primary)
    }
}

struct ResultView: View {
    let e: Entry
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let input = e.input, let d = e.result {
                Text(input).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                Text(stamp(d)).font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
                Text(stamp(d, utc: true)).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text(e.status ?? "Copy a timestamp, then press Convert")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    let e: Entry
    var body: some View {
        switch family {
        case .systemSmall: small
        default: medium
        }
    }

    var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("{ }").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(teal)
            Spacer()
            Group {
                if let msg = flashMessage {
                    Text(verbatim: msg).foregroundStyle(e.flash == "error" ? Color.orange : green)
                } else {
                    Text(verbatim: "Epoch " + String(Int(e.date.timeIntervalSince1970))).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 10, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
            .contentTransition(.numericText())
        }
    }

    var flashMessage: String? {
        switch e.flash {
        case "s", "ms": e.copied
        case "convert": e.result.map { stamp($0) }
        case "error": e.status
        default: nil
        }
    }

    var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Clock(date: e.date, utc: false)
            Clock(date: e.date, utc: true)
            Spacer(minLength: 0)
            Button(intent: CopyEpochIntent(millis: false)) { Pill(title: "Copy epoch", icon: "doc.on.doc", active: e.flash == "s") }.buttonStyle(.plain)
            Button(intent: ConvertClipboardIntent()) { Pill(title: "Convert clip", icon: "arrow.left.arrow.right", active: e.flash == "convert", activeTitle: "Converted", failed: e.flash == "error") }.buttonStyle(.plain)
        }
    }

    var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                header
                Clock(date: e.date, utc: false)
                Clock(date: e.date, utc: true)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Link(destination: URL(string: "devtools://timestamp")!) { Pill(title: "Timestamp", icon: "clock") }
                    Link(destination: URL(string: "devtools://json")!) { Pill(title: "JSON", icon: "curlybraces") }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ResultView(e: e)
                Spacer(minLength: 0)
                Button(intent: ConvertClipboardIntent()) { Pill(title: "Convert clipboard", icon: "arrow.left.arrow.right", active: e.flash == "convert", activeTitle: "Converted", failed: e.flash == "error") }.buttonStyle(.plain)
                HStack(spacing: 6) {
                    Button(intent: CopyEpochIntent(millis: false)) { Pill(title: "Copy s", icon: "doc.on.doc", active: e.flash == "s") }.buttonStyle(.plain)
                    Button(intent: CopyEpochIntent(millis: true)) { Pill(title: "Copy ms", icon: "doc.on.doc", active: e.flash == "ms") }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct DevToolsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { e in
            WidgetView(e: e)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "devtools://timestamp"))
        }
        .configurationDisplayName("Dev Tools")
        .description("Epoch clock, copy epoch, convert the timestamp on your clipboard.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main struct DevToolsWidgets: WidgetBundle {
    var body: some Widget { DevToolsWidget() }
}
