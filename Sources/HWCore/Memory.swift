import Darwin

public enum MemoryPressure: Int32, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4
}

public struct MemoryReading: Sendable, Equatable {
    public let total: UInt64
    public let used: UInt64
    public let cached: UInt64
    public let swapUsed: UInt64?
    public let pressure: MemoryPressure?

    public static func current() -> MemoryReading? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        return readMemory(host: host)
    }
}

func readMemory(host: host_t) -> MemoryReading? {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let status = withUnsafeMutablePointer(to: &stats) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(host, HOST_VM_INFO64, $0, &count)
        }
    }
    guard status == KERN_SUCCESS, let total = sysctlValue("hw.memsize", UInt64(0)) else { return nil }
    let page = UInt64(getpagesize())
    let bytes = memoryBytes(
        internalPages: UInt64(stats.internal_page_count),
        purgeable: UInt64(stats.purgeable_count),
        wired: UInt64(stats.wire_count),
        compressor: UInt64(stats.compressor_page_count),
        external: UInt64(stats.external_page_count),
        pageSize: page
    )
    return MemoryReading(
        total: total,
        used: bytes.used,
        cached: bytes.cached,
        swapUsed: sysctlValue("vm.swapusage", xsw_usage())?.xsu_used,
        pressure: sysctlValue("kern.memorystatus_vm_pressure_level", Int32(0)).flatMap(MemoryPressure.init)
    )
}

/// "Used" is what Activity Monitor counts: app memory (internal − purgeable), wired and compressed.
func memoryBytes(
    internalPages: UInt64, purgeable: UInt64, wired: UInt64, compressor: UInt64, external: UInt64, pageSize: UInt64
) -> (used: UInt64, cached: UInt64) {
    let appPages = internalPages > purgeable ? internalPages - purgeable : 0
    return ((appPages + wired + compressor) * pageSize, (external + purgeable) * pageSize)
}
