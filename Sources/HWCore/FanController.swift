import Foundation

public protocol FanHardware {
    func float(_ key: String) -> Double?
    func write(_ key: String, _ bytes: [UInt8]) throws
}

extension SMC: FanHardware {}

public enum FanControlError: Error, Equatable {
    case noFans
    case invalidValue
    case unreadable(String)

    public static func message(for error: any Error) -> String {
        switch error {
        case FanControlError.noFans: "Вентиляторы не найдены"
        case FanControlError.invalidValue: "Недопустимая скорость вентиляторов"
        case let FanControlError.unreadable(key): "Не удалось прочитать \(key) из SMC"
        case let SMCError.result(code): "SMC отклонил запись (код 0x\(String(code, radix: 16)))"
        default: "Не удалось управлять вентиляторами"
        }
    }
}

public final class FanController {
    private let hardware: any FanHardware
    private let sleep: (TimeInterval) -> Void
    // Remembered so that a failed FNum read cannot turn a restore into a no-op.
    private var knownCount = 0

    public init(hardware: any FanHardware, sleep: @escaping (TimeInterval) -> Void = Thread.sleep(forTimeInterval:)) {
        self.hardware = hardware
        self.sleep = sleep
    }

    public func apply(_ mode: FanMode) throws {
        if mode == .auto { return try restoreAuto() }
        if case let .manual(fraction) = mode, !fraction.isFinite { throw FanControlError.invalidValue }
        let count = fanCount()
        guard count > 0 else { throw FanControlError.noFans }
        do {
            for id in 0..<count {
                let target = try target(mode, fan: id)
                try takeControl(modeKey(id))
                try hardware.write("F\(id)Tg", withUnsafeBytes(of: Float(target).bitPattern.littleEndian, Array.init))
            }
        } catch {
            try? restoreAuto()
            throw error
        }
    }

    /// Tries every fan even if one fails, then reports the first failure.
    public func restoreAuto() throws {
        let count = fanCount()
        var failure: (any Error)?
        for id in 0..<count {
            do { try hardware.write(modeKey(id), [0]) } catch { failure = failure ?? error }
        }
        if hardware.float("Ftst") != nil {
            do { try hardware.write("Ftst", [0]) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
        if count == 0 { throw FanControlError.noFans }
    }

    /// False once the system has taken any fan back.
    public func isStillManual() -> Bool {
        let count = fanCount()
        return count > 0 && (0..<count).allSatisfy { hardware.float(modeKey($0)) == 1 }
    }

    private func fanCount() -> Int {
        if let count = hardware.float("FNum") { knownCount = Int(count) }
        return knownCount
    }

    private func modeKey(_ id: Int) -> String {
        hardware.float("F\(id)md") != nil ? "F\(id)md" : "F\(id)Md"
    }

    private func target(_ mode: FanMode, fan id: Int) throws -> Double {
        func value(_ suffix: String) throws -> Double {
            guard let value = hardware.float("F\(id)\(suffix)") else { throw FanControlError.unreadable("F\(id)\(suffix)") }
            return value
        }
        switch mode {
        case .auto, .off: return 0
        case .max: return try value("Mx")
        case let .manual(fraction):
            let low = try value("Mn")
            return try low + (value("Mx") - low) * min(Swift.max(fraction, 0), 1)
        }
    }

    private func takeControl(_ key: String) throws {
        do {
            try hardware.write(key, [1])
        } catch SMCError.result(0x82) where hardware.float("Ftst") != nil {
            // M3 and M4 refuse manual mode until the test flag is set and thermalmonitord lets go.
            try hardware.write("Ftst", [1])
            for attempt in 1... {
                sleep(0.1)
                do {
                    return try hardware.write(key, [1])
                } catch SMCError.result(0x82) where attempt < 100 {}
            }
        }
    }
}
