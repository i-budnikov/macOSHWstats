import Darwin
import Foundation

public struct HardwareSnapshot: Sendable {
    public let date: Date
    /// Loads are fractions in 0...1; CPU and disk rates are nil on the first sample.
    public let cpuLoad: Double?
    public let perCoreLoad: [Double]
    public let cpuTemp: TemperatureReading?
    public let gpuTemp: TemperatureReading?
    public let gpuLoad: Double?
    public let memory: MemoryReading?
    public let disk: DiskReading
    public let fans: [FanReading]
    public let watts: Double?
    public let thermalState: ProcessInfo.ThermalState
}

public actor HardwareSampler {
    private let smc: SMC?
    private let sensors: SensorSet
    private let host = mach_host_self()
    private var cpuTicks: [CPUTicks]?
    private var diskSample: (counters: [UInt64: DiskCounters], time: ContinuousClock.Instant)?
    // The important-usage query costs several ms, far more than everything else here.
    private var capacity: (total: Int64?, available: Int64?, time: ContinuousClock.Instant)?

    public init() {
        let smc = try? SMC()
        sensors = smc.map { SensorSet(smc: $0, brand: sysctlString("machdep.cpu.brand_string") ?? "") }
            ?? SensorSet(cpu: [], gpu: [])
        self.smc = smc
    }

    public func sample() -> HardwareSnapshot {
        let ticks = readCPUTicks(host: host)
        var load: CPULoad?
        if let cpuTicks, let ticks { load = CPULoad(previous: cpuTicks, current: ticks) }
        cpuTicks = ticks

        let counters = readDiskCounters()
        let now = ContinuousClock.now
        let rate = diskSample.flatMap {
            DiskRate(previous: $0.counters, current: counters, seconds: (now - $0.time) / .seconds(1))
        }
        diskSample = (counters, now)
        if capacity.map({ now - $0.time >= .seconds(15) }) ?? true {
            let fresh = readDiskCapacity()
            capacity = (fresh.total, fresh.available, now)
        }

        return HardwareSnapshot(
            date: Date(),
            cpuLoad: load?.overall,
            perCoreLoad: load?.perCore ?? [],
            cpuTemp: temperature(sensors.cpu),
            gpuTemp: temperature(sensors.gpu),
            gpuLoad: readGPULoad(),
            memory: readMemory(host: host),
            disk: DiskReading(
                total: capacity?.total,
                available: capacity?.available,
                readBytesPerSecond: rate?.read,
                writeBytesPerSecond: rate?.write
            ),
            fans: smc?.fans() ?? [],
            watts: smc?.float("PSTR"),
            thermalState: ProcessInfo.processInfo.thermalState
        )
    }

    private func temperature(_ keys: [String]) -> TemperatureReading? {
        guard let smc else { return nil }
        return SensorSet.reading(keys.compactMap(smc.float))
    }
}
