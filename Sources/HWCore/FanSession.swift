/// The helper's safety rules: who holds the fans and when they go back to automatic control.
///
/// Not thread-safe; must be owned by a single actor.
public final class FanSession<Client: Hashable> {
    private let controller: FanController
    private let cpuAverage: () -> Double?
    private let onError: (_ stage: String, _ error: any Error) -> Void

    private var mode = FanMode.auto
    private var message: String?
    private var fanGuard = FanGuard()
    private var owner: Client?
    private var clients: Set<Client> = []
    public private(set) var restoreFailed = false

    public init(
        controller: FanController,
        cpuAverage: @escaping () -> Double?,
        onError: @escaping (_ stage: String, _ error: any Error) -> Void = { _, _ in }
    ) {
        self.controller = controller
        self.cpuAverage = cpuAverage
        self.onError = onError
    }

    public var status: FanStatus { FanStatus(mode: mode, message: message) }
    public var needsTicks: Bool { mode != .auto || restoreFailed }
    public var canExit: Bool { clients.isEmpty && mode == .auto && !restoreFailed }

    public func connected(_ client: Client) {
        clients.insert(client)
    }

    public func disconnected(_ client: Client) {
        clients.remove(client)
        if owner == client { returnToAuto(nil) }
    }

    /// Returns an error message, or nil on success.
    public func setMode(_ requested: FanMode, client: Client) -> String? {
        guard clients.contains(client) else { return "Соединение закрыто" }
        if requested == .auto {
            returnToAuto(nil)
            return restoreFailed ? "Не удалось вернуть режим «Авто», повторяю" : nil
        }
        if let refusal = FanGuard.canEnter(requested, cpuAverage: cpuAverage()) { return refusal.message }
        do {
            try controller.apply(requested)
        } catch {
            onError("apply", error)
            returnToAuto(nil)
            return FanControlError.message(for: error)
        }
        mode = requested
        message = nil
        owner = client
        fanGuard = FanGuard()
        return nil
    }

    public func tick() {
        if mode == .auto {
            if restoreFailed { restore() }
        } else if let trip = fanGuard.check(mode, cpuAverage: cpuAverage()) {
            returnToAuto(trip.message)
        } else if !controller.isStillManual() {
            returnToAuto("Система вернула себе управление вентиляторами")
        }
    }

    public func willSleep() {
        if mode != .auto { returnToAuto("Mac уходил в сон, вентиляторы снова в режиме «Авто»") }
    }

    public func reset() {
        returnToAuto(nil)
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
            onError("restore", error)
            restoreFailed = true
        }
    }
}
