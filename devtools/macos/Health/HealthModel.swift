import Foundation

// Mac Health: battery, SSD, RAM/swap and the processes that wear the disk, sampled every 15 minutes by a
// LaunchAgent (`DevTools --health collect`), kept in SQLite, shown under Máy › Sức khoẻ and by `mac-health`.
// This file is pure data and rules (no system calls), so Tests/Health can run it on made-up samples.

/// One reading. Counters are stored raw; rates come from two readings (HealthRules).
struct HealthSample: Codable, Equatable {
    var ts: Double                      // seconds since 1970
    var bootTime: Double                // kern.boottime: swap counters restart with it
    var battery: Battery?
    var ssd: SSD?
    var ssdError: String?               // why there is no SSD reading: "unreadable" ("missing" in readings from before 1.22, made with smartctl)
    var swapUsed: Double                // bytes
    var swapTotal: Double
    var swapouts: Double                // bytes swapped out since boot (pages × page size)
    var swapins: Double
    var compressions: Double            // pages compressed since boot
    var memFreePercent: Int?            // what `memory_pressure` prints as "System-wide memory free percentage"
    var ramTotal: Double
    var topRAM: [Proc] = []
    var topWrite: [Proc] = []           // by bytes written since the previous reading, not since the process started
    var skippedProcs = 0                // processes of other users (root…) that rusage cannot read without sudo
    var dockerMem: Double?              // bytes Docker Desktop gives its VM
    var chargeLimit: Int?               // System Settings › Battery limit; nil when off
    var missing: [String] = []          // what could not be read: "chargeLimit" ("smartctl", "batt" before 1.22)

    struct Battery: Codable, Equatable {
        var maxCapacity: Int?           // %, as System Information shows it (system_profiler)
        var condition: String?          // "Good", "Normal", "Service Recommended"…
        var cycles: Int?
        var designCycles: Int?
        var percent: Int
        var charging: Bool
        var onAC: Bool
        var tempC: Double?
        var designMAh: Int?             // charge it held new (BatteryData › DesignCapacity)
        var fullMAh: Int?               // charge a full battery holds now (BatteryData › NominalChargeCapacity)
        var voltageMV: Int?
        var amperageMA: Int?            // negative while the battery is draining
        var adapterW: Int?              // the charger's rating, when one is plugged in
    }

    struct SSD: Codable, Equatable {
        var percentUsed: Int
        var spare: Int                  // Available Spare, %
        var spareThreshold: Int?
        var unitsWritten: Double        // NVMe data units: 1 unit = 512 000 bytes
        var unitsRead: Double
        var powerOnHours: Double
        var unsafeShutdowns: Int?
        var mediaErrors: Int
        var tempC: Double?
        var powerCycles: Int?
        var criticalWarning: Int?       // NVMe bit field: 0 means no warning
        var errorLogEntries: Int?
    }

    struct Proc: Codable, Equatable {
        var key: String                 // "pid:start": a pid reused by another process is another key
        var name: String
        var app: String                 // the .app it belongs to ("Termius" for "Termius Helper (Renderer)")
        var footprint: Double           // bytes (ri_phys_footprint)
        var written: Double             // bytes written since the previous reading
    }
}

/// Every limit the alerts use. Stored as JSON next to the database; missing keys take the defaults.
struct HealthThresholds: Codable, Equatable {
    var intervalMinutes = 15
    var swapUsedGB = 8.0
    var swapOutGBPerDay = 20.0
    var procFootprintGB = 4.0
    var procGrowthGBPerHour = 1.0
    var ssdWriteGBPerDay = 200.0
    var ssdWearPercentPerWeek = 1
    var batteryCapacityPercent = 80
    var batteryTempC = 40.0
    var chargeAbovePercent = 85
    var uptimeDays = 7
    /// The same alert is not repeated within this many hours while it stays on.
    var repeatHours = 24

    init() {}
    /// A file that names only some keys keeps the defaults for the rest.
    init(from d: Decoder) throws {
        self.init()
        let c = try d.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ cur: inout T) { if let x = try? c.decodeIfPresent(T.self, forKey: k) { cur = x } }
        v(.intervalMinutes, &intervalMinutes); v(.swapUsedGB, &swapUsedGB); v(.swapOutGBPerDay, &swapOutGBPerDay)
        v(.procFootprintGB, &procFootprintGB); v(.procGrowthGBPerHour, &procGrowthGBPerHour)
        v(.ssdWriteGBPerDay, &ssdWriteGBPerDay); v(.ssdWearPercentPerWeek, &ssdWearPercentPerWeek)
        v(.batteryCapacityPercent, &batteryCapacityPercent); v(.batteryTempC, &batteryTempC)
        v(.chargeAbovePercent, &chargeAbovePercent); v(.uptimeDays, &uptimeDays); v(.repeatHours, &repeatHours)
        intervalMinutes = max(5, intervalMinutes)
    }
}

struct HealthAlert: Codable, Equatable {
    enum Level: String, Codable { case warn, bad }
    var key: String          // stable id for dedupe: "swap.used", "proc.ram:Termius"…
    var level: Level
    var title: String        // what is wrong, with the number
    var advice: String       // what to do about it
}
