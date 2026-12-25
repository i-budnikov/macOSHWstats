import Foundation
import HWCore

func percent(_ value: Double?) -> String {
    value.map { String(format: "%.1f%%", $0 * 100) } ?? "n/a"
}

func temperature(_ value: TemperatureReading?) -> String {
    value.map { String(format: "avg %.1f °C, max %.1f °C", $0.average, $0.max) } ?? "n/a"
}

func gigabytes<T: BinaryInteger>(_ value: T?) -> String {
    value.map { String(format: "%.2f GiB (%.2f GB)", Double($0) / 1_073_741_824, Double($0) / 1e9) } ?? "n/a"
}

func rate(_ value: Double?) -> String {
    value.map { String(format: "%.2f MB/s", $0 / 1e6) } ?? "n/a"
}

func describe(_ snapshot: HardwareSnapshot) {
    print("--- \(snapshot.date.formatted(date: .omitted, time: .standard))")
    print("CPU load:   \(percent(snapshot.cpuLoad))")
    print("Per core:   \(snapshot.perCoreLoad.map { percent($0) }.joined(separator: " "))")
    print("CPU temp:   \(temperature(snapshot.cpuTemp))")
    print("GPU temp:   \(temperature(snapshot.gpuTemp))")
    print("GPU load:   \(percent(snapshot.gpuLoad))")
    if let memory = snapshot.memory {
        print("RAM used:   \(gigabytes(memory.used)) of \(gigabytes(memory.total))")
        print("RAM cached: \(gigabytes(memory.cached))")
        print("Swap used:  \(gigabytes(memory.swapUsed))")
        print("Pressure:   \(memory.pressure.map { "\($0)" } ?? "n/a")")
    } else {
        print("RAM:        n/a")
    }
    print("Disk:       \(gigabytes(snapshot.disk.available)) free of \(gigabytes(snapshot.disk.total))")
    print("Disk I/O:   read \(rate(snapshot.disk.readBytesPerSecond)), write \(rate(snapshot.disk.writeBytesPerSecond))")
    print("Network:    down \(rate(snapshot.network.receivedBytesPerSecond)), up \(rate(snapshot.network.sentBytesPerSecond))")
    print("Battery:    \(snapshot.batteryTemp.map { String(format: "%.1f °C", $0) } ?? "n/a")")
    if snapshot.fans.isEmpty { print("Fans:       none") }
    for fan in snapshot.fans {
        print(String(
            format: "Fan %d:      %.0f rpm (min %.0f, max %.0f, target %.0f) %@, %@",
            fan.id, fan.rpm, fan.min, fan.max, fan.target,
            fan.isSpinning ? "spinning" : "stopped", fan.isManual ? "manual" : "auto"
        ))
    }
    print("Power:      \(snapshot.watts.map { String(format: "%.1f W", $0) } ?? "n/a")")
    let thermal = switch snapshot.thermalState {
    case .nominal: "nominal"
    case .fair: "fair"
    case .serious: "serious"
    case .critical: "critical"
    @unknown default: "unknown"
    }
    print("Thermal:    \(thermal)")
}

let sampler = HardwareSampler()
let clock = ContinuousClock()

func timedSample() async {
    let start = clock.now
    let snapshot = await sampler.sample()
    let elapsed = (clock.now - start) / .milliseconds(1)
    describe(snapshot)
    print(String(format: "sample():   %.2f ms", elapsed))
    fflush(stdout)
}

await timedSample()
try await Task.sleep(for: .seconds(1))
await timedSample()
while CommandLine.arguments.contains("--loop") {
    try await Task.sleep(for: .seconds(2))
    await timedSample()
}
