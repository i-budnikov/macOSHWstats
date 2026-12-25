import Foundation
import Testing
@testable import HWCore

private final class Rig {
    let fans = FakeFans()
    var cpu: Double? = 50
    private(set) lazy var session: FanSession<Int> = {
        let session = FanSession<Int>(controller: FanController(hardware: fans)) { [unowned self] in cpu }
        session.connected(1)
        return session
    }()

    /// Puts the session into `mode` as client 1 and forgets the writes that took.
    func enter(_ mode: FanMode) {
        #expect(session.setMode(mode, client: 1) == nil)
        fans.writes = []
    }
}

private let restored = ["F0Md=0", "F1Md=0"]

@Test func offIsAcceptedBelowTheLimitAndTripsAtIt() {
    let rig = Rig()
    rig.cpu = 64.9
    rig.enter(.off)
    rig.cpu = 74.9
    rig.session.tick()
    #expect(rig.session.status == FanStatus(mode: .off))
    #expect(rig.fans.writes.isEmpty)

    rig.cpu = 75
    rig.session.tick()
    #expect(rig.fans.writes == restored)
    #expect(rig.session.status == FanStatus(mode: .auto, message: FanGuard.Trip.overheated(cpu: 75).message))
    #expect(!rig.session.needsTicks)
}

@Test(arguments: [FanMode.auto, .max])
func refusalKeepsTheCurrentMode(current: FanMode) {
    let rig = Rig()
    rig.enter(current)
    rig.cpu = 65
    let error = rig.session.setMode(.off, client: 1)
    #expect(error == FanGuard.Refusal.tooHot(cpu: 65, limit: 65).message)
    #expect(rig.session.status.mode == current)
    #expect(rig.fans.writes.isEmpty)
}

@Test func twoMissedReadingsInARowReturnToAuto() {
    let rig = Rig()
    rig.enter(.off)
    for reading: Double? in [nil, 50, nil] {
        rig.cpu = reading
        rig.session.tick()
    }
    #expect(rig.session.status.mode == .off)
    rig.session.tick()
    #expect(rig.session.status == FanStatus(mode: .auto, message: FanGuard.Trip.noTemperature.message))
    #expect(rig.fans.writes == restored)
}

@Test func onlyTheOwnersDisconnectReturnsToAuto() {
    let rig = Rig()
    rig.enter(.max)
    rig.session.connected(2)
    rig.session.disconnected(2)
    #expect(rig.session.status.mode == .max)
    #expect(rig.fans.writes.isEmpty)
    rig.session.disconnected(1)
    #expect(rig.session.status == FanStatus(mode: .auto))
    #expect(rig.fans.writes == restored)
}

@Test func unknownClientCannotChangeAnything() {
    let rig = Rig()
    let error = rig.session.setMode(.max, client: 2)
    #expect(error == "Соединение закрыто")
    #expect(rig.fans.writes.isEmpty)
}

@Test func systemReclaimingAFanReturnsToAuto() {
    let rig = Rig()
    rig.enter(.max)
    rig.fans.values["F1Md"] = 0
    rig.session.tick()
    #expect(rig.session.status == FanStatus(mode: .auto, message: "Система вернула себе управление вентиляторами"))
    #expect(rig.fans.writes == restored)
}

@Test func sleepReturnsToAuto() {
    let rig = Rig()
    rig.session.willSleep()
    #expect(rig.fans.writes.isEmpty)
    rig.enter(.off)
    rig.session.willSleep()
    #expect(rig.session.status == FanStatus(mode: .auto, message: "Mac уходил в сон, вентиляторы снова в режиме «Авто»"))
    #expect(rig.fans.writes == restored)
}

@Test func failedRestoreIsRetriedOnTheNextTick() {
    let rig = Rig()
    rig.enter(.max)
    rig.fans.refusals["F0Md=0"] = 1
    let error = rig.session.setMode(.auto, client: 1)
    rig.session.disconnected(1)
    #expect(error == "Не удалось вернуть режим «Авто», повторяю")
    #expect(rig.session.restoreFailed)
    #expect(rig.session.needsTicks)
    #expect(!rig.session.canExit)

    rig.session.tick()
    #expect(!rig.session.restoreFailed)
    #expect(!rig.session.needsTicks)
    #expect(rig.session.canExit)
    #expect(rig.fans.values["F0Md"] == 0)
}

@Test func failedApplyLeavesAuto() {
    let rig = Rig()
    rig.fans.refusals["F1Md=1"] = 1
    let error = rig.session.setMode(.max, client: 1)
    #expect(error == "SMC отклонил запись (код 0x82)")
    #expect(rig.session.status == FanStatus(mode: .auto))
    #expect(rig.fans.values["F0Md"] == 0)
}

@Test func helperCanExitOnlyWithoutClients() {
    let rig = Rig()
    #expect(!rig.session.canExit)
    rig.session.disconnected(1)
    #expect(rig.session.canExit)
}

@Test(arguments: [FanMode.auto, .off, .max, .manual(0.25)])
func modeSurvivesJSON(mode: FanMode) throws {
    let status = FanStatus(mode: mode, message: "текст")
    #expect(try JSONDecoder().decode(FanMode.self, from: JSONEncoder().encode(mode)) == mode)
    #expect(try JSONDecoder().decode(FanStatus.self, from: JSONEncoder().encode(status)) == status)
}

@Test func offLimitMessages() {
    #expect(FanGuard.Refusal.tooHot(cpu: 65, limit: 65).message == "Процессор 65°: режим доступен только ниже 65°")
    #expect(FanGuard.Trip.overheated(cpu: 75).message == "Процессор нагрелся до 75°, вентиляторы снова в режиме «Авто»")
}

private let cooledDown = FanStatus(mode: .auto, message: FanGuard.Trip.cooledDown(cpu: 54).message)

extension Rig {
    /// One tick per reading.
    func tick(_ readings: [Double?]) {
        for reading in readings {
            cpu = reading
            session.tick()
        }
    }

    func cool(_ ticks: Int) {
        tick(Array(repeating: 54, count: ticks))
    }
}

@Test func jitterAtTheLimitCannotSlipIntoManual() {
    let rig = Rig()
    for reading in [96.0, 94, 96, 93] {
        rig.cpu = reading
        let error = rig.session.setMode(.manual(0.5), client: 1)
        #expect(error == FanGuard.Refusal.tooHot(cpu: reading, limit: 80).message)
        #expect(rig.session.status.mode == .auto)
    }
    #expect(rig.fans.writes.isEmpty)
}

@Test(arguments: [FanMode.max, .manual(0.5)])
func cooledDownAfterFiveTicksBelow55(mode: FanMode) {
    let rig = Rig()
    rig.cpu = 77
    rig.enter(mode)
    rig.tick([70, 55])
    rig.cool(4)
    #expect(rig.session.status.mode == mode)
    rig.cool(1)
    #expect(rig.session.status == cooledDown)
    #expect(rig.fans.writes == restored)
}

@Test func maxChosenWhileVeryHotReturnsOnceCool() {
    let rig = Rig()
    rig.cpu = 99
    rig.enter(.max)
    rig.cool(4)
    #expect(rig.session.status.mode == .max)
    rig.cool(1)
    #expect(rig.session.status == cooledDown)
}

@Test(arguments: [60.0, nil] as [Double?])
func aWarmOrMissingReadingRestartsTheCount(interruption: Double?) {
    let rig = Rig()
    rig.cpu = 99
    rig.enter(.max)
    rig.tick([54, 54, interruption])
    rig.cool(4)
    #expect(rig.session.status.mode == .max)
    rig.cool(1)
    #expect(rig.session.status == cooledDown)
}

@Test func maxOnACoolMacStays() {
    let rig = Rig()
    rig.cpu = 45
    rig.enter(.max)
    rig.tick(Array(repeating: 45, count: 100))
    #expect(rig.session.status == FanStatus(mode: .max))
}

@Test func heatSeenOnlyOnATickStartsTheEpisode() {
    let rig = Rig()
    rig.cpu = 45
    rig.enter(.max)
    rig.tick([75])
    rig.cool(5)
    #expect(rig.session.status == cooledDown)
}

@Test(arguments: [FanMode.max, .manual(0.9)])
func changingSpeedKeepsTheEpisodeButRestartsTheCount(next: FanMode) {
    let rig = Rig()
    rig.cpu = 77
    rig.enter(.manual(0.5))
    rig.cool(3)
    rig.enter(next)
    rig.cool(4)
    #expect(rig.session.status.mode == next)
    rig.cool(1)
    #expect(rig.session.status == cooledDown)
}

@Test func refusedChangeKeepsTheEpisode() {
    let rig = Rig()
    rig.cpu = 85
    rig.enter(.max)
    #expect(rig.session.setMode(.manual(0.5), client: 1) != nil)
    rig.cool(5)
    #expect(rig.session.status == cooledDown)
}

@Test(arguments: [FanMode.auto, .off])
func autoAndOffEndTheEpisode(between: FanMode) {
    let rig = Rig()
    rig.cpu = 99
    rig.enter(.max)
    rig.cpu = 50
    rig.enter(between)
    rig.enter(.max)
    rig.cool(10)
    #expect(rig.session.status.mode == .max)
}

@Test func temperatureIsReadOncePerRequest() {
    var reads = 0
    let session = FanSession<Int>(controller: FanController(hardware: FakeFans())) {
        reads += 1
        return 50
    }
    session.connected(1)
    #expect(session.setMode(.manual(0.5), client: 1) == nil)
    #expect(reads == 1)
}

@Test func coolDownAndManualLimitMessages() {
    #expect(FanGuard.Trip.cooledDown(cpu: 54.4).message == "Процессор остыл до 54°, вентиляторы снова в режиме «Авто»")
    #expect(FanGuard.Refusal.tooHot(cpu: 93, limit: 80).message == "Процессор 93°: режим доступен только ниже 80°")
    #expect(FanGuard.Trip.overheated(cpu: 90).message == "Процессор нагрелся до 90°, вентиляторы снова в режиме «Авто»")
}
