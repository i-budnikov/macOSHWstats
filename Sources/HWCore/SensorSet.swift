public struct TemperatureReading: Sendable, Equatable {
    public let average: Double
    public let max: Double
}

public struct SensorSet: Sendable, Equatable {
    public let cpu: [String]
    public let gpu: [String]

    private static let m1CPU = ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"]
    private static let m1GPU = ["Tg05", "Tg0D", "Tg0L", "Tg0T"]

    public init(smc: SMC) {
        let brand = sysctlString("machdep.cpu.brand_string") ?? ""
        self = Self.select(brand: brand, keys: smc.keys(), type: smc.type(of:))
    }

    public func cpuReading(_ smc: SMC) -> TemperatureReading? {
        Self.reading(cpu.compactMap(smc.float))
    }

    init(cpu: [String], gpu: [String]) {
        self.cpu = cpu
        self.gpu = gpu
    }

    static func select(brand: String, keys: [String], type: (String) -> String?) -> SensorSet {
        if brand == "Apple M1" || brand.hasPrefix("Apple M1 ") {
            let present = Set(keys)
            return SensorSet(cpu: m1CPU.filter(present.contains), gpu: m1GPU.filter(present.contains))
        }
        func floats(_ prefixes: [String]) -> [String] {
            keys.filter { key in prefixes.contains(where: key.hasPrefix) && type(key) == "flt " }
        }
        return SensorSet(cpu: floats(["Tp", "Te"]), gpu: floats(["Tg"]))
    }

    /// Batteries are normally cooler than the CPU sensor limits allow and may well read exactly 40.
    static func batteryReading(_ values: [Double]) -> Double? {
        values.filter { $0 > 0 && $0 <= 100 }.max()
    }

    static func reading(_ values: [Double]) -> TemperatureReading? {
        // Exactly 40.0 is the placeholder reported by inactive sensors.
        let valid = values.filter { (15...120).contains($0) && $0 != 40 }
        guard let max = valid.max() else { return nil }
        return TemperatureReading(average: valid.reduce(0, +) / Double(valid.count), max: max)
    }
}
