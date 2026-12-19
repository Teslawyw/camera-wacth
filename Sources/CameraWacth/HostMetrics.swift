import Darwin
import Foundation

struct HostTelemetry: Equatable {
    var cpuPercent: Double = 0
    var memoryUsedGB: Double = 0
    var memoryTotalGB: Double = 0
    var diskUsedGB: Double = 0
    var diskTotalGB: Double = 0
    var uptime: TimeInterval = 0
    var sampledAt: Date = Date()

    var memoryFraction: Double {
        memoryTotalGB > 0 ? min(1, memoryUsedGB / memoryTotalGB) : 0
    }

    var diskFraction: Double {
        diskTotalGB > 0 ? min(1, diskUsedGB / diskTotalGB) : 0
    }

    var uptimeText: String {
        let hours = Int(uptime) / 3600
        if hours >= 24 { return "\(hours / 24)天 \(hours % 24)小时" }
        return "\(hours)小时 \(Int(uptime) % 3600 / 60)分"
    }
}

/// Lightweight, local-only host telemetry for the Stats-inspired dashboard
/// strip. It never invokes a subprocess and never sends data anywhere.
final class HostMetricsSampler {
    private var previousBusyTicks: UInt64?
    private var previousTotalTicks: UInt64?

    func sample() -> HostTelemetry {
        let memory = memoryUsage()
        let disk = diskUsage()
        return HostTelemetry(
            cpuPercent: cpuUsage(),
            memoryUsedGB: memory.used,
            memoryTotalGB: memory.total,
            diskUsedGB: disk.used,
            diskTotalGB: disk.total,
            uptime: ProcessInfo.processInfo.systemUptime,
            sampledAt: Date()
        )
    }

    private func cpuUsage() -> Double {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &info,
            &infoCount
        )
        guard result == KERN_SUCCESS, let info else { return 0 }
        defer {
            let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }
        let stride = Int(CPU_STATE_MAX)
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for index in 0..<Int(cpuCount) {
            let base = index * stride
            let user = UInt64(max(0, info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(max(0, info[base + Int(CPU_STATE_IDLE)]))
            busy += user + system + nice
            total += user + system + nice + idle
        }
        defer {
            previousBusyTicks = busy
            previousTotalTicks = total
        }
        guard let previousBusyTicks, let previousTotalTicks, total > previousTotalTicks else {
            return 0
        }
        let deltaBusy = busy - previousBusyTicks
        let deltaTotal = total - previousTotalTicks
        guard deltaTotal > 0 else { return 0 }
        return min(100, max(0, Double(deltaBusy) / Double(deltaTotal) * 100))
    }

    private func memoryUsage() -> (used: Double, total: Double) {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        let gb = 1_073_741_824.0
        guard result == KERN_SUCCESS else {
            return (0, Double(totalBytes) / gb)
        }
        let pageSize = UInt64(vm_kernel_page_size)
        let usedPages = UInt64(stats.active_count)
            + UInt64(stats.inactive_count)
            + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        let used = min(totalBytes, usedPages * pageSize)
        return (Double(used) / gb, Double(totalBytes) / gb)
    }

    private func diskUsage() -> (used: Double, total: Double) {
        let gb = 1_073_741_824.0
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? home.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeTotalCapacityKey
        ]) else { return (0, 0) }
        let total = Int64(max(0, values.volumeTotalCapacity ?? 0))
        let free = max(0, values.volumeAvailableCapacityForImportantUsage ?? 0)
        return (Double(max(0, total - free)) / gb, Double(total) / gb)
    }
}
