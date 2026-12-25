import Foundation

public enum HardwareAlert: CaseIterable, Sendable {
    case cpuHot, gpuHot, batteryHot, memoryFull
}

/// Turns samples into alerts: only for a condition that lasts, once per episode, and not too often.
public struct AlertMonitor: Sendable {
    public static let batteryHotAt = 45.0

    private static let samplesNeeded = 5
    private static let minimumInterval: TimeInterval = 600

    private struct State: Sendable {
        var streak = 0
        var isArmed = true
        var firedAt: TimeInterval?
    }

    private var states: [HardwareAlert: State] = [:]

    public init() {}

    public mutating func update(
        cpu: Double?, gpu: Double?, battery: Double?, memory: MemoryReading?, at now: TimeInterval
    ) -> [HardwareAlert] {
        let usage = memory.map { Double($0.used) / Double($0.total) }
        let isCritical = memory?.pressure == .critical
        return HardwareAlert.allCases.filter { alert in
            // A missing reading neither raises nor counts as recovery.
            let (isRaised, isRecovered) = switch alert {
            case .cpuHot: ((cpu ?? 0) >= 90, cpu.map { $0 < 80 } ?? false)
            case .gpuHot: ((gpu ?? 0) >= 90, gpu.map { $0 < 80 } ?? false)
            case .batteryHot: ((battery ?? 0) >= Self.batteryHotAt, battery.map { $0 < 42 } ?? false)
            case .memoryFull: ((usage ?? 0) >= 0.95 || isCritical, usage.map { $0 < 0.9 && !isCritical } ?? false)
            }
            var state = states[alert] ?? State()
            defer { states[alert] = state }
            if isRecovered { state.isArmed = true }
            state.streak = isRaised ? state.streak + 1 : 0
            guard state.isArmed, state.streak >= Self.samplesNeeded,
                  state.firedAt.map({ now - $0 >= Self.minimumInterval }) ?? true
            else { return false }
            state.isArmed = false
            state.firedAt = now
            return true
        }
    }
}
