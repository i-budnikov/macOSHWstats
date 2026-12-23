public struct FanReading: Sendable, Equatable, Identifiable {
    public let id: Int
    public let rpm: Double
    public let min: Double
    public let max: Double
    public let target: Double
    public let isManual: Bool

    public var isSpinning: Bool { rpm >= 50 }
}

extension SMC {
    func fans() -> [FanReading] {
        let count = Int(float("FNum") ?? 0)
        return (0..<count).compactMap { id in
            guard let rpm = float("F\(id)Ac") else { return nil }
            let mode = float("F\(id)Md") ?? float("F\(id)md")
            return FanReading(
                id: id,
                rpm: rpm,
                min: float("F\(id)Mn") ?? 0,
                max: float("F\(id)Mx") ?? 0,
                target: float("F\(id)Tg") ?? 0,
                isManual: mode == 1
            )
        }
    }
}
