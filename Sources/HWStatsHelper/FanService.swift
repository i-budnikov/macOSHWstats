import Foundation
import HWCore
import IOKit
import IOKit.pwr_mgt
import os

let log = Logger(subsystem: HelperService.helperIdentifier, category: "helper")

// IOKit's message macros are not imported into Swift.
private let canSystemSleep: UInt32 = 0xE000_0270
private let systemWillSleep: UInt32 = 0xE000_0280

/// All state lives on `queue`, which keeps XPC requests in order and lets signal
/// and power callbacks restore the fans synchronously.
actor FanService {
    nonisolated let queue = DispatchSerialQueue(label: HelperService.helperIdentifier)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let smc: SMC
    private let controller: FanController
    private let sensors: SensorSet

    private var mode = FanMode.auto
    private var message: String?
    private var fanGuard = FanGuard()
    private var owner: ObjectIdentifier?
    private var clients: Set<ObjectIdentifier> = []
    private var restoreFailed = false
    private var ticker: (any DispatchSourceTimer)?
    private var idleExit: DispatchWorkItem?
    private var purging: Process?
    private var signalSources: [any DispatchSourceSignal] = []
    private var powerPort: io_connect_t = 0

    init() throws {
        let smc = try SMC()
        self.smc = smc
        controller = FanController(hardware: smc)
        sensors = SensorSet(smc: smc)
    }

    nonisolated func enqueue(_ work: @escaping @Sendable (isolated FanService) -> Void) {
        queue.async { self.assumeIsolated(work) }
    }

    func start() {
        // A previous instance may have crashed with the fans under manual control.
        restore()
        watchSignals()
        watchPower()
        scheduleIdleExit()
    }

    func connected(_ client: ObjectIdentifier) {
        clients.insert(client)
        idleExit?.cancel()
    }

    func disconnected(_ client: ObjectIdentifier) {
        clients.remove(client)
        if owner == client { returnToAuto(nil) }
        scheduleIdleExit()
    }

    func setFanMode(_ data: Data, client: ObjectIdentifier) -> String? {
        guard let requested = try? JSONDecoder().decode(FanMode.self, from: data) else { return "Неизвестный режим" }
        guard clients.contains(client) else { return "Соединение закрыто" }
        if requested == .auto {
            returnToAuto(nil)
            return restoreFailed ? "Не удалось вернуть режим «Авто», повторяю" : nil
        }
        if let refusal = FanGuard.canEnter(requested, cpuAverage: cpuAverage()) { return refusal.message }
        do {
            try controller.apply(requested)
        } catch {
            log.error("apply failed: \(String(describing: error))")
            returnToAuto(nil)
            return FanControlError.message(for: error)
        }
        mode = requested
        message = nil
        owner = client
        fanGuard = FanGuard()
        startTicker()
        return nil
    }

    func status() -> Data? {
        try? JSONEncoder().encode(FanStatus(mode: mode, message: message))
    }

    func purge(reply: @escaping @Sendable (String?) -> Void) {
        guard purging == nil else { return reply("Очистка уже выполняется") }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/purge")
        process.terminationHandler = { @Sendable finished in
            let succeeded = finished.terminationReason == .exit && finished.terminationStatus == 0
            self.enqueue { service in
                service.purging = nil
                service.scheduleIdleExit()
                reply(succeeded ? nil : "Очистка не удалась")
            }
        }
        do {
            try process.run()
        } catch {
            return reply("Не удалось запустить purge")
        }
        purging = process
        queue.asyncAfter(deadline: .now() + 60) {
            self.assumeIsolated { service in
                if let running = service.purging, running.processIdentifier == process.processIdentifier {
                    running.terminate()
                }
            }
        }
    }

    private func cpuAverage() -> Double? {
        sensors.cpuReading(smc)?.average
    }

    private func returnToAuto(_ reason: String?) {
        mode = .auto
        owner = nil
        message = reason
        restore()
    }

    private func restore() {
        do {
            try controller.restoreAuto()
            restoreFailed = false
        } catch FanControlError.noFans {
            restoreFailed = false
        } catch {
            log.error("restore failed: \(String(describing: error))")
            restoreFailed = true
        }
        if restoreFailed {
            startTicker()
        } else {
            ticker?.cancel()
            ticker = nil
        }
        scheduleIdleExit()
    }

    private func startTicker() {
        guard ticker == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { @Sendable in self.assumeIsolated { $0.tick() } }
        timer.resume()
        ticker = timer
    }

    private func tick() {
        if mode == .auto {
            if restoreFailed { restore() }
        } else if let trip = fanGuard.check(mode, cpuAverage: cpuAverage()) {
            returnToAuto(trip.message)
        } else if !controller.isStillManual() {
            returnToAuto("Система вернула себе управление вентиляторами")
        }
    }

    private func scheduleIdleExit() {
        idleExit?.cancel()
        guard clients.isEmpty, mode == .auto, !restoreFailed, purging == nil else { return }
        let work = DispatchWorkItem { @Sendable in exit(0) }
        idleExit = work
        queue.asyncAfter(deadline: .now() + 30, execute: work)
    }

    private func watchSignals() {
        signalSources = [SIGTERM, SIGINT].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler { @Sendable in
                self.assumeIsolated { service in
                    service.returnToAuto(nil)
                    // A failure exit makes launchd start us again, which retries the reset.
                    exit(service.restoreFailed ? 1 : 0)
                }
            }
            source.resume()
            return source
        }
    }

    private func watchPower() {
        var notifyPort: IONotificationPortRef?
        var notifier: io_object_t = 0
        powerPort = IORegisterForSystemPower(
            Unmanaged.passUnretained(self).toOpaque(), &notifyPort,
            { context, _, type, argument in
                guard let context else { return }
                let service = Unmanaged<FanService>.fromOpaque(context).takeUnretainedValue()
                let id = Int(bitPattern: argument)
                service.assumeIsolated { $0.power(type, id: id) }
            },
            &notifier
        )
        guard powerPort != 0, let notifyPort else { return log.error("no system power notifications") }
        IONotificationPortSetDispatchQueue(notifyPort, queue)
    }

    private func power(_ type: UInt32, id: Int) {
        switch type {
        case systemWillSleep:
            if mode != .auto { returnToAuto("Mac уходил в сон, вентиляторы снова в режиме «Авто»") }
            IOAllowPowerChange(powerPort, id)
        case canSystemSleep:
            IOAllowPowerChange(powerPort, id)
        default:
            break
        }
    }
}
