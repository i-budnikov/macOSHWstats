import Darwin
import Testing
@testable import HWCore

private func counters(_ received: UInt64, _ sent: UInt64) -> NetworkCounters {
    NetworkCounters(received: received, sent: sent)
}

@Test func networkRatePerSecond() {
    let rate = NetworkRate(
        previous: ["en0": counters(100, 10), "en1": counters(0, 0)],
        current: ["en0": counters(300, 50), "en1": counters(200, 0)],
        seconds: 2
    )
    #expect(rate?.received == 200)
    #expect(rate?.sent == 20)
}

@Test func networkRateClampsEachCounterAndIgnoresChangedInterfaces() {
    let rate = NetworkRate(
        previous: ["en0": counters(500, 10), "en1": counters(900, 900)],
        current: ["en0": counters(100, 30), "en5": counters(5000, 5000)],
        seconds: 1
    )
    #expect(rate?.received == 0)
    #expect(rate?.sent == 20)
}

@Test func networkRateNeedsElapsedTime() {
    #expect(NetworkRate(previous: [:], current: [:], seconds: 0) == nil)
}

@Test func onlyEnInterfacesAreCounted() {
    #expect(["en0", "en12"].allSatisfy(isPhysicalInterface))
    #expect(!["en", "lo0", "utun4", "awdl0", "bridge0", "enc0", "en0x"].contains(where: isPhysicalInterface))
}

@Test func batteryTemperatureFilter() {
    #expect(SensorSet.batteryReading([30.5, 30.7, 29]) == 30.7)
    #expect(SensorSet.batteryReading([0, -5, 100.1, 12]) == 12)
    #expect(SensorSet.batteryReading([40, 100]) == 100)
    #expect(SensorSet.batteryReading([0]) == nil)
    #expect(SensorSet.batteryReading([]) == nil)
}

@Test func liveNetworkCountersCoverEveryEnInterface() throws {
    let counters = try #require(readNetworkCounters())
    let list = try #require(if_nameindex())
    defer { if_freenameindex(list) }
    var names: Set<String> = []
    var entry = list
    while entry.pointee.if_index != 0, let name = entry.pointee.if_name {
        names.insert(String(cString: name))
        entry += 1
    }
    #expect(!counters.isEmpty)
    #expect(Set(counters.keys) == names.filter(isPhysicalInterface))
}
