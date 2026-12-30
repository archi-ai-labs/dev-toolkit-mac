// ⌥⌘ and a flick on its own, to try beside the installed Dev Buddy (run.sh beside this folder). Opens nothing: the name turns dark.
// The menu bar shows ⌥⌘ and how often the names came up; Quit is there. It ends by itself after two hours.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Lang.override = .vi
MainActor.assumeIsolated {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.title = "⌥⌘"
    let menu = NSMenu(), last = NSMenuItem(title: L("Touch ⌥⌘ once, then flick the pointer", "Chạm ⌥⌘ một cái, rồi hất con trỏ"), action: nil, keyEquivalent: "")
    menu.addItem(last)
    menu.addItem(NSMenuItem(title: L("Quit the trial", "Thoát bản thử"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    item.menu = menu
    let flick = FlickSign()
    var picks = 0
    flick.elsewhere = { ["com.apple.screensharing", "com.apple.remotedesktop"].contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? "") }
    flick.onPick = { way in picks += 1; last.title = L("Picked \(picks) times, last \(FlickSign.name(way))", "Đã chọn \(picks) lần, gần nhất: \(FlickSign.name(way))") }
    flick.apply(on: true)
    Timer.scheduledTimer(withTimeInterval: 7200, repeats: false) { _ in exit(0) }
    withExtendedLifetime((item, flick)) { app.run() }
}
