import Testing
@testable import HWCore

private func ticks(_ user: UInt32, _ system: UInt32, _ idle: UInt32, _ nice: UInt32 = 0) -> CPUTicks {
    CPUTicks(user: user, system: system, idle: idle, nice: nice)
}

@Test func tickDeltaSurvivesWraparound() throws {
    let load = try #require(CPULoad(
        previous: [ticks(UInt32.max - 9, UInt32.max, UInt32.max - 49)],
        current: [ticks(20, 19, 0)]
    ))
    #expect(load.overall == 0.5)
}

@Test func zeroTickDelta() throws {
    let same = ticks(1, 2, 3)
    #expect(CPULoad(previous: [same], current: [same]) == nil)
    let load = try #require(CPULoad(previous: [same, same], current: [same, ticks(2, 2, 4)]))
    #expect(load.perCore == [0, 0.5])
}

@Test func overallIsWeightedByTicks() throws {
    let zero = ticks(0, 0, 0)
    let load = try #require(CPULoad(previous: [zero, zero], current: [ticks(10, 0, 0), ticks(0, 0, 90)]))
    #expect(load.perCore == [1, 0])
    #expect(load.overall == 0.1)
}

@Test func sensorFiltering() {
    #expect(SensorSet.reading([40.0, 14, 121, 50, 60]) == TemperatureReading(average: 55, max: 60))
    #expect(SensorSet.reading([15, 120])?.max == 120)
    #expect(SensorSet.reading([40.0, 14, 121]) == nil)
}

@Test func keySelectionForM1() {
    let set = SensorSet.select(brand: "Apple M1 Pro", keys: ["Tp09", "Tp0T", "Tp99", "Te05", "Tg05", "Tg99"]) { _ in "flt " }
    #expect(set == SensorSet(cpu: ["Tp09", "Tp0T"], gpu: ["Tg05"]))
}

@Test func keySelectionForOtherChips() {
    let keys = ["Tp99", "Te05", "Tg99", "Tg0x", "TB0T"]
    let set = SensorSet.select(brand: "Apple M4", keys: keys) { $0 == "Tg0x" ? "ui8 " : "flt " }
    #expect(set == SensorSet(cpu: ["Tp99", "Te05"], gpu: ["Tg99"]))
}

@Test func decoding() {
    #expect(SMC.decode(type: "flt ", bytes: [0x00, 0x00, 0x28, 0x42]) == 42)
    #expect(SMC.decode(type: "ui16", bytes: [0x01, 0x02]) == 258)
    #expect(SMC.decode(type: "ui16", bytes: [0x01]) == nil)
    #expect(SMC.decode(type: "ch8*", bytes: [0x01]) == nil)
}

@Test func diskRateClampsAndIgnoresNewDrives() throws {
    let rate = try #require(DiskRate(
        previous: [1: DiskCounters(read: 100, written: 500), 2: DiskCounters(read: 900, written: 900)],
        current: [1: DiskCounters(read: 300, written: 400), 3: DiskCounters(read: 5000, written: 5000)],
        seconds: 2
    ))
    #expect(rate.read == 100)
    #expect(rate.write == 0)
}

@Test func liveMemory() async throws {
    let memory = try #require(await HardwareSampler().sample().memory)
    #expect(memory.used > 0 && memory.used < memory.total)
}
