@testable import HWCore

final class FakeFans: FanHardware {
    var values: [String: Double] = [
        "FNum": 2, "F0Md": 0, "F1Md": 0, "F0Mn": 1000, "F0Mx": 5000, "F1Mn": 1200, "F1Mx": 6000,
    ]
    var writes: [String] = []
    var refusals: [String: Int] = [:]

    func float(_ key: String) -> Double? { values[key] }

    func write(_ key: String, _ bytes: [UInt8]) throws {
        let value = bytes.count == 4
            ? Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
            : Double(bytes[0])
        writes.append("\(key)=\(Int(value))")
        if let left = refusals["\(key)=\(Int(value))"], left > 0 {
            refusals["\(key)=\(Int(value))"] = left - 1
            throw SMCError.result(0x82)
        }
        values[key] = value
    }
}
