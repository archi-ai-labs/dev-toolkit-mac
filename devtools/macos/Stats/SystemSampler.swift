import Foundation
import CoreWLAN
import IOKit
import SystemConfiguration

// Read-only network and disk readings. Everything here is local: no request leaves the Mac
// (the public IP lookup lives in DevTools.swift and only runs when the user clicks for it).

struct WiFiInfo {
    var rssi: Int          // dBm
    var noise: Int         // dBm
    var txRate: Double     // Mbps, link rate to the router
    var channel: Int
    var band: String
}

struct NetAddress {
    var iface: String
    var ip: String
    var label: String      // "Wi-Fi", "Ethernet", "Tailscale", "VPN", …
}

struct NetInfo {
    var primary: String?   // e.g. "en0"
    var kind: String       // "Wi-Fi", "Ethernet", "Offline"
    var router: String?
    var dns: [String]
    var addresses: [NetAddress]
    var wifi: WiFiInfo?
}

struct DiskInfo {
    var name: String
    var total: UInt64
    var free: UInt64       // "available for important usage", same as Finder (includes purgeable)
    var used: UInt64 { total > free ? total - free : 0 }
    var usedPercent: Double { total == 0 ? 0 : Double(used) / Double(total) * 100 }
}

enum SystemSampler {
    // MARK: Network

    static func net() -> NetInfo {
        let (primary, router) = globalIPv4()
        let wifiClient = CWWiFiClient.shared().interface()
        let wifiName = wifiClient?.interfaceName
        var wifi: WiFiInfo?
        if let w = wifiClient, w.powerOn(), w.rssiValue() != 0 {
            let ch = w.wlanChannel()
            wifi = WiFiInfo(rssi: w.rssiValue(), noise: w.noiseMeasurement(), txRate: w.transmitRate(),
                            channel: ch?.channelNumber ?? 0,
                            band: band(channel: ch?.channelNumber ?? 0, is6GHz: ch?.channelBand == .band6GHz))
        }
        let kind = primary == nil ? "Offline" : (primary == wifiName ? "Wi-Fi" : primary!.hasPrefix("en") ? "Ethernet" : "VPN")
        let addrs = addresses(primary: primary, wifiName: wifiName)
        return NetInfo(primary: primary, kind: kind, router: router, dns: dnsServers(),
                       addresses: addrs, wifi: wifi)
    }

    /// The interface in use: one question, for telling whether the rest has to be read again.
    static func primary() -> String? { globalIPv4().0 }

    /// Primary interface and router from the system configuration store (what `scutil` shows).
    private static func globalIPv4() -> (String?, String?) {
        guard let store = SCDynamicStoreCreate(nil, "DevTools" as CFString, nil, nil),
              let d = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        else { return (nil, nil) }
        return (d["PrimaryInterface"] as? String, d["Router"] as? String)
    }

    private static func dnsServers() -> [String] {
        guard let store = SCDynamicStoreCreate(nil, "DevTools" as CFString, nil, nil),
              let d = SCDynamicStoreCopyValue(store, "State:/Network/Global/DNS" as CFString) as? [String: Any]
        else { return [] }
        return d["ServerAddresses"] as? [String] ?? []
    }

    /// IPv4 addresses of every up, non-loopback interface; primary first.
    private static func addresses(primary: String?, wifiName: String?) -> [NetAddress] {
        var out: [NetAddress] = []
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return [] }
        defer { freeifaddrs(ifap) }
        var p = ifap
        while let a = p {
            defer { p = a.pointee.ifa_next }
            let flags = Int32(a.pointee.ifa_flags)
            guard let sa = a.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let name = String(cString: a.pointee.ifa_name), ip = String(cString: host)
            guard !ip.hasPrefix("169.254.") else { continue } // link-local, not useful
            let label = isCGNAT(ip) ? "Tailscale"
                : name == wifiName ? "Wi-Fi"
                : name.hasPrefix("en") ? "Ethernet"
                : name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") ? "VPN"
                : name.hasPrefix("bridge") ? "Bridge" : name
            out.append(NetAddress(iface: name, ip: ip, label: label))
        }
        return out.sorted { ($0.iface == primary ? 0 : 1, $0.iface) < ($1.iface == primary ? 0 : 1, $1.iface) }
    }

    /// Cumulative bytes in/out of one interface, 64-bit counters (same source as `netstat -ib`).
    /// Note: NET_RT_IFLIST2 / getifaddrs hand unprivileged callers counters truncated to 32 bits.
    static func netBytes(iface: String) -> (rx: UInt64, tx: UInt64)? {
        let index = if_nametoindex(iface)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var d = ifmibdata()
        var len = MemoryLayout<ifmibdata>.size
        guard sysctl(&mib, 6, &d, &len, nil, 0) == 0 else { return nil }
        return (d.ifmd_data.ifi_ibytes, d.ifmd_data.ifi_obytes)
    }

    // MARK: Disk

    static func disk() -> DiskInfo? {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity else { return nil }
        let free = v.volumeAvailableCapacityForImportantUsage ?? 0
        return DiskInfo(name: v.volumeName ?? "Disk", total: UInt64(total), free: UInt64(max(free, 0)))
    }

    /// Cumulative bytes read/written by all block storage drivers since boot (IOKit, read-only).
    static func diskBytes() -> (read: UInt64, written: UInt64)? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iter) }
        var read: UInt64 = 0, written: UInt64 = 0
        var svc = IOIteratorNext(iter)
        while svc != 0 {
            if let stats = IORegistryEntryCreateCFProperty(svc, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                written += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(svc)
            svc = IOIteratorNext(iter)
        }
        return (read, written)
    }

    /// SMART status of the boot disk ("Verified", "Failing", "Not Supported"), via `diskutil info -plist /`.
    /// Slow-ish (spawns a process): call off the main thread, rarely.
    static func smartStatus() -> String? {
        guard let data = HealthCollect.run("/usr/sbin/diskutil", ["info", "-plist", "/"], timeout: 30) else { return nil }
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist["SMARTStatus"] as? String
    }
}

private func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "" }
    return String(cString: buf)
}

// MARK: Per-core CPU and chip name (for the System tab's chip drawing)

enum CoreSampler {
    /// Cumulative (busy, total) ticks for each logical CPU.
    static func ticks() -> [(busy: UInt64, total: UInt64)]? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        return (0..<Int(count)).map { i in
            let b = i * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_USER)]))
            let sys = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)]))
            return (user + sys + nice, user + sys + nice + idle)
        }
    }

    /// Percent busy per core between two readings (0 when a counter went backwards).
    static func loads(_ a: [(busy: UInt64, total: UInt64)], _ b: [(busy: UInt64, total: UInt64)]) -> [Double] {
        zip(a, b).map { x, y in
            guard y.total > x.total, y.busy >= x.busy else { return 0 }
            return min(Double(y.busy - x.busy) / Double(y.total - x.total) * 100, 100)
        }
    }

    static let chipName: String = sysctlString("machdep.cpu.brand_string").replacingOccurrences(of: "Apple ", with: "")
}

// MARK: Which Mac this is (for the System tab drawing)

enum Machine {
    /// Marketing name, e.g. "MacBook Pro (16-inch, 2021)" (IODeviceTree:/product, Apple silicon). "" when absent.
    static let productName: String = {
        let e = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard e != 0 else { return "" }
        defer { IOObjectRelease(e) }
        guard let d = IORegistryEntryCreateCFProperty(e, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data,
              let s = String(data: d, encoding: .utf8) else { return "" }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespaces))
    }()

    /// Model identifier, e.g. "MacBookPro18,1".
    static let model: String = sysctlString("hw.model")

    static let kind = machineKind(name: productName, model: model)
}

// MARK: Battery (IORegistry AppleSmartBattery, read-only; nil on Macs without a battery)

struct BatteryInfo {
    var percent: Int
    var charging: Bool
    var onAC: Bool
    var full: Bool
    var minutesLeft: Int?      // to empty on battery, to full while charging
    var health: Double?        // full-charge capacity ÷ design capacity, %
    var cycles: Int?
    var temperature: Double?   // °C
}

enum BatterySampler {
    static func read() -> BatteryInfo? {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any],
              let cur = d["CurrentCapacity"] as? Int, let max = d["MaxCapacity"] as? Int, max > 0 else { return nil }
        let charging = d["IsCharging"] as? Bool ?? false
        let left = (d["TimeRemaining"] as? Int).flatMap { $0 > 0 && $0 < 6000 ? $0 : nil }
        var health: Double?
        if let full = (d["NominalChargeCapacity"] as? Int) ?? (d["AppleRawMaxCapacity"] as? Int),
           let design = d["DesignCapacity"] as? Int, design > 0 {
            health = min(Double(full) / Double(design) * 100, 100)
        }
        return BatteryInfo(percent: Int((Double(cur) / Double(max) * 100).rounded()),
                           charging: charging, onAC: d["ExternalConnected"] as? Bool ?? false,
                           full: d["FullyCharged"] as? Bool ?? false, minutesLeft: left,
                           health: health, cycles: d["CycleCount"] as? Int,
                           temperature: (d["Temperature"] as? Int).map { Double($0) / 100 })
    }
}
