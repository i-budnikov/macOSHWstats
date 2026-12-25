import Foundation
import Testing
@testable import HWCore

@Test func applyingDetailsKeepsTheRates() {
    var snapshot = HardwareSnapshot(
        date: Date(), cpuLoad: 0.5, perCoreLoad: [], cpuTemp: nil, gpuTemp: nil, gpuLoad: nil, memory: nil,
        disk: DiskReading(total: 1, available: 1, readBytesPerSecond: 10, writeBytesPerSecond: 20),
        network: NetworkReading(receivedBytesPerSecond: nil, sentBytesPerSecond: nil),
        batteryTemp: nil, fans: [], watts: nil, thermalState: .nominal
    )
    let fan = FanReading(id: 0, rpm: 2000, min: 1000, max: 5000, target: 2000, isManual: false)
    snapshot.apply(HardwareDetails(fans: [fan], watts: 12, diskTotal: 100, diskAvailable: 40))
    #expect(snapshot.fans == [fan])
    #expect(snapshot.watts == 12)
    #expect(snapshot.disk == DiskReading(total: 100, available: 40, readBytesPerSecond: 10, writeBytesPerSecond: 20))
    #expect(snapshot.cpuLoad == 0.5)
}

@Test func briefSamplesReuseTheLastDetails() async {
    let sampler = HardwareSampler()
    let first = await sampler.sample(detailed: false)
    #expect(first.disk.total != nil)

    let details = await sampler.details()
    try? await Task.sleep(for: .seconds(1))
    let brief = await sampler.sample(detailed: false)
    #expect(brief.fans == details.fans)
    #expect(brief.watts == details.watts)
    #expect(brief.disk.available == details.diskAvailable)
}
