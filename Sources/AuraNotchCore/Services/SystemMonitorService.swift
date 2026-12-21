import Foundation
import AppKit
// `mach_task_self_` is a C global; `@preconcurrency` keeps Mach port cleanup Swift 6 warning-free.
@preconcurrency import Darwin
import IOKit.ps

public struct SystemStatusSnapshot: Equatable, Sendable {
    public var cpuUsagePercent: Int
    public var memoryUsagePercent: Int
    public var diskFreeGB: Double
    public var batteryPercent: Int
    public var isCharging: Bool
    public var downloadSpeedText: String
    public var uploadSpeedText: String
    public var activeAppName: String
    public var activeAppBundleId: String

    public init(
        cpuUsagePercent: Int = 18,
        memoryUsagePercent: Int = 52,
        diskFreeGB: Double = 120.0,
        batteryPercent: Int = 92,
        isCharging: Bool = true,
        downloadSpeedText: String = "1.2 MB/s",
        uploadSpeedText: String = "180 KB/s",
        activeAppName: String = "Finder",
        activeAppBundleId: String = "com.apple.finder"
    ) {
        self.cpuUsagePercent = cpuUsagePercent
        self.memoryUsagePercent = memoryUsagePercent
        self.diskFreeGB = diskFreeGB
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
        self.downloadSpeedText = downloadSpeedText
        self.uploadSpeedText = uploadSpeedText
        self.activeAppName = activeAppName
        self.activeAppBundleId = activeAppBundleId
    }
}

@MainActor
public final class SystemMonitorService {
    private var previousRxBytes: UInt64 = 0
    private var previousTxBytes: UInt64 = 0
    private var previousSampleDate: Date = Date()

    public init() {
        let (rx, tx) = Self.readNetworkBytes()
        self.previousRxBytes = rx
        self.previousTxBytes = tx
        self.previousSampleDate = Date()
    }

    public func sampleCurrentStatus(currentFrontmostApp: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> SystemStatusSnapshot {
        let now = Date()
        let elapsed = max(0.5, now.timeIntervalSince(previousSampleDate))
        let (rx, tx) = Self.readNetworkBytes()

        let rxDelta = rx >= previousRxBytes ? Double(rx - previousRxBytes) / elapsed : 0
        let txDelta = tx >= previousTxBytes ? Double(tx - previousTxBytes) / elapsed : 0

        previousRxBytes = rx
        previousTxBytes = tx
        previousSampleDate = now

        let (battPct, charging) = Self.readBatteryState()
        let memPct = Self.readMemoryUsagePercent()
        let cpuPct = Self.readLoadAveragePercent()
        let diskFreeGB = Self.readAvailableDiskGB()

        let appName = currentFrontmostApp?.localizedName ?? "Finder"
        let bundleId = currentFrontmostApp?.bundleIdentifier ?? "com.apple.finder"

        return SystemStatusSnapshot(
            cpuUsagePercent: cpuPct,
            memoryUsagePercent: memPct,
            diskFreeGB: diskFreeGB,
            batteryPercent: battPct,
            isCharging: charging,
            downloadSpeedText: Self.formatThroughput(bytesPerSec: rxDelta),
            uploadSpeedText: Self.formatThroughput(bytesPerSec: txDelta),
            activeAppName: appName,
            activeAppBundleId: bundleId
        )
    }

    /// Reads Finder-equivalent available disk capacity (in GB) on the root volume using Apple's documented volume resource API.
    public static func readAvailableDiskGB(at url: URL = URL(fileURLWithPath: "/")) -> Double {
        if let vals = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) {
            if let important = vals.volumeAvailableCapacityForImportantUsage, important > 0 {
                return Double(important) / 1_000_000_000.0
            }
            if let avail = vals.volumeAvailableCapacity, avail > 0 {
                return Double(avail) / 1_000_000_000.0
            }
        }
        return 0
    }

    public static func formatThroughput(bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_048_576)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0f KB/s", bytesPerSec / 1024)
        } else {
            return String(format: "%.0f B/s", max(0, bytesPerSec))
        }
    }

    private static func readLoadAveragePercent() -> Int {
        var loadavg = [Double](repeating: 0.0, count: 3)
        guard getloadavg(&loadavg, 3) > 0 else { return 15 }
        let cores = max(1, ProcessInfo.processInfo.activeProcessorCount)
        let pct = Int(((loadavg[0] / Double(cores)) * 100.0).rounded())
        return min(max(pct, 4), 99)
    }

    private static func readMemoryUsagePercent() -> Int {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let hostPort = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, hostPort) }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 54 }
        let pageSize = UInt64(max(1, getpagesize()))
        let usedPages = UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        let usedBytes = usedPages * pageSize
        let totalBytes = max(1, ProcessInfo.processInfo.physicalMemory)
        let pct = Int((Double(usedBytes) / Double(totalBytes) * 100.0).rounded())
        return min(max(pct, 12), 98)
    }

    public static func readBatteryState() -> (percent: Int, isCharging: Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty else {
            return (100, true)
        }

        var fallbackBattery: (percent: Int, isCharging: Bool)? = nil
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let current = (desc[kIOPSCurrentCapacityKey as String] as? Int) ?? 100
            let maxCap = max(1, (desc[kIOPSMaxCapacityKey as String] as? Int) ?? 100)
            let percent = min(100, max(0, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
            let isChargingFlag = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let isOnAC = (desc[kIOPSPowerSourceStateKey as String] as? String) == (kIOPSACPowerValue as String)
            let isPluggedOrCharging = isChargingFlag || isOnAC
            let sourceType = desc[kIOPSTypeKey as String] as? String
            if sourceType == (kIOPSInternalBatteryType as String) {
                return (percent, isPluggedOrCharging)
            }
            if fallbackBattery == nil {
                fallbackBattery = (percent, isPluggedOrCharging)
            }
        }
        return fallbackBattery ?? (100, true)
    }

    private static func readNetworkBytes() -> (rx: UInt64, tx: UInt64) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return (0, 0)
        }
        defer { freeifaddrs(ifaddr) }

        var totalRx: UInt64 = 0
        var totalTx: UInt64 = 0

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let name = String(cString: current.pointee.ifa_name)
            // Only sum physical interfaces (en*) to avoid double-counting traffic routed through VPN utun* tunnels
            if name.hasPrefix("en"),
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = current.pointee.ifa_data {
                let netData = data.assumingMemoryBound(to: if_data.self).pointee
                totalRx &+= UInt64(netData.ifi_ibytes)
                totalTx &+= UInt64(netData.ifi_obytes)
            }
            ptr = current.pointee.ifa_next
        }
        return (totalRx, totalTx)
    }
}
