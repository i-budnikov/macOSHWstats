import Darwin
import Foundation

public struct HardwareSnapshot: Sendable {
    public let date: Date
    /// Loads are fractions in 0...1; CPU load, disk and network rates are nil on the first sample.
    public let cpuLoad: Double?
    public let perCoreLoad: [Double]
    public let cpuTemp: TemperatureReading?
    public let gpuTemp: TemperatureReading?
    public let gpuLoad: Double?
    public let memory: MemoryReading?
    public private(set) var disk: DiskReading
    public let network: NetworkReading
    /// Nil on Macs without a battery.
    public let batteryTemp: Double?
    public private(set) var fans: [FanReading]
    public private(set) var watts: Double?
    public let thermalState: ProcessInfo.ThermalState

    public mutating func apply(_ details: HardwareDetails) {
        fans = details.fans
        watts = details.watts
        disk = DiskReading(
            total: details.diskTotal,
            available: details.diskAvailable,
            readBytesPerSecond: disk.readBytesPerSecond,
            writeBytesPerSecond: disk.writeBytesPerSecond
        )
    }
}

/// Readings that only the open panel shows.
public struct HardwareDetails: Sendable, Equatable {
    public let fans: [FanReading]
    public let watts: Double?
    public let diskTotal: Int64?
    public let diskAvailable: Int64?
}

public actor HardwareSampler {
    private let smc: SMC?
    private let sensors: SensorSet
    private let host = mach_host_self()
    private var cpuTicks: [CPUTicks]?
    private var diskSample: (counters: [UInt64: DiskCounters], time: ContinuousClock.Instant)?
    private var networkSample: (counters: [String: NetworkCounters], time: ContinuousClock.Instant)?
    // The important-usage query costs several ms, far more than everything else here.
    private var capacity: (total: Int64?, available: Int64?, time: ContinuousClock.Instant)?
    private var diskImageCache: [UInt64: Bool] = [:]
    private var lastDetails: HardwareDetails?

    public init() {
        let smc = try? SMC()
        sensors = smc.map(SensorSet.init(smc:)) ?? SensorSet(cpu: [], gpu: [])
        self.smc = smc
    }

    /// With `detailed` off, the fans, power and disk capacity are the ones read last.
    public func sample(detailed: Bool = true) -> HardwareSnapshot {
        let ticks = readCPUTicks(host: host)
        var load: CPULoad?
        if let cpuTicks, let ticks { load = CPULoad(previous: cpuTicks, current: ticks) }
        cpuTicks = ticks

        let counters = readDiskCounters(imageCache: &diskImageCache)
        let now = ContinuousClock.now
        let rate = diskSample.flatMap {
            DiskRate(previous: $0.counters, current: counters, seconds: (now - $0.time) / .seconds(1))
        }
        diskSample = (counters, now)

        var networkRate: NetworkRate?
        if let counters = readNetworkCounters() {
            if let old = networkSample {
                networkRate = NetworkRate(previous: old.counters, current: counters, seconds: (now - old.time) / .seconds(1))
            }
            networkSample = (counters, now)
        }
        let details = if !detailed, let lastDetails { lastDetails } else { details() }

        return HardwareSnapshot(
            date: Date(),
            cpuLoad: load?.overall,
            perCoreLoad: load?.perCore ?? [],
            cpuTemp: temperature(sensors.cpu),
            gpuTemp: temperature(sensors.gpu),
            gpuLoad: readGPULoad(),
            memory: readMemory(host: host),
            disk: DiskReading(
                total: details.diskTotal,
                available: details.diskAvailable,
                readBytesPerSecond: rate?.read,
                writeBytesPerSecond: rate?.write
            ),
            network: NetworkReading(
                receivedBytesPerSecond: networkRate?.received,
                sentBytesPerSecond: networkRate?.sent
            ),
            batteryTemp: smc.flatMap { smc in
                SensorSet.batteryReading(["TB0T", "TB1T", "TB2T"].compactMap(smc.float))
            },
            fans: details.fans,
            watts: details.watts,
            thermalState: ProcessInfo.processInfo.thermalState
        )
    }

    /// Reads them now; the disk capacity at most every 15 s.
    public func details() -> HardwareDetails {
        let now = ContinuousClock.now
        if capacity.map({ now - $0.time >= .seconds(15) }) ?? true {
            let fresh = readDiskCapacity()
            capacity = (fresh.total, fresh.available, now)
        }
        let details = HardwareDetails(
            fans: smc?.fans() ?? [],
            watts: smc?.float("PSTR"),
            diskTotal: capacity?.total,
            diskAvailable: capacity?.available
        )
        lastDetails = details
        return details
    }

    private func temperature(_ keys: [String]) -> TemperatureReading? {
        guard let smc else { return nil }
        return SensorSet.reading(keys.compactMap(smc.float))
    }
}
