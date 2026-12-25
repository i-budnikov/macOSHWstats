import Foundation
import Testing
@testable import HWCore

private func memory(_ percent: UInt64, _ pressure: MemoryPressure = .normal) -> MemoryReading {
    MemoryReading(total: 100, used: percent, cached: 0, swapUsed: nil, pressure: pressure)
}

private struct Feed {
    var monitor = AlertMonitor()
    var time: TimeInterval = 0

    /// Feeds `count` equal samples 2 s apart and returns everything that fired.
    @discardableResult
    mutating func run(
        _ count: Int, cpu: Double? = 50, gpu: Double? = 50, battery: Double? = 30, memory: MemoryReading? = memory(50)
    ) -> [HardwareAlert] {
        var fired: [HardwareAlert] = []
        for _ in 0..<count {
            time += 2
            fired += monitor.update(cpu: cpu, gpu: gpu, battery: battery, memory: memory, at: time)
        }
        return fired
    }
}

@Test func alertNeedsFiveSamplesInARow() {
    var feed = Feed()
    let early = feed.run(4, cpu: 90)
    let fifth = feed.run(1, cpu: 90)
    #expect(early == [])
    #expect(fifth == [.cpuHot])
}

@Test func alertBoundaries() {
    var feed = Feed()
    let below = feed.run(10, cpu: 89.9, gpu: 89.9, battery: 44.9, memory: memory(94))
    let at = feed.run(5, cpu: 90, gpu: 90, battery: 45, memory: memory(95))
    #expect(below == [])
    #expect(at == HardwareAlert.allCases)
}

@Test(arguments: [50.0, nil] as [Double?])
func interruptionRestartsTheCount(interruption: Double?) {
    var feed = Feed()
    feed.run(4, cpu: 95)
    feed.run(1, cpu: interruption)
    let early = feed.run(4, cpu: 95)
    let fifth = feed.run(1, cpu: 95)
    #expect(early == [])
    #expect(fifth == [.cpuHot])
}

@Test func oneAlertPerEpisode() {
    var feed = Feed()
    feed.run(5, cpu: 95)
    let staying = feed.run(400, cpu: 95)
    feed.run(3, cpu: 85)
    let afterDip = feed.run(10, cpu: 95)
    feed.run(3, cpu: nil)
    let afterGap = feed.run(10, cpu: 95)
    #expect(staying == [])
    #expect(afterDip == [])
    #expect(afterGap == [])
}

@Test func recoveryRearmsAfterTheInterval() {
    var feed = Feed()
    feed.run(5, cpu: 95)
    feed.run(1, cpu: 80)
    feed.time += 600
    let notRecovered = feed.run(10, cpu: 95)
    feed.run(1, cpu: 79.9)
    let recovered = feed.run(5, cpu: 95)
    #expect(notRecovered == [])
    #expect(recovered == [.cpuHot])
}

@Test func rearmedAlertWaitsForTheInterval() {
    var feed = Feed()
    feed.run(5, cpu: 95)
    let firedAt = feed.time
    feed.run(1, cpu: 50)
    let tooSoon = feed.run(10, cpu: 95)
    feed.time = firedAt + 596
    let justBefore = feed.run(1, cpu: 95)
    let due = feed.run(1, cpu: 95)
    #expect(tooSoon == [])
    #expect(justBefore == [])
    #expect(due == [.cpuHot])
}

@Test(arguments: [
    (HardwareAlert.gpuHot, 80.0, 79.9), (.batteryHot, 42, 41.9),
])
func otherTemperaturesRearmOnlyWhenClearlyCooler(alert: HardwareAlert, held: Double, recovered: Double) {
    var feed = Feed()
    func run(_ count: Int, _ value: Double) -> [HardwareAlert] {
        alert == .gpuHot ? feed.run(count, gpu: value) : feed.run(count, battery: value)
    }
    #expect(run(5, 99) == [alert])
    feed.time += 600
    let afterHeld = run(1, held) + run(5, 99)
    let afterRecovery = run(1, recovered) + run(5, 99)
    #expect(afterHeld == [])
    #expect(afterRecovery == [alert])
}

@Test func criticalPressureRaisesAndBlocksRecovery() {
    var feed = Feed()
    let fired = feed.run(5, memory: memory(50, .critical))
    feed.time += 600
    feed.run(1, memory: memory(92))
    let notRecovered = feed.run(5, memory: memory(95))
    feed.run(1, memory: memory(89, .critical))
    let stillCritical = feed.run(5, memory: memory(95))
    feed.run(1, memory: memory(89, .warning))
    let recovered = feed.run(5, memory: memory(95))
    #expect(fired == [.memoryFull])
    #expect(notRecovered == [])
    #expect(stillCritical == [])
    #expect(recovered == [.memoryFull])
}

@Test func twoKindsFireTogether() {
    var feed = Feed()
    let fired = feed.run(5, cpu: 92, battery: 46)
    #expect(fired == [.cpuHot, .batteryHot])
}
