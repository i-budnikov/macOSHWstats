import Darwin

public struct NetworkReading: Sendable, Equatable {
    public let receivedBytesPerSecond: Double?
    public let sentBytesPerSecond: Double?
}

struct NetworkCounters: Sendable, Equatable {
    let received: UInt64
    let sent: UInt64
}

struct NetworkRate: Sendable, Equatable {
    let received: Double
    let sent: Double

    /// Compares interface by interface, so one appearing or going away does not distort the totals.
    init?(previous: [String: NetworkCounters], current: [String: NetworkCounters], seconds: Double) {
        guard seconds > 0 else { return nil }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (name, new) in current {
            guard let old = previous[name] else { continue }
            if new.received > old.received { received += new.received - old.received }
            if new.sent > old.sent { sent += new.sent - old.sent }
        }
        self.received = Double(received) / seconds
        self.sent = Double(sent) / seconds
    }
}

/// Only Ethernet and Wi-Fi: VPN traffic shows up on `utun` and again on `en`.
func isPhysicalInterface(_ name: String) -> Bool {
    name.hasPrefix("en") && name.count > 2 && name.dropFirst(2).allSatisfy(\.isWholeNumber)
}

func readNetworkCounters() -> [String: NetworkCounters]? {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    var size = 0
    guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0) == 0 else { return nil }

    var result: [String: NetworkCounters] = [:]
    buffer.withUnsafeBytes { bytes in
        var offset = 0
        // Every routing message starts with its length (2 bytes), version and type.
        while offset + 4 <= size {
            let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length > 0, offset + length <= size else { break }
            defer { offset += length }
            guard Int32(bytes[offset + 3]) == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else { continue }
            let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            guard if_indextoname(UInt32(message.ifm_index), &nameBuffer) != nil else { continue }
            let name = String(decoding: nameBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            guard isPhysicalInterface(name) else { continue }
            result[name] = NetworkCounters(received: message.ifm_data.ifi_ibytes, sent: message.ifm_data.ifi_obytes)
        }
    }
    return result
}
