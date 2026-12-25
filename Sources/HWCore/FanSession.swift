import Foundation

/// The helper's safety rules: who holds the fans and when they go back to automatic control.
///
/// Not thread-safe; must be owned by a single actor.
public final class FanSession<Client: Hashable> {
    private let controller: FanController
    private let cpuAverage: () -> Double?
    private let onError: (_ stage: String, _ error: any Error) -> Void
    private let onTransition: (String) -> Void

    private var mode = FanMode.auto
    private var message: String?
    private var fanGuard = FanGuard()
    private var owner: Client?
    private var clients: Set<Client> = []
    public private(set) var restoreFailed = false

    public init(
        controller: FanController,
        cpuAverage: @escaping () -> Double?,
        onError: @escaping (_ stage: String, _ error: any Error) -> Void = { _, _ in },
        onTransition: @escaping (String) -> Void = { _ in }
    ) {
        self.controller = controller
        self.cpuAverage = cpuAverage
        self.onError = onError
        self.onTransition = onTransition
    }

    public var status: FanStatus { FanStatus(mode: mode, message: message) }
    public var needsTicks: Bool { mode != .auto || restoreFailed }
    public var canExit: Bool { clients.isEmpty && mode == .auto && !restoreFailed }

    public func connected(_ client: Client) {
        clients.insert(client)
    }

    public func disconnected(_ client: Client) {
        clients.remove(client)
        if owner == client { returnToAuto(nil, because: "owner disconnected") }
    }

    /// Returns an error message, or nil on success.
    public func setMode(_ requested: FanMode, client: Client) -> String? {
        guard clients.contains(client) else { return "Соединение закрыто" }
        if requested == .auto {
            returnToAuto(nil, because: "requested")
            return restoreFailed ? "Не удалось вернуть режим «Авто», повторяю" : nil
        }
        let temperature = cpuAverage()
        if let refusal = FanGuard.canEnter(requested, cpuAverage: temperature) {
            onTransition("refused \(requested), CPU \(Self.describe(temperature))")
            return refusal.message
        }
        do {
            try controller.apply(requested)
        } catch {
            onError("apply", error)
            returnToAuto(nil, because: "apply failed")
            return FanControlError.message(for: error)
        }
        mode = requested
        message = nil
        owner = client
        fanGuard.enter(requested, cpuAverage: temperature)
        onTransition("accepted \(requested), CPU \(Self.describe(temperature))")
        return nil
    }

    public func tick() {
        if mode == .auto {
            if restoreFailed { restore() }
        } else if let trip = fanGuard.check(mode, cpuAverage: cpuAverage()) {
            returnToAuto(trip.message, because: trip.message)
        } else if !controller.isStillManual() {
            let reason = "Система вернула себе управление вентиляторами"
            returnToAuto(reason, because: reason)
        }
    }

    public func willSleep() {
        let reason = "Mac уходил в сон, вентиляторы снова в режиме «Авто»"
        if mode != .auto { returnToAuto(reason, because: reason) }
    }

    public func reset() {
        returnToAuto(nil, because: "reset")
    }

    private func returnToAuto(_ message: String?, because reason: String) {
        if mode != .auto { onTransition("auto from \(mode): \(reason)") }
        mode = .auto
        owner = nil
        self.message = message
        fanGuard = FanGuard()
        restore()
    }

    private static func describe(_ temperature: Double?) -> String {
        temperature.map { String(format: "%.1f°", $0) } ?? "unknown"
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
