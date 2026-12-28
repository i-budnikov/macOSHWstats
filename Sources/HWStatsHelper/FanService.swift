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

    private let session: FanSession<ObjectIdentifier>
    private var ticker: (any DispatchSourceTimer)?
    private var idleExit: DispatchWorkItem?
    private var purging: Process?
    private var signalSources: [any DispatchSourceSignal] = []
    private var powerPort: io_connect_t = 0

    init() throws {
        let smc = try SMC()
        let sensors = SensorSet(smc: smc)
        session = FanSession(
            controller: FanController(hardware: smc),
            cpuAverage: { sensors.cpuReading(smc)?.average },
            onError: { stage, error in
                log.error("\(stage, privacy: .public) failed: \(String(describing: error))")
            },
            onTransition: { log.notice("\($0, privacy: .public)") }
        )
    }

    nonisolated func enqueue(_ work: @escaping @Sendable (isolated FanService) -> Void) {
        queue.async { self.assumeIsolated(work) }
    }

    func start() {
        // A previous instance may have crashed with the fans under manual control.
        session.reset()
        watchSignals()
        watchPower()
        sync()
    }

    func connected(_ client: ObjectIdentifier) {
        session.connected(client)
        sync()
    }

    func disconnected(_ client: ObjectIdentifier) {
        session.disconnected(client)
        sync()
    }

    func setFanMode(_ data: Data, client: ObjectIdentifier) -> Data? {
        guard let requested = try? JSONDecoder().decode(FanMode.self, from: data) else {
            return HelperMessage.unknownMode.reply
        }
        let error = session.setMode(requested, client: client)
        sync()
        return error?.reply
    }

    func status() -> Data? {
        try? JSONEncoder().encode(session.status)
    }

    func purge(reply: @escaping @Sendable (Data?) -> Void) {
        guard purging == nil else { return reply(HelperMessage.purgeBusy.reply) }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/purge")
        process.terminationHandler = { @Sendable finished in
            let succeeded = finished.terminationReason == .exit && finished.terminationStatus == 0
            self.enqueue { service in
                service.purging = nil
                service.sync()
                reply(succeeded ? nil : HelperMessage.purgeFailed.reply)
            }
        }
        do {
            try process.run()
        } catch {
            return reply(HelperMessage.purgeNotStarted.reply)
        }
        purging = process
        sync()
        queue.asyncAfter(deadline: .now() + 60) {
            self.assumeIsolated { service in
                if let running = service.purging, running.processIdentifier == process.processIdentifier {
                    running.terminate()
                }
            }
        }
    }

    /// Brings the timers in line with the session.
    private func sync() {
        if !session.needsTicks {
            ticker?.cancel()
            ticker = nil
        } else if ticker == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 2, repeating: 2)
            timer.setEventHandler { @Sendable in
                self.assumeIsolated { service in
                    service.session.tick()
                    service.sync()
                }
            }
            timer.resume()
            ticker = timer
        }

        idleExit?.cancel()
        guard session.canExit, purging == nil else { return }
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
                    service.session.reset()
                    // A failure exit makes launchd start us again, which retries the reset.
                    exit(service.session.restoreFailed ? 1 : 0)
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
            session.willSleep()
            sync()
            IOAllowPowerChange(powerPort, id)
        case canSystemSleep:
            IOAllowPowerChange(powerPort, id)
        default:
            break
        }
    }
}
