public enum FanMode: Codable, Sendable, Equatable {
    case auto, off, max
    /// Fraction 0...1 of each fan's min…max range.
    case manual(Double)
}

public struct FanStatus: Codable, Sendable, Equatable {
    public var mode: FanMode
    /// Why the fans returned to automatic control.
    public var message: String?

    public init(mode: FanMode, message: String? = nil) {
        self.mode = mode
        self.message = message
    }
}

/// Thermal limits for the modes that can cool less than the system would, and the
/// return to automatic control once an overheating episode is over.
public struct FanGuard: Sendable {
    public enum Refusal: Sendable, Equatable {
        case noTemperature
        case tooHot(cpu: Double, limit: Double)

        public var message: String {
            switch self {
            case .noTemperature: "Датчики температуры не читаются, режим не включён"
            case let .tooHot(cpu, limit):
                "Процессор \(Int(cpu.rounded()))°: режим доступен только ниже \(Int(limit))°"
            }
        }
    }

    public enum Trip: Sendable, Equatable {
        case noTemperature
        case overheated(cpu: Double)
        case cooledDown(cpu: Double)

        public var message: String {
            switch self {
            case .noTemperature: "Датчики температуры не читаются, вентиляторы снова в режиме «Авто»"
            case let .overheated(cpu):
                "Процессор нагрелся до \(Int(cpu.rounded()))°, вентиляторы снова в режиме «Авто»"
            case let .cooledDown(cpu):
                "Процессор остыл до \(Int(cpu.rounded()))°, вентиляторы снова в режиме «Авто»"
            }
        }
    }

    // The hottest core runs a few degrees above the average, so the limits sit well below 100°.
    // Entry is below the trip point, so that jitter around one value cannot slip back in.
    private static let heatAt = 75.0
    private static let coolBelow = 55.0
    private static let coolReadingsNeeded = 5

    private var missedReadings = 0
    private var isInHeatEpisode = false
    private var coolReadings = 0

    public init() {}

    private static func limits(_ mode: FanMode) -> (enterBelow: Double, tripAt: Double)? {
        switch mode {
        case .off: (65, 75)
        case .manual: (80, 90)
        case .auto, .max: nil
        }
    }

    public static func canEnter(_ mode: FanMode, cpuAverage: Double?) -> Refusal? {
        guard let limits = limits(mode) else { return nil }
        guard let cpuAverage else { return .noTemperature }
        return cpuAverage < limits.enterBelow ? nil : .tooHot(cpu: cpuAverage, limit: limits.enterBelow)
    }

    /// Call when `mode` is accepted. A heat episode carries over between max and manual.
    public mutating func enter(_ mode: FanMode, cpuAverage: Double?) {
        missedReadings = 0
        coolReadings = 0
        isInHeatEpisode = Self.coolsDown(mode) && (isInHeatEpisode || (cpuAverage ?? 0) >= Self.heatAt)
    }

    public mutating func check(_ mode: FanMode, cpuAverage: Double?) -> Trip? {
        guard let cpuAverage else {
            coolReadings = 0
            guard Self.limits(mode) != nil else { return nil }
            missedReadings += 1
            return missedReadings >= 2 ? .noTemperature : nil
        }
        missedReadings = 0
        if let limits = Self.limits(mode), cpuAverage >= limits.tripAt { return .overheated(cpu: cpuAverage) }
        guard Self.coolsDown(mode) else { return nil }
        if cpuAverage >= Self.heatAt { isInHeatEpisode = true }
        coolReadings = isInHeatEpisode && cpuAverage < Self.coolBelow ? coolReadings + 1 : 0
        return coolReadings >= Self.coolReadingsNeeded ? .cooledDown(cpu: cpuAverage) : nil
    }

    private static func coolsDown(_ mode: FanMode) -> Bool {
        switch mode {
        case .max, .manual: true
        case .auto, .off: false
        }
    }
}
