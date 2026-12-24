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

/// Thermal limits for the modes that can cool less than the system would.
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

        public var message: String {
            switch self {
            case .noTemperature: "Датчики температуры не читаются, вентиляторы снова в режиме «Авто»"
            case let .overheated(cpu):
                "Процессор нагрелся до \(Int(cpu.rounded()))°, вентиляторы снова в режиме «Авто»"
            }
        }
    }

    private var missedReadings = 0

    public init() {}

    private static func limits(_ mode: FanMode) -> (enterBelow: Double, tripAt: Double)? {
        switch mode {
        case .off: (65, 75)
        case .manual: (95, 95)
        case .auto, .max: nil
        }
    }

    public static func canEnter(_ mode: FanMode, cpuAverage: Double?) -> Refusal? {
        guard let limits = limits(mode) else { return nil }
        guard let cpuAverage else { return .noTemperature }
        return cpuAverage < limits.enterBelow ? nil : .tooHot(cpu: cpuAverage, limit: limits.enterBelow)
    }

    public mutating func check(_ mode: FanMode, cpuAverage: Double?) -> Trip? {
        guard let limits = Self.limits(mode) else { return nil }
        guard let cpuAverage else {
            missedReadings += 1
            return missedReadings >= 2 ? .noTemperature : nil
        }
        missedReadings = 0
        return cpuAverage >= limits.tripAt ? .overheated(cpu: cpuAverage) : nil
    }
}
