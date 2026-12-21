import Foundation
import IOKit

// Readings that used to need Homebrew tools (smartctl, batt), read straight from macOS. No sudo, no dialog.

/// NVMe SMART log of the internal SSD through IOKit's NVMe SMART plug-in, as smartctl reads it on macOS
/// (IOKit/storage/nvme/NVMeSMARTLibExternal.h). Swift cannot import that header, so the interface is laid out here.
enum NVMeSmart {
    /// IONVMeSMARTInterface up to SMARTReadData: IUnknown, version, revision, then the read call.
    private struct Interface {
        var reserved: UnsafeMutableRawPointer?
        var queryInterface: @convention(c) (UnsafeMutableRawPointer?, CFUUIDBytes, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> HRESULT
        var addRef: @convention(c) (UnsafeMutableRawPointer?) -> UInt32
        var release: @convention(c) (UnsafeMutableRawPointer?) -> UInt32
        var version: UInt16
        var revision: UInt16
        var smartReadData: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> IOReturn
    }
    // kIONVMeSMARTUserClientTypeID, kIONVMeSMARTInterfaceID, kIOCFPlugInInterfaceID
    private static let userClient = CFUUIDGetConstantUUIDWithBytes(nil, 0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F,
                                                                   0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F)
    private static let smartInterface = CFUUIDGetConstantUUIDWithBytes(nil, 0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF,
                                                                       0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6)
    private static let plugInInterface = CFUUIDGetConstantUUIDWithBytes(nil, 0xC2, 0x44, 0xE8, 0x58, 0x10, 0x9C, 0x11, 0xD4,
                                                                        0x91, 0xD4, 0x00, 0x50, 0xE4, 0xC6, 0x42, 0x6F)

    /// The 512-byte log of `disk` (the internal SSD is disk0), nil when it cannot be read. Walks up from the disk to
    /// the controller that offers SMART, so an external NVMe drive is never read in its place.
    static func readLog(disk: String = "disk0") -> [UInt8]? {
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, disk))
        while entry != 0 {
            let capable = IORegistryEntryCreateCFProperty(entry, "NVMe SMART Capable" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Bool ?? false
            if capable { defer { IOObjectRelease(entry) }; return read(entry) }
            var parent: io_registry_entry_t = 0
            let kr = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            entry = kr == KERN_SUCCESS ? parent : 0
        }
        return nil
    }

    private static func read(_ service: io_service_t) -> [UInt8]? {
        guard let userClient, let smartInterface, let plugInInterface else { return nil }
        var plug: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(service, userClient, plugInInterface, &plug, &score) == KERN_SUCCESS,
              let plug, let vtable = plug.pointee else { return nil }
        defer { IODestroyPlugInInterface(plug) }
        var raw: UnsafeMutableRawPointer?
        guard vtable.pointee.QueryInterface(plug, CFUUIDGetUUIDBytes(smartInterface), &raw) == S_OK, let raw else { return nil }
        let smart = raw.assumingMemoryBound(to: UnsafeMutablePointer<Interface>.self).pointee
        defer { _ = smart.pointee.release(raw) }
        var log = [UInt8](repeating: 0, count: 512)
        let ok = log.withUnsafeMutableBytes { smart.pointee.smartReadData(raw, $0.baseAddress) } == kIOReturnSuccess
        return ok ? log : nil
    }

    /// The fields smartctl shows, from the raw log (NVM Express 1.0c, 5.10.1.2). Counters are 128-bit; the low half is plenty.
    static func parse(_ log: [UInt8]) -> HealthSample.SSD? {
        guard log.count >= 512 else { return nil }
        func u64(_ at: Int) -> Double {
            Double((0..<8).reduce(UInt64(0)) { $0 | UInt64(log[at + $1]) << (8 * UInt64($1)) })
        }
        let kelvin = Int(log[1]) | Int(log[2]) << 8
        return HealthSample.SSD(percentUsed: Int(log[5]), spare: Int(log[3]), spareThreshold: Int(log[4]),
                                unitsWritten: u64(48), unitsRead: u64(32), powerOnHours: u64(128),
                                unsafeShutdowns: Int(u64(144)), mediaErrors: Int(u64(160)),
                                tempC: kelvin > 0 ? Double(kelvin - 273) : nil, powerCycles: Int(u64(112)),
                                criticalWarning: Int(log[0]), errorLogEntries: Int(u64(176)))
    }

    static func read() -> HealthSample.SSD? { readLog().flatMap(parse) }
}

/// The charge limit set in System Settings › Battery, read from PowerUI (the framework that setting uses; batt reads
/// it the same way). Private API: when it is gone in some macOS, the reading says "unknown" instead of failing.
enum ChargeLimitReader {
    enum Result: Equatable { case limit(Int), off, unknown }

    static func read() -> Result {
        guard dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW) != nil,
              let cls = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type else { return .unknown }
        let initSel = NSSelectorFromString("initWithClientName:"), enabledSel = NSSelectorFromString("isMCLCurrentlyEnabled:"),
            limitSel = NSSelectorFromString("getMCLLimitWithError:")
        guard cls.instancesRespond(to: initSel), cls.instancesRespond(to: enabledSel), cls.instancesRespond(to: limitSel),
              let allocated = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject else { return .unknown }
        typealias Init = @convention(c) (AnyObject, Selector, NSString) -> NSObject?
        typealias Ask = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> UInt64
        guard let client = unsafeBitCast(allocated.method(for: initSel), to: Init.self)(allocated, initSel, "DevTools") else { return .unknown }
        var error: NSError?
        let enabled = unsafeBitCast(client.method(for: enabledSel), to: Ask.self)(client, enabledSel, &error)
        guard error == nil else { return .unknown }
        guard enabled != 0 else { return .off }
        let limit = Int(unsafeBitCast(client.method(for: limitSel), to: Ask.self)(client, limitSel, &error) & 0xFF)   // returns a byte
        guard error == nil, (1...100).contains(limit) else { return .unknown }
        return limit >= 100 ? .off : .limit(limit)
    }
}
