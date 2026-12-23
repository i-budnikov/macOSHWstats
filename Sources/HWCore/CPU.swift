import Darwin

struct CPUTicks: Sendable, Equatable {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32
}

struct CPULoad: Sendable, Equatable {
    let overall: Double
    let perCore: [Double]

    init?(previous: [CPUTicks], current: [CPUTicks]) {
        guard previous.count == current.count else { return nil }
        var busySum: UInt64 = 0
        var totalSum: UInt64 = 0
        var perCore: [Double] = []
        for (old, new) in zip(previous, current) {
            let busy = UInt64(new.user &- old.user) + UInt64(new.system &- old.system) + UInt64(new.nice &- old.nice)
            let total = busy + UInt64(new.idle &- old.idle)
            busySum += busy
            totalSum += total
            perCore.append(total == 0 ? 0 : Double(busy) / Double(total))
        }
        guard totalSum > 0 else { return nil }
        overall = Double(busySum) / Double(totalSum)
        self.perCore = perCore
    }
}

func readCPUTicks(host: host_t) -> [CPUTicks]? {
    var cpuCount: natural_t = 0
    var info: processor_info_array_t?
    var infoCount: mach_msg_type_number_t = 0
    guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
          let info
    else { return nil }
    defer {
        vm_deallocate(
            mach_task_self_,
            vm_address_t(bitPattern: info),
            vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
        )
    }
    return (0..<Int(cpuCount)).map { core in
        let base = core * Int(CPU_STATE_MAX)
        func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[base + Int(state)]) }
        return CPUTicks(
            user: tick(CPU_STATE_USER),
            system: tick(CPU_STATE_SYSTEM),
            idle: tick(CPU_STATE_IDLE),
            nice: tick(CPU_STATE_NICE)
        )
    }
}
