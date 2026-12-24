import Testing
@testable import HWCore

@Test func guardEntryBoundaries() {
    #expect(FanGuard.canEnter(.off, cpuAverage: 64.9) == nil)
    #expect(FanGuard.canEnter(.off, cpuAverage: 65) == .tooHot(cpu: 65, limit: 65))
    #expect(FanGuard.canEnter(.manual(0.5), cpuAverage: 94.9) == nil)
    #expect(FanGuard.canEnter(.manual(0.5), cpuAverage: 95) == .tooHot(cpu: 95, limit: 95))
    #expect(FanGuard.canEnter(.off, cpuAverage: nil) == .noTemperature)
    #expect(FanGuard.canEnter(.manual(0), cpuAverage: nil) == .noTemperature)
    #expect(FanGuard.canEnter(.max, cpuAverage: nil) == nil)
    #expect(FanGuard.canEnter(.auto, cpuAverage: 110) == nil)
}

@Test(arguments: [(FanMode.off, 75.0), (.manual(0.3), 95)])
func guardTripBoundaries(mode: FanMode, limit: Double) {
    var fanGuard = FanGuard()
    let below = fanGuard.check(mode, cpuAverage: limit - 0.1)
    let at = fanGuard.check(mode, cpuAverage: limit)
    #expect(below == nil)
    #expect(at == .overheated(cpu: limit))
}

@Test func guardTripsOnTwoMissedReadingsInARow() {
    var fanGuard = FanGuard()
    let trips = [nil, 50, nil, nil].map { fanGuard.check(.off, cpuAverage: $0) }
    #expect(trips == [nil, nil, nil, .noTemperature])
    for mode in [FanMode.auto, .max] {
        var idle = FanGuard()
        let results = [nil, nil, 120].map { idle.check(mode, cpuAverage: $0) }
        #expect(results == [nil, nil, nil])
    }
}

private final class FakeFans: FanHardware {
    var values: [String: Double] = [
        "FNum": 2, "F0Md": 0, "F1Md": 0, "F0Mn": 1000, "F0Mx": 5000, "F1Mn": 1200, "F1Mx": 6000,
    ]
    var writes: [String] = []
    var refusals: [String: Int] = [:]

    func float(_ key: String) -> Double? { values[key] }

    func write(_ key: String, _ bytes: [UInt8]) throws {
        let value = bytes.count == 4
            ? Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
            : Double(bytes[0])
        writes.append("\(key)=\(Int(value))")
        if let left = refusals["\(key)=\(Int(value))"], left > 0 {
            refusals["\(key)=\(Int(value))"] = left - 1
            throw SMCError.result(0x82)
        }
        values[key] = value
    }
}

@Test func fanWriteOrderAndTargets() throws {
    let fans = FakeFans()
    let controller = FanController(hardware: fans)
    try controller.apply(.manual(0.5))
    #expect(fans.writes == ["F0Md=1", "F0Tg=3000", "F1Md=1", "F1Tg=3600"])
    #expect(controller.isStillManual())
    fans.values["F1Md"] = 0
    #expect(!controller.isStillManual())

    fans.writes = []
    try controller.apply(.off)
    try controller.apply(.max)
    try controller.apply(.manual(7))
    #expect(fans.writes.filter { $0.contains("Tg") } == [
        "F0Tg=0", "F1Tg=0", "F0Tg=5000", "F1Tg=6000", "F0Tg=5000", "F1Tg=6000",
    ])
    #expect(throws: FanControlError.invalidValue) { try controller.apply(.manual(.nan)) }
}

@Test func lowercaseModeKey() throws {
    let fans = FakeFans()
    fans.values = ["FNum": 1, "F0md": 0, "F0Mx": 5000]
    try FanController(hardware: fans).apply(.max)
    #expect(fans.writes == ["F0md=1", "F0Tg=5000"])
}

@Test func refusedModeIsRetriedThroughFtst() throws {
    let fans = FakeFans()
    fans.values["Ftst"] = 0
    fans.refusals["F0Md=1"] = 3
    var sleeps = 0
    try FanController(hardware: fans, sleep: { _ in sleeps += 1 }).apply(.max)
    #expect(Array(fans.writes.prefix(5)) == ["F0Md=1", "Ftst=1", "F0Md=1", "F0Md=1", "F0Md=1"])
    #expect(sleeps == 3)
}

@Test func retryGivesUpAfterTenSecondsAndRestores() {
    let fans = FakeFans()
    fans.values["Ftst"] = 0
    fans.refusals["F0Md=1"] = .max
    var slept = 0.0
    let controller = FanController(hardware: fans, sleep: { slept += $0 })
    #expect(throws: SMCError.self) { try controller.apply(.max) }
    #expect(abs(slept - 10) < 0.001)
    #expect(Array(fans.writes.suffix(3)) == ["F0Md=0", "F1Md=0", "Ftst=0"])
}

@Test func failureRestoresAutoOnEveryFan() {
    let fans = FakeFans()
    fans.refusals["F1Md=1"] = 1
    fans.refusals["F0Md=0"] = 1
    #expect(throws: SMCError.self) { try FanController(hardware: fans).apply(.max) }
    #expect(fans.writes == ["F0Md=1", "F0Tg=5000", "F1Md=1", "F0Md=0", "F1Md=0"])
}

@Test func noFans() {
    let fans = FakeFans()
    fans.values = ["FNum": 0]
    #expect(throws: FanControlError.noFans) { try FanController(hardware: fans).apply(.max) }
    #expect(fans.writes.isEmpty)
}
