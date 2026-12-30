import AppKit

// `DevTools --print`: one CPU/RAM reading, printed, then exit (checks the Stats code in the built app).
if CommandLine.arguments.contains("--print") {
    let first = Sampler.cpuTicks()
    Thread.sleep(forTimeInterval: 1)
    if let a = first, let b = Sampler.cpuTicks(), let cpu = CPUUsage.between(a, b) {
        print("CPU \(Fmt.percent(cpu.total)) (user \(Fmt.percent(cpu.user)), system \(Fmt.percent(cpu.system)))")
    } else { print("CPU unreadable") }
    if let m = Sampler.memory() {
        print("RAM \(Fmt.gb(m.used)) / \(Fmt.gb(m.total)) (\(Fmt.percent(m.usedPercent)))")
    } else { print("RAM unreadable") }
    exit(0)
}

// `DevTools --health …` (Mac Health, also `mac-health …`): readings, status, report, LaunchAgent. Never starts the
// menu bar app, so a reading run by launchd puts no second icon in the menu bar.
if let i = CommandLine.arguments.firstIndex(of: "--health") {
    exit(HealthCLI.main(Array(CommandLine.arguments.dropFirst(i + 1))))
}

// `DevTools --pointer-pictures FOLDER SCALE`: makes the pictures of the Archi beside the pointer and ends (Pointer/ArchiStudio.swift).
if let i = CommandLine.arguments.firstIndex(of: "--pointer-pictures") {
    exit(ArchiStudio.main(Array(CommandLine.arguments.dropFirst(i + 1))))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
