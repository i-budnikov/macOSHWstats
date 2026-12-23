import Foundation
import IOKit

public enum SMCError: Error, Sendable {
    case unavailable
    case open(kern_return_t)
    case call(kern_return_t)
    case result(UInt8)
    case invalidKey
    case sizeMismatch(expected: Int)
}

/// Not thread-safe; must be owned by a single actor.
public final class SMC {
    struct KeyInfo {
        let size: UInt32
        let type: String
    }

    private enum Command: UInt8 {
        case read = 5, write = 6, keyByIndex = 8, keyInfo = 9
    }

    // Layout of the 80-byte SMCParamStruct.
    private enum Offset {
        static let key = 0, size = 28, type = 32, result = 40, command = 42, index = 44, bytes = 48
    }

    private static let structSize = 80
    private let connection: io_connect_t
    private var infoCache: [String: KeyInfo] = [:]

    public init() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SMCError.unavailable }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        let status = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard status == KERN_SUCCESS else { throw SMCError.open(status) }
        self.connection = connection
    }

    deinit {
        IOServiceClose(connection)
    }

    public func keys() -> [String] {
        guard let count = float("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            guard let output = try? call(.keyByIndex, index: index) else { return nil }
            return Self.string(Self.uint32(output, Offset.key))
        }
    }

    public func float(_ key: String) -> Double? {
        guard let info = try? info(key), let bytes = try? read(key, info: info) else { return nil }
        return Self.decode(type: info.type, bytes: bytes)
    }

    public func write(_ key: String, _ bytes: [UInt8]) throws {
        let info = try info(key)
        guard bytes.count == Int(info.size) else { throw SMCError.sizeMismatch(expected: Int(info.size)) }
        _ = try call(.write, key: try Self.code(key), size: info.size, bytes: bytes)
    }

    func type(of key: String) -> String? {
        (try? info(key))?.type
    }

    static func decode(type: String, bytes: [UInt8]) -> Double? {
        let expected: Int
        switch type {
        case "flt ", "ui32": expected = 4
        case "ui16": expected = 2
        case "ui8 ": expected = 1
        default: return nil
        }
        guard bytes.count >= expected else { return nil }
        if type == "flt " {
            let value = bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            return value.isFinite ? Double(value) : nil
        }
        return Double(bytes.prefix(expected).reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
    }

    private func info(_ key: String) throws -> KeyInfo {
        if let cached = infoCache[key] { return cached }
        let output = try call(.keyInfo, key: Self.code(key))
        let info = KeyInfo(
            size: Self.uint32(output, Offset.size),
            type: Self.string(Self.uint32(output, Offset.type))
        )
        infoCache[key] = info
        return info
    }

    private func read(_ key: String, info: KeyInfo) throws -> [UInt8] {
        let output = try call(.read, key: Self.code(key), size: info.size)
        let count = min(Int(info.size), Self.structSize - Offset.bytes)
        return Array(output[Offset.bytes..<Offset.bytes + count])
    }

    private func call(
        _ command: Command, key: UInt32 = 0, size: UInt32 = 0, index: UInt32 = 0, bytes: [UInt8] = []
    ) throws -> [UInt8] {
        var input = [UInt8](repeating: 0, count: Self.structSize)
        input.withUnsafeMutableBytes {
            $0.storeBytes(of: key, toByteOffset: Offset.key, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: Offset.size, as: UInt32.self)
            $0[Offset.command] = command.rawValue
            $0.storeBytes(of: index, toByteOffset: Offset.index, as: UInt32.self)
        }
        let payload = bytes.prefix(Self.structSize - Offset.bytes)
        input.replaceSubrange(Offset.bytes..<Offset.bytes + payload.count, with: payload)

        var output = [UInt8](repeating: 0, count: Self.structSize)
        var outputSize = Self.structSize
        let status = IOConnectCallStructMethod(connection, 2, input, Self.structSize, &output, &outputSize)
        guard status == KERN_SUCCESS else { throw SMCError.call(status) }
        guard output[Offset.result] == 0 else { throw SMCError.result(output[Offset.result]) }
        return output
    }

    private static func code(_ key: String) throws -> UInt32 {
        guard key.utf8.count == 4 else { throw SMCError.invalidKey }
        return key.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func string(_ code: UInt32) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }

    private static func uint32(_ buffer: [UInt8], _ offset: Int) -> UInt32 {
        buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}
